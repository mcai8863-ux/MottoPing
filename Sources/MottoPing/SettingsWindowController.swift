import AppKit

#if !MOTTOPING_LAN_SYNC
struct MacLANSyncPeer: Equatable { var name: String }

final class MacLANSyncController {
    var peers: [MacLANSyncPeer] = []
    var statusText = "请使用 Xcode 工程版进行局域网同步。"
    var isSyncing = false
    var onChange: (() -> Void)?
    func sync(with peer: MacLANSyncPeer) {}
}
#endif

final class SettingsWindowController: NSWindowController, DataStoreObserver {
    private let store: DataStore
    private let lanSyncController: MacLANSyncController?
    private let tableView = ActionTableView()
    private let outlineView = NSOutlineView()
    private let reminderCheckbox = NSButton(checkboxWithTitle: "开启提醒", target: nil, action: nil)
    private let launchCheckbox = NSButton(checkboxWithTitle: "登录后自动启动", target: nil, action: nil)
    private let intervalField = NSTextField()
    private let durationField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "")
    private let syncDevicePopup = NSPopUpButton()
    private let syncStatusLabel = NSTextField(labelWithString: "")
    private var syncButton: NSButton?
    private var activeMottoAlert: NSAlert?
    private var sidebarRoots: [SidebarNode] = []
    private var sidebarSignature = ""
    private var isSynchronizingSidebarSelection = false
    private var addSubcategoryButton: NSButton?
    private var renameCategorySidebarButton: NSButton?

    private enum ToolbarID {
        static let add = NSToolbarItem.Identifier("mottoping.add")
        static let edit = NSToolbarItem.Identifier("mottoping.edit")
        static let delete = NSToolbarItem.Identifier("mottoping.delete")
        static let enabled = NSToolbarItem.Identifier("mottoping.enabled")
        static let favorite = NSToolbarItem.Identifier("mottoping.favorite")
        static let pinned = NSToolbarItem.Identifier("mottoping.pinned")
        static let order = NSToolbarItem.Identifier("mottoping.order")
        static let more = NSToolbarItem.Identifier("mottoping.more")
    }

    init(store: DataStore, lanSyncController: MacLANSyncController? = nil) {
        self.store = store
        self.lanSyncController = lanSyncController
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MottoPing"
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 820, height: 520)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        if !window.setFrameUsingName("MottoPingLibraryWindow") {
            window.center()
        }
        window.setFrameAutosaveName("MottoPingLibraryWindow")
        super.init(window: window)
        store.addObserver(self)
        lanSyncController?.onChange = { [weak self] in self?.reloadSyncControls() }
        buildUI()
        configureToolbar()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func restoreOpenWindows() {
        if window?.isMiniaturized == true {
            window?.deminiaturize(nil)
        }
        if let alertWindow = activeMottoAlert?.window, alertWindow.isVisible {
            alertWindow.makeKeyAndOrderFront(nil)
        } else {
            window?.makeKeyAndOrderFront(nil)
        }
    }

    func dataStoreDidChange(_ store: DataStore) {
        reload()
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        reminderCheckbox.target = self
        reminderCheckbox.action = #selector(toggleReminder)
        launchCheckbox.target = self
        launchCheckbox.action = #selector(toggleLaunchAtLogin)

        intervalField.placeholderString = "300"
        intervalField.alignment = .right
        intervalField.target = self
        intervalField.action = #selector(updateTiming)
        durationField.placeholderString = "60"
        durationField.alignment = .right
        durationField.target = self
        durationField.action = #selector(updateTiming)

        let intervalLabel = NSTextField(labelWithString: "提醒间隔（秒）")
        let durationLabel = NSTextField(labelWithString: "显示时长（秒）")

        let timingStack = NSStackView(views: [
            intervalLabel,
            intervalField,
            durationLabel,
            durationField
        ])
        timingStack.orientation = .horizontal
        timingStack.spacing = 8
        timingStack.alignment = .centerY

        intervalField.widthAnchor.constraint(equalToConstant: 72).isActive = true
        durationField.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let settingsStack = NSStackView(views: [reminderCheckbox, launchCheckbox, timingStack])
        settingsStack.orientation = .horizontal
        settingsStack.spacing = 18
        settingsStack.alignment = .centerY

        let syncLabel = NSTextField(labelWithString: "局域网同步")
        syncDevicePopup.translatesAutoresizingMaskIntoConstraints = false
        syncDevicePopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
        let syncButton = button("与 iPhone 双向同步", action: #selector(syncWithIPhone))
        self.syncButton = syncButton
        syncStatusLabel.textColor = .secondaryLabelColor
        syncStatusLabel.lineBreakMode = .byTruncatingTail
        let syncStack = NSStackView(views: [syncLabel, syncDevicePopup, syncButton, syncStatusLabel])
        syncStack.orientation = .horizontal
        syncStack.spacing = 8
        syncStack.alignment = .centerY

        tableView.delegate = self
        tableView.dataSource = self
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 36
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.target = self
        tableView.doubleAction = #selector(editMotto)
        tableView.onDelete = { [weak self] in self?.deleteSelectedMottos() }
        tableView.onReturn = { [weak self] in self?.editMotto() }
        tableView.menu = makeTableMenu()

        let stateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("state"))
        stateColumn.title = "状态"
        stateColumn.width = 96
        stateColumn.minWidth = 80
        tableView.addTableColumn(stateColumn)

        let categoryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("category"))
        categoryColumn.title = "一级分类"
        categoryColumn.width = 96
        categoryColumn.minWidth = 80
        tableView.addTableColumn(categoryColumn)

        let subcategoryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("subcategory"))
        subcategoryColumn.title = "二级分类"
        subcategoryColumn.width = 96
        subcategoryColumn.minWidth = 80
        tableView.addTableColumn(subcategoryColumn)

        let textColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text"))
        textColumn.title = "格言"
        textColumn.width = 440
        textColumn.minWidth = 240
        tableView.addTableColumn(textColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.maximumNumberOfLines = 1
        statusLabel.cell?.truncatesLastVisibleLine = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let divider = NSBox()
        divider.boxType = .separator

        let main = NSStackView(views: [settingsStack, syncStack, divider, scrollView, statusLabel])
        main.orientation = .vertical
        main.spacing = 12
        main.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 14, right: 18)

        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.autosaveName = "MottoPingLibrarySplitView"
        splitView.translatesAutoresizingMaskIntoConstraints = false
        let sidebar = makeSidebar()
        splitView.addArrangedSubview(sidebar)
        splitView.addArrangedSubview(main)
        sidebar.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        sidebar.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
        main.widthAnchor.constraint(greaterThanOrEqualToConstant: 600).isActive = true

        contentView.addSubview(splitView)
        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: contentView.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 260)
        ])
        splitView.setPosition(220, ofDividerAt: 0)
    }

    private func makeSidebar() -> NSView {
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow

        let title = NSTextField(labelWithString: "格言库")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.indentationPerLevel = 14
        outlineView.rowHeight = 28
        outlineView.dataSource = self
        outlineView.delegate = self

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let addCategoryButton = sidebarButton(
            systemImage: "plus",
            label: "新建一级分类",
            action: #selector(createCategory)
        )
        let addSubcategoryButton = sidebarButton(
            systemImage: "folder.badge.plus",
            label: "新建二级分类",
            action: #selector(createSubcategory)
        )
        let renameButton = sidebarButton(
            systemImage: "pencil",
            label: "重命名所选分类",
            action: #selector(renameSelectedSidebarCategory)
        )
        self.addSubcategoryButton = addSubcategoryButton
        renameCategorySidebarButton = renameButton

        let actions = NSStackView(views: [addCategoryButton, addSubcategoryButton, renameButton])
        actions.orientation = .horizontal
        actions.spacing = 2
        actions.translatesAutoresizingMaskIntoConstraints = false

        sidebar.addSubview(title)
        sidebar.addSubview(scrollView)
        sidebar.addSubview(actions)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
            title.trailingAnchor.constraint(lessThanOrEqualTo: sidebar.trailingAnchor, constant: -12),
            scrollView.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -6),
            actions.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 8),
            actions.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -8)
        ])
        return sidebar
    }

    private func sidebarButton(systemImage: String, label: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: systemImage, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    private func configureToolbar() {
        let toolbar = NSToolbar(identifier: "MottoPingLibraryToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window?.toolbar = toolbar
    }

    private func makeTableMenu() -> NSMenu {
        let menu = NSMenu(title: "格言")
        menu.addItem(menuItem("编辑格言…", action: #selector(editMotto)))
        menu.addItem(.separator())
        menu.addItem(menuItem("启用或禁用", action: #selector(toggleMottoEnabled)))
        menu.addItem(menuItem("收藏或取消收藏", action: #selector(toggleMottoFavorite)))
        menu.addItem(menuItem("持续显示或取消", action: #selector(togglePinnedMotto)))
        menu.addItem(.separator())
        menu.addItem(menuItem("删除格言…", action: #selector(deleteSelectedMottos)))
        return menu
    }

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    private func reload() {
        reminderCheckbox.state = store.settings.reminderEnabled ? .on : .off
        launchCheckbox.state = store.settings.launchAtLogin ? .on : .off
        intervalField.stringValue = String(store.settings.intervalSeconds)
        durationField.stringValue = String(store.settings.displayDurationSeconds)
        reloadSidebar()
        tableView.reloadData()
        updateStatus()
        reloadSyncControls()
        refreshActionAvailability()
    }

    private func reloadSidebar() {
        let categories = store.topLevelCategories()
        let signature = categories.map { category in
            let children = store.subcategories(for: category.id)
                .map { "\($0.id.uuidString):\($0.name)" }
                .joined(separator: ",")
            return "\(category.id.uuidString):\(category.name)[\(children)]"
        }.joined(separator: "|")

        if signature != sidebarSignature {
            sidebarSignature = signature
            let all = SidebarNode(kind: .all)
            let favorites = SidebarNode(kind: .favorites)
            sidebarRoots = [all, favorites] + categories.map { category in
                let children = store.subcategories(for: category.id).map {
                    SidebarNode(kind: .subcategory($0, parentID: category.id))
                }
                return SidebarNode(kind: .category(category), children: children)
            }
            isSynchronizingSidebarSelection = true
            outlineView.reloadData()
            sidebarRoots.dropFirst().forEach { outlineView.expandItem($0) }
            isSynchronizingSidebarSelection = false
        }
        synchronizeSidebarSelection()
    }

    private func synchronizeSidebarSelection() {
        let activeCategoryID = store.settings.activeCategoryId
        let activeSubcategoryID = store.settings.activeSubcategoryId
        let flattened = sidebarRoots.flatMap { [$0] + $0.children }
        let target = flattened.first { node in
            switch node.kind {
            case .all:
                return activeCategoryID == nil && !store.settings.favoritesOnly
            case .favorites:
                return store.settings.favoritesOnly
            case let .category(category):
                return activeCategoryID == category.id && activeSubcategoryID == nil
            case let .subcategory(category, _):
                return activeSubcategoryID == category.id
            }
        }
        guard let target else { return }
        let row = outlineView.row(forItem: target)
        guard row >= 0, outlineView.selectedRow != row else { return }
        isSynchronizingSidebarSelection = true
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
        isSynchronizingSidebarSelection = false
    }

    private func selectedSidebarNode() -> SidebarNode? {
        guard outlineView.selectedRow >= 0 else { return nil }
        return outlineView.item(atRow: outlineView.selectedRow) as? SidebarNode
    }

    private func refreshActionAvailability() {
        let node = selectedSidebarNode()
        addSubcategoryButton?.isEnabled = node?.topLevelCategoryID != nil
        renameCategorySidebarButton?.isEnabled = node?.categoryID != nil
        for item in window?.toolbar?.items ?? [] where item.itemIdentifier == ToolbarID.order {
            if store.settings.selectionMode == .sequentialCycle {
                item.label = "使用随机轮播"
                item.toolTip = "当前按添加顺序轮播；点按切换为随机不重复"
            } else {
                item.label = "使用顺序轮播"
                item.toolTip = "当前随机不重复轮播；点按切换为添加顺序"
            }
        }
        window?.toolbar?.validateVisibleItems()
    }

    private func reloadSyncControls() {
        syncDevicePopup.removeAllItems()
        guard let lanSyncController else {
            syncDevicePopup.addItem(withTitle: "局域网同步不可用")
            syncButton?.isEnabled = false
            return
        }
        if lanSyncController.peers.isEmpty {
            syncDevicePopup.addItem(withTitle: "正在查找同一网络中的 iPhone…")
            syncButton?.isEnabled = false
        } else {
            for peer in lanSyncController.peers {
                syncDevicePopup.addItem(withTitle: peer.name)
                syncDevicePopup.lastItem?.representedObject = peer.name
            }
            syncButton?.isEnabled = !lanSyncController.isSyncing
        }
        syncStatusLabel.stringValue = lanSyncController.statusText
        syncButton?.title = lanSyncController.isSyncing ? "同步中…" : "与 iPhone 双向同步"
    }

    private func rotatingModeDescription() -> String {
        switch store.settings.selectionMode {
        case .sequentialCycle:
            return "当前为按添加顺序轮播。"
        case .randomCycle:
            return "当前为随机不重复轮播。"
        case .pinned:
            return ""
        }
    }

    private func updateStatus(_ message: String? = nil) {
        window?.subtitle = store.activeFilterDescription()
        if let message {
            statusLabel.stringValue = message
            return
        }
        let enabledCount = store.activeFilteredMottos(enabledOnly: true).count
        let currentCount = store.activeFilteredMottos().count
        let filterName = store.activeFilterDescription()
        if let pinnedID = store.settings.pinnedMottoId,
           let pinned = store.mottos.first(where: { $0.id == pinnedID }) {
            statusLabel.stringValue = "当前显示：\(filterName)。共 \(currentCount) 条格言，\(enabledCount) 条启用。当前持续显示：\(Self.previewText(pinned.text))"
        } else {
            statusLabel.stringValue = "当前显示：\(filterName)。共 \(currentCount) 条格言，\(enabledCount) 条启用。\(rotatingModeDescription())"
        }
    }

    private func selectedMottos() -> [Motto] {
        let mottos = displayedMottos()
        return tableView.selectedRowIndexes.compactMap { row in
            guard row >= 0, row < mottos.count else { return nil }
            return mottos[row]
        }
    }

    private func selectedMotto() -> Motto? {
        selectedMottos().first
    }

    private func displayedMottos() -> [Motto] {
        store.allMottos(
            in: store.settings.activeCategoryId,
            subcategoryId: store.settings.activeSubcategoryId,
            favoritesOnly: store.settings.favoritesOnly
        )
    }

    @objc private func toggleReminder() {
        store.updateSettings { $0.reminderEnabled = reminderCheckbox.state == .on }
    }

    @objc private func syncWithIPhone() {
        guard let name = syncDevicePopup.selectedItem?.representedObject as? String,
              let peer = lanSyncController?.peers.first(where: { $0.name == name }) else { return }
        lanSyncController?.sync(with: peer)
        reloadSyncControls()
    }

    @objc private func toggleLaunchAtLogin() {
        let enabled = launchCheckbox.state == .on
        do {
            try LoginItemManager.setEnabled(enabled)
            store.updateSettings { $0.launchAtLogin = enabled }
        } catch {
            launchCheckbox.state = store.settings.launchAtLogin ? .on : .off
            showError("无法更新登录启动项：\(error.localizedDescription)")
        }
    }

    @objc private func updateTiming() {
        store.updateSettings {
            $0.intervalSeconds = Int(intervalField.stringValue) ?? $0.intervalSeconds
            $0.displayDurationSeconds = Int(durationField.stringValue) ?? $0.displayDurationSeconds
        }
    }

    @objc private func createCategory() {
        promptForText(title: "新建一级分类", placeholder: "输入分类名称", initialText: "") { [weak self] name in
            self?.store.createCategory(name: name)
        }
    }

    @objc private func createSubcategory() {
        guard let parentId = store.settings.activeCategoryId else {
            showError("请先选择一个一级分类。")
            return
        }
        promptForText(title: "新建二级分类", placeholder: "输入二级分类名称", initialText: "") { [weak self] name in
            self?.store.createSubcategory(name: name, parentId: parentId)
        }
    }

    @objc private func renameSelectedSidebarCategory() {
        guard let node = selectedSidebarNode() else { return }
        switch node.kind {
        case .all, .favorites:
            return
        case let .category(category), let .subcategory(category, _):
            promptForText(
                title: category.isSubcategory ? "重命名二级分类" : "重命名一级分类",
                placeholder: "输入分类名称",
                initialText: category.name
            ) { [weak self] name in
                self?.store.renameCategory(id: category.id, name: name)
            }
        }
    }

    @objc private func addMotto() {
        promptForMotto(title: "添加格言", initialText: "") { [weak self] text in
            guard let self else { return }
            self.store.addMotto(text: text, categoryId: self.store.settings.activeCategoryId)
        }
    }

    @objc private func editMotto() {
        let selection = selectedMottos()
        guard selection.count == 1, let motto = selection.first else { return }
        promptForMotto(title: "编辑格言", initialText: motto.text) { [weak self] text in
            self?.store.updateMotto(id: motto.id, text: text)
        }
    }

    @objc private func deleteSelectedMottos() {
        let selected = selectedMottos()
        guard !selected.isEmpty else {
            showError("请先在列表中选择要删除的格言。")
            return
        }

        let alert = NSAlert()
        if selected.count == 1 {
            alert.messageText = "删除这条格言？"
            alert.informativeText = Self.previewText(selected[0].text, limit: 120)
        } else {
            alert.messageText = "删除选中的 \(selected.count) 条格言？"
            let previews = selected.prefix(3).map { "· \(Self.previewText($0.text, limit: 60))" }
            var detail = previews.joined(separator: "\n")
            if selected.count > 3 {
                detail += "\n· 还有 \(selected.count - 3) 条…"
            }
            alert.informativeText = detail
        }
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        store.deleteMottos(ids: selected.map(\.id))
        updateStatus("已删除 \(selected.count) 条格言。")
    }

    @objc private func toggleMottoEnabled() {
        let selection = selectedMottos()
        guard selection.count == 1, let motto = selection.first else { return }
        store.setMottoEnabled(id: motto.id, enabled: !motto.enabled)
    }

    @objc private func toggleMottoFavorite() {
        guard let motto = selectedMotto() else { return }
        store.toggleMottoFavorite(id: motto.id)
    }

    @objc private func togglePinnedMotto() {
        let selection = selectedMottos()
        guard selection.count == 1, let motto = selection.first else { return }
        if store.settings.pinnedMottoId == motto.id {
            store.pinMotto(id: nil)
        } else if motto.enabled {
            store.pinMotto(id: motto.id)
        } else {
            showError("请先启用这条格言，再设置持续显示。")
        }
    }

    @objc private func toggleSequentialMode() {
        if store.settings.selectionMode == .sequentialCycle {
            store.setRotatingSelectionMode(.randomCycle)
            updateStatus("已切换为随机不重复轮播。")
        } else {
            store.setRotatingSelectionMode(.sequentialCycle)
            updateStatus("已切换为按添加顺序轮播。")
        }
        refreshActionAvailability()
    }

    @objc private func importMottos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .plainText, .commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            promptForImportTarget { [weak self] categoryId, subcategoryId in
                guard let self else { return }
                do {
                    let importedCount = try self.store.importMottos(
                        from: url,
                        categoryId: categoryId,
                        subcategoryId: subcategoryId
                    )
                    let targetName = self.importTargetDescription(
                        categoryId: categoryId,
                        subcategoryId: subcategoryId
                    )
                    self.updateStatus("导入完成：\(targetName)，共 \(importedCount) 条格言。")
                } catch {
                    self.showError("导入失败：\(error.localizedDescription)")
                }
            }
        }
    }

    @objc private func exportMottos() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "mottos.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportMottos(to: url)
                updateStatus("导出完成：\(url.path)")
            } catch {
                showError("导出失败：\(error.localizedDescription)")
            }
        }
    }

    private func promptForMotto(title: String, initialText: String, onSave: @escaping (String) -> Void) {
        guard let settingsWindow = window, activeMottoAlert == nil else { return }

        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        if let compactIcon = NSApp.applicationIconImage.copy() as? NSImage {
            compactIcon.size = NSSize(width: 48, height: 48)
            alert.icon = compactIcon
        }

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 220))
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let textView = NSTextView(frame: scrollView.contentView.bounds)
        textView.string = initialText
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.isRichText = false
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        alert.accessoryView = scrollView

        alert.window.initialFirstResponder = textView
        activeMottoAlert = alert
        alert.beginSheetModal(for: settingsWindow) { [weak self] response in
            if response == .alertFirstButtonReturn {
                onSave(textView.string)
            }
            self?.activeMottoAlert = nil
        }
    }

    private func promptForText(title: String, placeholder: String, initialText: String, onSave: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 28))
        textField.stringValue = initialText
        textField.placeholderString = placeholder
        alert.accessoryView = textField

        if alert.runModal() == .alertFirstButtonReturn {
            onSave(textField.stringValue)
        }
    }

    private func promptForImportTarget(onSelect: @escaping (UUID?, UUID?) -> Void) {
        let alert = NSAlert()
        alert.messageText = "导入到分类"
        alert.informativeText = "选择一级分类，并可进一步选择二级分类。"
        alert.addButton(withTitle: "导入")
        alert.addButton(withTitle: "取消")

        let picker = ImportTargetPickerView(
            categories: store.topLevelCategories(),
            subcategoriesFor: { [weak store] categoryId in
                store?.subcategories(for: categoryId) ?? []
            },
            selectedCategoryId: store.settings.activeCategoryId,
            selectedSubcategoryId: store.settings.activeSubcategoryId
        )
        alert.accessoryView = picker

        if alert.runModal() == .alertFirstButtonReturn {
            onSelect(picker.selectedCategoryId, picker.selectedSubcategoryId)
        }
    }

    private func importTargetDescription(categoryId: UUID?, subcategoryId: UUID?) -> String {
        let resolvedCategoryId = categoryId ?? store.settings.activeCategoryId ?? store.topLevelCategories().first?.id
        guard let resolvedCategoryId else { return "未分类" }
        let categoryName = store.categoryName(for: resolvedCategoryId)
        guard let subcategoryId,
              store.subcategories(for: resolvedCategoryId).contains(where: { $0.id == subcategoryId }) else {
            return categoryName
        }
        return "\(categoryName) / \(store.categoryName(for: subcategoryId))"
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.runModal()
    }

    private static func previewText(_ text: String, limit: Int = 48) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard singleLine.count > limit else { return singleLine }
        return String(singleLine.prefix(limit)) + "…"
    }
}

private final class ImportTargetPickerView: NSView {
    private let categoryPopup = NSPopUpButton()
    private let subcategoryPopup = NSPopUpButton()
    private let subcategoriesFor: (UUID) -> [MottoCategory]
    private let initiallySelectedSubcategoryId: UUID?

    var selectedCategoryId: UUID? {
        categoryPopup.selectedItem?.representedObject as? UUID
    }

    var selectedSubcategoryId: UUID? {
        subcategoryPopup.selectedItem?.representedObject as? UUID
    }

    init(
        categories: [MottoCategory],
        subcategoriesFor: @escaping (UUID) -> [MottoCategory],
        selectedCategoryId: UUID?,
        selectedSubcategoryId: UUID?
    ) {
        self.subcategoriesFor = subcategoriesFor
        initiallySelectedSubcategoryId = selectedSubcategoryId
        super.init(frame: NSRect(x: 0, y: 0, width: 340, height: 68))

        let categoryLabel = NSTextField(labelWithString: "一级分类")
        let subcategoryLabel = NSTextField(labelWithString: "二级分类")
        categoryLabel.font = .systemFont(ofSize: 12, weight: .medium)
        subcategoryLabel.font = .systemFont(ofSize: 12, weight: .medium)

        categoryPopup.target = self
        categoryPopup.action = #selector(categoryChanged)
        categoryPopup.toolTip = "选择一级分类"
        subcategoryPopup.toolTip = "选择二级分类"

        for category in categories {
            categoryPopup.addItem(withTitle: category.name)
            categoryPopup.lastItem?.representedObject = category.id
        }
        if let selectedCategoryId,
           let item = categoryPopup.itemArray.first(where: {
               ($0.representedObject as? UUID) == selectedCategoryId
           }) {
            categoryPopup.select(item)
        }

        let categoryRow = NSStackView(views: [categoryLabel, categoryPopup])
        let subcategoryRow = NSStackView(views: [subcategoryLabel, subcategoryPopup])
        for row in [categoryRow, subcategoryRow] {
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
        }
        categoryLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true
        subcategoryLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true
        categoryPopup.widthAnchor.constraint(equalToConstant: 270).isActive = true
        subcategoryPopup.widthAnchor.constraint(equalToConstant: 270).isActive = true

        let stack = NSStackView(views: [categoryRow, subcategoryRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        ])

        reloadSubcategories(selecting: initiallySelectedSubcategoryId)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func categoryChanged() {
        reloadSubcategories(selecting: nil)
    }

    private func reloadSubcategories(selecting selectedId: UUID?) {
        subcategoryPopup.removeAllItems()
        subcategoryPopup.addItem(withTitle: "不选择二级分类")
        subcategoryPopup.lastItem?.representedObject = nil

        guard let categoryId = selectedCategoryId else {
            subcategoryPopup.isEnabled = false
            return
        }
        let subcategories = subcategoriesFor(categoryId)
        for subcategory in subcategories {
            subcategoryPopup.addItem(withTitle: subcategory.name)
            subcategoryPopup.lastItem?.representedObject = subcategory.id
        }
        subcategoryPopup.isEnabled = !subcategories.isEmpty
        if let selectedId,
           let item = subcategoryPopup.itemArray.first(where: {
               ($0.representedObject as? UUID) == selectedId
           }) {
            subcategoryPopup.select(item)
        } else {
            subcategoryPopup.selectItem(at: 0)
        }
    }
}

private final class SidebarNode: NSObject {
    enum Kind {
        case all
        case favorites
        case category(MottoCategory)
        case subcategory(MottoCategory, parentID: UUID)
    }

    let kind: Kind
    let children: [SidebarNode]

    init(kind: Kind, children: [SidebarNode] = []) {
        self.kind = kind
        self.children = children
    }

    var categoryID: UUID? {
        switch kind {
        case .all, .favorites: nil
        case let .category(category), let .subcategory(category, _): category.id
        }
    }

    var topLevelCategoryID: UUID? {
        switch kind {
        case .all, .favorites: nil
        case let .category(category): category.id
        case let .subcategory(_, parentID): parentID
        }
    }
}

private final class ActionTableView: NSTableView {
    var onDelete: (() -> Void)?
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:
            onReturn?()
        case 51, 117:
            onDelete?()
        default:
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return super.menu(for: event)
    }
}

extension SettingsWindowController: NSToolbarDelegate, NSToolbarItemValidation, NSMenuItemValidation {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            ToolbarID.add,
            ToolbarID.edit,
            ToolbarID.delete,
            .flexibleSpace,
            ToolbarID.enabled,
            ToolbarID.favorite,
            ToolbarID.pinned,
            ToolbarID.order,
            ToolbarID.more
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case ToolbarID.add:
            return toolbarItem(itemIdentifier, label: "添加格言", symbol: "plus", action: #selector(addMotto))
        case ToolbarID.edit:
            return toolbarItem(itemIdentifier, label: "编辑格言", symbol: "pencil", action: #selector(editMotto))
        case ToolbarID.delete:
            return toolbarItem(itemIdentifier, label: "删除格言", symbol: "trash", action: #selector(deleteSelectedMottos))
        case ToolbarID.enabled:
            return toolbarItem(itemIdentifier, label: "启用或禁用", symbol: "checkmark.circle", action: #selector(toggleMottoEnabled))
        case ToolbarID.favorite:
            return toolbarItem(itemIdentifier, label: "收藏或取消收藏", symbol: "star", action: #selector(toggleMottoFavorite))
        case ToolbarID.pinned:
            return toolbarItem(itemIdentifier, label: "持续显示", symbol: "pin", action: #selector(togglePinnedMotto))
        case ToolbarID.order:
            return toolbarItem(itemIdentifier, label: "切换轮播顺序", symbol: "arrow.triangle.2.circlepath", action: #selector(toggleSequentialMode))
        case ToolbarID.more:
            let item = NSMenuToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "更多"
            item.paletteLabel = "更多"
            item.toolTip = "导入或导出格言"
            item.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "更多")
            let menu = NSMenu(title: "更多")
            menu.addItem(menuItem("导入到分类…", action: #selector(importMottos)))
            menu.addItem(menuItem("导出…", action: #selector(exportMottos)))
            item.menu = menu
            return item
        default:
            return nil
        }
    }

    private func toolbarItem(
        _ identifier: NSToolbarItem.Identifier,
        label: String,
        symbol: String,
        action: Selector
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.target = self
        item.action = action
        return item
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        validateAction(item.action)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        validateAction(menuItem.action)
    }

    private func validateAction(_ action: Selector?) -> Bool {
        let selectionCount = selectedMottos().count
        switch action {
        case #selector(editMotto), #selector(toggleMottoEnabled), #selector(toggleMottoFavorite):
            return selectionCount == 1
        case #selector(deleteSelectedMottos):
            return selectionCount > 0
        case #selector(togglePinnedMotto):
            return selectionCount == 1 && selectedMotto()?.enabled == true
        case #selector(renameSelectedSidebarCategory):
            return selectedSidebarNode()?.categoryID != nil
        case #selector(createSubcategory):
            return selectedSidebarNode()?.topLevelCategoryID != nil
        default:
            return true
        }
    }
}

extension SettingsWindowController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? SidebarNode)?.children.count ?? sidebarRoots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? SidebarNode)?.children[index] ?? sidebarRoots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? SidebarNode else { return false }
        return !node.children.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? SidebarNode else { return nil }
        let title: String
        let symbol: String
        switch node.kind {
        case .all:
            title = "全部格言"
            symbol = "quote.bubble"
        case .favorites:
            title = "收藏"
            symbol = "star.fill"
        case let .category(category):
            title = category.name
            symbol = "folder"
        case let .subcategory(category, _):
            title = category.name
            symbol = "tag"
        }

        let cell = NSTableCellView()
        let imageView = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        imageView.contentTintColor = .secondaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        let textField = NSTextField(labelWithString: title)
        textField.lineBreakMode = .byTruncatingTail
        textField.translatesAutoresizingMaskIntoConstraints = false
        cell.imageView = imageView
        cell.textField = textField
        cell.addSubview(imageView)
        cell.addSubview(textField)
        cell.setAccessibilityLabel(title)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),
            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 7),
            textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isSynchronizingSidebarSelection, let node = selectedSidebarNode() else {
            refreshActionAvailability()
            return
        }
        switch node.kind {
        case .all:
            store.setActiveCategory(id: nil)
        case .favorites:
            store.setActiveFavorites()
        case let .category(category):
            store.setActiveCategory(id: category.id)
        case let .subcategory(category, parentID):
            if store.settings.activeCategoryId != parentID {
                store.setActiveCategory(id: parentID)
            }
            store.setActiveSubcategory(id: category.id)
        }
        refreshActionAvailability()
    }
}

extension SettingsWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        displayedMottos().count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let motto = displayedMottos()[row]
        let identifier = tableColumn?.identifier.rawValue ?? "cell"
        let cellID = NSUserInterfaceItemIdentifier(identifier)
        let textField = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTextField) ?? NSTextField(labelWithString: "")
        textField.identifier = cellID
        textField.lineBreakMode = .byTruncatingTail
        textField.maximumNumberOfLines = 1
        textField.cell?.truncatesLastVisibleLine = true

        if identifier == "state" {
            var parts: [String] = []
            parts.append(motto.enabled ? "启用" : "禁用")
            if store.settings.pinnedMottoId == motto.id {
                parts.append("持续")
            }
            if motto.isFavorite {
                parts.append("收藏")
            }
            textField.stringValue = parts.joined(separator: " / ")
            textField.textColor = motto.enabled ? .secondaryLabelColor : .tertiaryLabelColor
        } else if identifier == "category" {
            textField.stringValue = store.categoryName(for: motto.categoryId)
            textField.textColor = motto.enabled ? .secondaryLabelColor : .tertiaryLabelColor
        } else if identifier == "subcategory" {
            if let subcategoryId = motto.subcategoryId {
                textField.stringValue = store.categoryName(for: subcategoryId)
            } else {
                textField.stringValue = "—"
            }
            textField.textColor = motto.enabled ? .secondaryLabelColor : .tertiaryLabelColor
        } else {
            textField.stringValue = Self.previewText(motto.text, limit: 80)
            textField.textColor = motto.enabled ? .labelColor : .tertiaryLabelColor
        }
        return textField
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        refreshActionAvailability()
    }
}
