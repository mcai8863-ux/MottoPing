import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, DataStoreObserver {
    private let store = DataStore()
    private var reminderController: ReminderController?
    private var settingsWindowController: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var hotKeyController: GlobalHotKeyController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store.addObserver(self)
        reminderController = ReminderController(store: store)
        configureStatusItem()
        configureGlobalHotKey()

        if store.mottos.isEmpty {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {}

    func dataStoreDidChange(_ store: DataStore) {
        configureStatusItem()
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
        hotKeyController = GlobalHotKeyController { [weak self] in
            self?.showSettings()
        }
        hotKeyController?.registerOptionM()
    }

    @objc private func toggleReminder() {
        store.updateSettings { $0.reminderEnabled.toggle() }
    }

    @objc private func showMottoNow() {
        reminderController?.showNow(ignoreReminderEnabled: true)
    }

    @objc private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(store: store)
        }
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
