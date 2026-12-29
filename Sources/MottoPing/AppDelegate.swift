import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, DataStoreObserver {
    private let store = DataStore()
    private var reminderController: ReminderController?
    private var settingsWindowController: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var hotKeyController: GlobalHotKeyController?
    private var workspaceDidWakeObserver: NSObjectProtocol?
    private var lastPresentedPersistenceError: String?
#if MOTTOPING_LAN_SYNC
    private var lanSyncController: MacLANSyncController?
#endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store.onPersistenceError = { [weak self] message in
            self?.presentPersistenceError(message)
        }
        configureMainMenu()
        store.addObserver(self)
#if MOTTOPING_LAN_SYNC
        lanSyncController = MacLANSyncController(store: store)
#endif
        reminderController = ReminderController(store: store)
        configureWakeReminder()
        configureStatusItem()
        configureGlobalHotKey()

        if let message = store.lastPersistenceError {
            presentPersistenceError(message)
        }

        if store.allMottos().isEmpty || CommandLine.arguments.contains("--open-settings") {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let workspaceDidWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceDidWakeObserver)
        }
    }

    func dataStoreDidChange(_ store: DataStore) {
        if store.lastPersistenceError == nil {
            lastPresentedPersistenceError = nil
        }
        configureStatusItem()
    }

    private func presentPersistenceError(_ message: String) {
        guard message != lastPresentedPersistenceError else { return }
        lastPresentedPersistenceError = message
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "格言没有保存成功"
        alert.informativeText = "\(message)\n\n请检查磁盘空间或文件权限后重试。当前修改只保留在本次运行中。"
        alert.addButton(withTitle: "知道了")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "MottoPing")
        appMenu.addItem(NSMenuItem(
            title: "关于 MottoPing",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        ))
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(
            title: "设置…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let servicesItem = NSMenuItem(title: "服务", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "服务")
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(servicesItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "隐藏 MottoPing", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthersItem = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(
            title: "退出 MottoPing",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))

        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowMenu.addItem(.separator())
        windowMenu.addItem(NSMenuItem(title: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: ""))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func configureStatusItem() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let image = NSImage(systemSymbolName: "quote.bubble.fill", accessibilityDescription: "MottoPing") {
                image.isTemplate = true
                statusItem?.button?.image = image
            } else {
                statusItem?.button?.title = "M"
            }
            statusItem?.button?.toolTip = "MottoPing"
        }

        let menu = NSMenu()
        let enabledTitle = store.settings.reminderEnabled ? "暂停提醒" : "开启提醒"
        menu.addItem(NSMenuItem(title: enabledTitle, action: #selector(toggleReminder), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "立即显示一条", action: #selector(showMottoNow), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "打开设置", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 MottoPing", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        statusItem?.menu = menu
    }

    private func configureGlobalHotKey() {
        hotKeyController = GlobalHotKeyController(
            onShowSettings: { [weak self] in
                self?.showSettings()
            },
            onPreviousMotto: { [weak self] in
                self?.reminderController?.showPreviousFromShortcut()
            },
            onNextMotto: { [weak self] in
                self?.reminderController?.showNextFromShortcut()
            }
        )
        hotKeyController?.registerShortcuts()
    }

    private func configureWakeReminder() {
        workspaceDidWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reminderController?.handleSystemWake()
        }
    }

    @objc private func toggleReminder() {
        store.updateSettings { $0.reminderEnabled.toggle() }
    }

    @objc private func showMottoNow() {
        guard reminderController?.showNow(ignoreReminderEnabled: true, replacePinned: true) == true else {
            showNoAvailableMottoAlert()
            return
        }
    }

    private func showNoAvailableMottoAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "当前分类没有可用格言"
        alert.informativeText = "请切换到有已启用格言的分类，或先在当前分类中添加、启用格言。"
        alert.addButton(withTitle: "打开设置")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            showSettings()
        }
    }

    @objc private func showSettings() {
        if settingsWindowController == nil {
#if MOTTOPING_LAN_SYNC
            settingsWindowController = SettingsWindowController(store: store, lanSyncController: lanSyncController)
#else
            settingsWindowController = SettingsWindowController(store: store)
#endif
        }
        NSApp.activate(ignoringOtherApps: true)
        if settingsWindowController?.window?.isMiniaturized == true {
            settingsWindowController?.window?.deminiaturize(nil)
        }
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        settingsWindowController?.restoreOpenWindows()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

@main
enum MottoPingApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
