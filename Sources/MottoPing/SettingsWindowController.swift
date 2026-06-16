import AppKit

final class SettingsWindowController: NSWindowController, DataStoreObserver {
    private let store: DataStore
    private let tableView = NSTableView()
    private let reminderCheckbox = NSButton(checkboxWithTitle: "开启提醒", target: nil, action: nil)
    private let launchCheckbox = NSButton(checkboxWithTitle: "登录后自动启动", target: nil, action: nil)
    private let intervalField = NSTextField()
    private let durationField = NSTextField()
    private let categoryPopup = NSPopUpButton()
    private let statusLabel = NSTextField(labelWithString: "")

    init(store: DataStore) {
        self.store = store
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MottoPing 设置"
        window.center()
        super.init(window: window)
        store.addObserver(self)
        buildUI()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func dataStoreDidChange(_ store: DataStore) {
        reload()
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let title = NSTextField(labelWithString: "MottoPing")
        title.font = .systemFont(ofSize: 22, weight: .semibold)

        let subtitle = NSTextField(labelWithString: "管理你的格言、分类和弹窗行为。")
        subtitle.textColor = .secondaryLabelColor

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

        let categoryLabel = NSTextField(labelWithString: "当前显示分类")
        categoryPopup.target = self
        categoryPopup.action = #selector(selectCategory)
        categoryPopup.translatesAutoresizingMaskIntoConstraints = false
        categoryPopup.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let newCategoryButton = button("新建分类", action: #selector(createCategory))
        let renameCategoryButton = button("重命名", action: #selector(renameCategory))

        let categoryStack = NSStackView(views: [categoryLabel, categoryPopup, newCategoryButton, renameCategoryButton])
        categoryStack.orientation = .horizontal
        categoryStack.spacing = 8
        categoryStack.alignment = .centerY

        tableView.delegate = self
        tableView.dataSource = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 36

        let stateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("state"))
        stateColumn.title = "状态"
        stateColumn.width = 96
        tableView.addTableColumn(stateColumn)

        let categoryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("category"))
        categoryColumn.title = "分类"
        categoryColumn.width = 120
        tableView.addTableColumn(categoryColumn)

        let textColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text"))
        textColumn.title = "格言"
        textColumn.width = 440
        tableView.addTableColumn(textColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let addButton = button("添加", action: #selector(addMotto))
        let editButton = button("编辑", action: #selector(editMotto))
        let deleteButton = button("删除", action: #selector(deleteMotto))
        let enableButton = button("启用/禁用", action: #selector(toggleMottoEnabled))
        let pinButton = button("持续显示/取消", action: #selector(togglePinnedMotto))
        let importButton = button("导入到分类", action: #selector(importMottos))
        let exportButton = button("导出", action: #selector(exportMottos))

        let buttonStack = NSStackView(views: [addButton, editButton, deleteButton, enableButton, pinButton, importButton, exportButton])
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .centerY

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let root = NSStackView(views: [title, subtitle, settingsStack, categoryStack, scrollView, buttonStack, statusLabel])
        root.orientation = .vertical
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 18, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 280)
        ])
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
        reloadCategoryPopup()
        tableView.reloadData()
        updateStatus()
    }

    private func updateStatus(_ message: String? = nil) {
        if let message {
            statusLabel.stringValue = message
            return
        }
        let activeCategory = store.settings.activeCategoryId
        let enabledCount = store.enabledMottos(in: activeCategory).count
        let currentCount = store.allMottos(in: activeCategory).count
        let categoryName = activeCategory.map { store.categoryName(for: $0) } ?? "全部格言"
        if let pinnedID = store.settings.pinnedMottoId,
           let pinned = store.mottos.first(where: { $0.id == pinnedID }) {
            statusLabel.stringValue = "当前显示：\(categoryName)。共 \(currentCount) 条格言，\(enabledCount) 条启用。当前持续显示：“\(pinned.text)”"
        } else {
            statusLabel.stringValue = "当前显示：\(categoryName)。共 \(currentCount) 条格言，\(enabledCount) 条启用。当前为随机不重复轮播。"
        }
    }

    private func selectedMotto() -> Motto? {
        let row = tableView.selectedRow
        let mottos = displayedMottos()
        guard row >= 0, row < mottos.count else { return nil }
        return mottos[row]
    }

    private func displayedMottos() -> [Motto] {
        store.allMottos(in: store.settings.activeCategoryId)
    }

    private func selectedCategoryId() -> UUID? {
        categoryPopup.selectedItem?.representedObject as? UUID
    }

    private func reloadCategoryPopup() {
        categoryPopup.removeAllItems()
        categoryPopup.addItem(withTitle: "全部格言")
        categoryPopup.item(at: 0)?.representedObject = nil
        for category in store.categories.sorted(by: { $0.createdAt < $1.createdAt }) {
            categoryPopup.addItem(withTitle: category.name)
            categoryPopup.lastItem?.representedObject = category.id
        }

        if let active = store.settings.activeCategoryId,
           let item = categoryPopup.itemArray.first(where: { ($0.representedObject as? UUID) == active }) {
            categoryPopup.select(item)
        } else {
            categoryPopup.selectItem(at: 0)
        }
    }

    @objc private func toggleReminder() {
        store.updateSettings { $0.reminderEnabled = reminderCheckbox.state == .on }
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

    @objc private func selectCategory() {
        store.setActiveCategory(id: selectedCategoryId())
    }

    @objc private func createCategory() {
        promptForText(title: "新建分类", placeholder: "输入分类名称", initialText: "") { [weak self] name in
            self?.store.createCategory(name: name)
        }
    }

    @objc private func renameCategory() {
        guard let id = store.settings.activeCategoryId else {
            showError("请先选择一个具体分类。")
            return
        }
        promptForText(title: "重命名分类", placeholder: "输入分类名称", initialText: store.categoryName(for: id)) { [weak self] name in
            self?.store.renameCategory(id: id, name: name)
        }
    }

    @objc private func addMotto() {
        promptForMotto(title: "添加格言", initialText: "") { [weak self] text in
            guard let self else { return }
            self.store.addMotto(text: text, categoryId: self.store.settings.activeCategoryId)
        }
    }

    @objc private func editMotto() {
        guard let motto = selectedMotto() else { return }
        promptForMotto(title: "编辑格言", initialText: motto.text) { [weak self] text in
            self?.store.updateMotto(id: motto.id, text: text)
        }
    }

    @objc private func deleteMotto() {
        guard let motto = selectedMotto() else { return }
        let alert = NSAlert()
        alert.messageText = "删除这条格言？"
        alert.informativeText = motto.text
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            store.deleteMotto(id: motto.id)
        }
    }

    @objc private func toggleMottoEnabled() {
        guard let motto = selectedMotto() else { return }
        store.setMottoEnabled(id: motto.id, enabled: !motto.enabled)
    }

    @objc private func togglePinnedMotto() {
        guard let motto = selectedMotto() else { return }
        if store.settings.pinnedMottoId == motto.id {
            store.pinMotto(id: nil)
        } else if motto.enabled {
            store.pinMotto(id: motto.id)
        } else {
            showError("请先启用这条格言，再设置持续显示。")
        }
    }

    @objc private func importMottos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .plainText, .commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            promptForImportCategory { [weak self] categoryId in
                guard let self else { return }
                do {
                    try self.store.importMottos(from: url, categoryId: categoryId)
                    self.updateStatus("导入完成：\(self.store.categoryName(for: categoryId))。")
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
        promptForText(title: title, placeholder: "输入你的格言", initialText: initialText, onSave: onSave)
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

    private func promptForImportCategory(onSelect: @escaping (UUID?) -> Void) {
        let alert = NSAlert()
        alert.messageText = "导入到分类"
        alert.addButton(withTitle: "导入")
        alert.addButton(withTitle: "取消")

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 28))
        for category in store.categories.sorted(by: { $0.createdAt < $1.createdAt }) {
            popup.addItem(withTitle: category.name)
            popup.lastItem?.representedObject = category.id
        }
        if let active = store.settings.activeCategoryId,
           let item = popup.itemArray.first(where: { ($0.representedObject as? UUID) == active }) {
            popup.select(item)
        }
        alert.accessoryView = popup

        if alert.runModal() == .alertFirstButtonReturn {
            onSelect(popup.selectedItem?.representedObject as? UUID)
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.runModal()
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

        if identifier == "state" {
            var parts: [String] = []
            parts.append(motto.enabled ? "启用" : "禁用")
            if store.settings.pinnedMottoId == motto.id {
                parts.append("持续")
            }
            textField.stringValue = parts.joined(separator: " / ")
            textField.textColor = motto.enabled ? .secondaryLabelColor : .tertiaryLabelColor
        } else if identifier == "category" {
            textField.stringValue = store.categoryName(for: motto.categoryId)
            textField.textColor = motto.enabled ? .secondaryLabelColor : .tertiaryLabelColor
        } else {
            textField.stringValue = motto.text
            textField.textColor = motto.enabled ? .labelColor : .tertiaryLabelColor
        }
        return textField
    }
}
