import MottoPingCore
import PhotosUI
import SwiftUI
import UserNotifications
import WidgetKit

struct MottoEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: MottoStore
    let motto: StoredMotto?
    @State private var text: String
    @State private var categoryID: UUID?
    @State private var subcategoryID: UUID?
    @State private var enabled: Bool

    init(motto: StoredMotto? = nil) {
        self.motto = motto
        _text = State(initialValue: motto?.text ?? "")
        _categoryID = State(initialValue: motto?.categoryID)
        _subcategoryID = State(initialValue: motto?.subcategoryID)
        _enabled = State(initialValue: motto?.enabled ?? true)
    }

    var body: some View {
        Form {
            Section("格言正文") {
                TextEditor(text: $text).frame(minHeight: 180)
                Text("不限制长度；通知或组件可能截断，详情页始终显示全文。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("分类") {
                Picker("一级分类", selection: $categoryID) {
                    Text("未分类").tag(UUID?.none)
                    ForEach(store.topLevelCategories) { Text($0.name).tag(Optional($0.id)) }
                }
                .onChange(of: categoryID) { _, _ in subcategoryID = nil }
                if categoryID != nil {
                    Picker("二级分类", selection: $subcategoryID) {
                        Text("无").tag(UUID?.none)
                        ForEach(store.subcategories(for: categoryID)) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            }
            Toggle("参与提醒和轮播", isOn: $enabled)
        }
        .navigationTitle(motto == nil ? "添加格言" : "编辑格言")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    if let motto {
                        store.updateMotto(motto, text: text, categoryID: categoryID, subcategoryID: subcategoryID, enabled: enabled)
                    } else {
                        store.addMotto(text: text, categoryID: categoryID, subcategoryID: subcategoryID, enabled: enabled)
                    }
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

struct CategoryManagerView: View {
    @EnvironmentObject private var store: MottoStore
    @State private var parentForNewSubcategory: UUID?
    @State private var editingCategory: StoredCategory?
    @State private var promptTitle = ""
    @State private var promptText = ""
    @State private var showingPrompt = false

    var body: some View {
        List {
            ForEach(store.topLevelCategories) { category in
                Section {
                    ForEach(store.subcategories(for: category.id)) { subcategory in
                        Button { beginRename(subcategory) } label: {
                            Label(subcategory.name, systemImage: "folder")
                        }
                        .buttonStyle(.plain)
                    }
                    Button("添加二级分类", systemImage: "plus") { beginCreateSubcategory(parentID: category.id) }
                } header: {
                    Button { beginRename(category) } label: {
                        HStack { Text(category.name); Image(systemName: "pencil") }
                    }
                }
            }
        }
        .navigationTitle("分类")
        .toolbar { Button("添加一级分类", systemImage: "plus") { beginCreateTopLevel() } }
        .alert(promptTitle, isPresented: $showingPrompt) {
            TextField("分类名称", text: $promptText)
            Button("取消", role: .cancel) {}
            Button("保存") { savePrompt() }
        }
    }

    private func beginCreateTopLevel() {
        editingCategory = nil; parentForNewSubcategory = nil; promptText = ""
        promptTitle = "添加一级分类"; showingPrompt = true
    }

    private func beginCreateSubcategory(parentID: UUID) {
        editingCategory = nil; parentForNewSubcategory = parentID; promptText = ""
        promptTitle = "添加二级分类"; showingPrompt = true
    }

    private func beginRename(_ category: StoredCategory) {
        editingCategory = category; parentForNewSubcategory = nil; promptText = category.name
        promptTitle = "重命名分类"; showingPrompt = true
    }

    private func savePrompt() {
        if let editingCategory { store.renameCategory(editingCategory, name: promptText) }
        else { store.createCategory(name: promptText, parentID: parentForNewSubcategory) }
    }
}

struct ReminderPlansView: View {
    @EnvironmentObject private var store: MottoStore
    @EnvironmentObject private var deviceStore: LocalDeviceStore
    @EnvironmentObject private var notifications: NotificationManager
    @State private var editingPlan: ReminderPlanValue?
    @State private var showingSettings = false

    var body: some View {
        List {
            if deviceStore.reminderPlans.isEmpty {
                ContentUnavailableView(
                    "还没有提醒计划",
                    systemImage: "bell.badge",
                    description: Text("创建计划后，MottoPing 会在指定时段按间隔提醒。")
                )
            }
            ForEach(deviceStore.reminderPlans) { plan in
                Button { editingPlan = plan } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(plan.name).font(.headline)
                            Spacer()
                            Image(systemName: plan.enabled ? "checkmark.circle.fill" : "pause.circle")
                        }
                        Text("每隔 \(intervalDescription(plan.intervalMinutes)) · \(timeText(plan.startMinuteOfDay))–\(timeText(plan.endMinuteOfDay))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("预计每天 \(ReminderScheduleCalculator.estimatedOccurrencesPerDay(for: plan)) 次")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("删除", role: .destructive) { deviceStore.deletePlan(id: plan.id) }
                }
            }
            Section("快捷操作") {
                Button("暂停 1 小时", systemImage: "pause.circle") { notifications.pauseForOneHour() }
                Button("今天不再提醒", systemImage: "moon") { notifications.pauseForToday() }
                if deviceStore.pauseUntil != nil {
                    Button("恢复提醒", systemImage: "play.circle") { notifications.resume() }
                }
                Button("立即测试一条通知", systemImage: "bell") {
                    Task { await notifications.testNotification(with: store.currentMotto.map(\.notificationValue)) }
                }
            }
            if let through = deviceStore.scheduledThrough {
                Section { LabeledContent("已排程至", value: through.formatted(date: .abbreviated, time: .shortened)) }
            }
        }
        .navigationTitle("提醒")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                Button { editingPlan = ReminderPlanValue() } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $editingPlan) { plan in NavigationStack { ReminderPlanEditorView(plan: plan) } }
        .sheet(isPresented: $showingSettings) { NavigationStack { NotificationSettingsView() } }
    }

    private func timeText(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    private func intervalDescription(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) 分钟" : minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes) 分钟" }
}

struct ReminderPlanEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: MottoStore
    @EnvironmentObject private var deviceStore: LocalDeviceStore
    @EnvironmentObject private var notifications: NotificationManager
    @State private var plan: ReminderPlanValue

    init(plan: ReminderPlanValue) { _plan = State(initialValue: plan) }

    var body: some View {
        Form {
            Section {
                TextField("计划名称", text: $plan.name)
                Toggle("启用", isOn: $plan.enabled)
            }
            Section("频率") {
                Menu {
                    ForEach([5, 15, 30, 60, 120], id: \.self) { value in
                        Button(intervalLabel(value)) { plan.intervalMinutes = value }
                    }
                } label: {
                    LabeledContent("快捷选择", value: intervalLabel(plan.intervalMinutes))
                }
                Stepper(value: $plan.intervalMinutes, in: 5...1440, step: 5) {
                    LabeledContent("自定义间隔", value: intervalLabel(plan.intervalMinutes))
                }
                DatePicker("开始", selection: minuteBinding(\ReminderPlanValue.startMinuteOfDay), displayedComponents: .hourAndMinute)
                DatePicker("结束", selection: minuteBinding(\ReminderPlanValue.endMinuteOfDay), displayedComponents: .hourAndMinute)
                Text("预计每天 \(ReminderScheduleCalculator.estimatedOccurrencesPerDay(for: plan)) 次")
                    .foregroundStyle(.secondary)
            }
            Section("重复") {
                ForEach(Array(1...7), id: \.self) { weekday in
                    Toggle(weekdayName(weekday), isOn: weekdayBinding(weekday))
                }
            }
            Section("格言范围") {
                Picker("一级分类", selection: $plan.categoryID) {
                    Text("全部格言").tag(UUID?.none)
                    ForEach(store.topLevelCategories) { Text($0.name).tag(Optional($0.id)) }
                }
                .onChange(of: plan.categoryID) { _, _ in plan.subcategoryID = nil }
                if plan.categoryID != nil {
                    Picker("二级分类", selection: $plan.subcategoryID) {
                        Text("全部二级").tag(UUID?.none)
                        ForEach(store.subcategories(for: plan.categoryID)) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                Toggle("播放声音", isOn: $plan.soundEnabled)
            }
        }
        .navigationTitle("提醒计划")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    plan.updatedAt = Date()
                    deviceStore.upsert(plan)
                    Task {
                        if notifications.authorizationStatus == .notDetermined { _ = await notifications.requestAuthorization() }
                    }
                    dismiss()
                }
                .disabled(plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func minuteBinding(_ keyPath: WritableKeyPath<ReminderPlanValue, Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: plan[keyPath: keyPath] / 60, minute: plan[keyPath: keyPath] % 60, second: 0, of: Date()) ?? Date()
        } set: { value in
            plan[keyPath: keyPath] = Calendar.current.component(.hour, from: value) * 60 + Calendar.current.component(.minute, from: value)
        }
    }

    private func weekdayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding { plan.repeatWeekdays.contains(weekday) } set: { enabled in
            if enabled { plan.repeatWeekdays.insert(weekday) } else { plan.repeatWeekdays.remove(weekday) }
        }
    }

    private func weekdayName(_ weekday: Int) -> String {
        Calendar.current.shortWeekdaySymbols[weekday - 1]
    }

    private func intervalLabel(_ minutes: Int) -> String {
        if minutes == 60 { return "1 小时" }
        if minutes == 120 { return "2 小时" }
        if minutes == 1440 { return "24 小时" }
        if minutes > 60, minutes.isMultiple(of: 60) { return "\(minutes / 60) 小时" }
        return "\(minutes) 分钟"
    }
}

struct NotificationSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var store: MottoStore
    @EnvironmentObject private var notifications: NotificationManager
    @EnvironmentObject private var lanSync: MobileLANSyncController

    var body: some View {
        Form {
            Section("通知显示位置") {
                settingsRow("锁定屏幕", value: settingText(notifications.lockScreenSetting))
                settingsRow("顶部横幅", value: bannerText)
                settingsRow("通知中心", value: settingText(notifications.notificationCenterSetting))
                Button("管理通知显示位置", systemImage: "gear") { notifications.openSystemNotificationSettings() }
            }
            Section("权限") {
                LabeledContent("通知权限", value: authorizationText)
                if notifications.authorizationStatus == .notDetermined {
                    Button("允许通知") { Task { _ = await notifications.requestAuthorization() } }
                }
            }
            Section("格言展示范围") {
                Picker("一级分类", selection: Binding(
                    get: { activeScopeID },
                    set: { setActiveScope($0) }
                )) {
                    Text("全部格言").tag("all")
                    Text("收藏").tag("favorites")
                    ForEach(store.topLevelCategories) { Text($0.name).tag($0.id.uuidString) }
                }
                if store.activeCategoryID != nil, !store.favoritesOnly {
                    Picker("二级分类", selection: Binding(
                        get: { store.activeSubcategoryID },
                        set: { store.setActiveSubcategory($0) }
                    )) {
                        Text("全部二级").tag(UUID?.none)
                        ForEach(store.subcategories(for: store.activeCategoryID)) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                Text("今日格言、默认轮播和桌面组件只展示这个范围内已启用的格言。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("同步方式") {
                LabeledContent("内容同步", value: "局域网手动同步")
                Text("不使用 iCloud。Mac 和 iPhone 同时打开 MottoPing，并连接同一局域网后手动同步。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mac / iPhone 同步") {
                if lanSync.peers.isEmpty {
                    Label("正在查找 Mac", systemImage: "wifi")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(lanSync.peers) { peer in
                        Button {
                            lanSync.sync(with: peer)
                        } label: {
                            HStack {
                                Label(peer.name, systemImage: "laptopcomputer")
                                Spacer()
                                if lanSync.isSyncing { ProgressView() }
                                else { Text("同步").foregroundStyle(.secondary) }
                            }
                        }
                        .disabled(lanSync.isSyncing)
                    }
                }
                Text(lanSync.statusText).font(.caption).foregroundStyle(.secondary)
                Text("两端需同时打开 MottoPing 并连接同一局域网。同步会双向合并，以最后编辑时间较新的内容为准。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("桌面大号组件") {
                NavigationLink("设置伪透明背景") { WidgetBackgroundSettingsView() }
                Text("选择当前主屏幕壁纸截图，并按组件位置裁切。更换壁纸或移动组件后需要重新设置。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
        .onAppear { lanSync.activate() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await notifications.refreshSettings() } }
        }
    }

    private var activeScopeID: String {
        if store.favoritesOnly { return "favorites" }
        return store.activeCategoryID?.uuidString ?? "all"
    }

    private func setActiveScope(_ scope: String) {
        if scope == "favorites" {
            store.setActiveFavorites()
        } else if scope == "all" {
            store.setActiveCategory(nil)
        } else {
            store.setActiveCategory(UUID(uuidString: scope))
        }
    }

    private func settingsRow(_ title: String, value: String) -> some View {
        Button { notifications.openSystemNotificationSettings() } label: {
            HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption) }
        }.buttonStyle(.plain)
    }

    private func settingText(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .enabled: return "已开启"
        case .disabled: return "已关闭"
        default: return "不支持"
        }
    }

    private var bannerText: String {
        guard notifications.alertSetting == .enabled else { return "已关闭" }
        switch notifications.alertStyle { case .banner: return "已开启"; case .alert: return "持续提醒"; default: return "已关闭" }
    }

    private var authorizationText: String {
        switch notifications.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "已允许"
        case .denied: return "已拒绝"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }
}

private enum LargeWidgetPosition: String, CaseIterable, Identifiable {
    case top = "顶部"
    case middle = "中部"
    case bottom = "底部"

    var id: String { rawValue }

    var normalizedY: CGFloat {
        switch self {
        case .top: 0.078
        case .middle: 0.263
        case .bottom: 0.448
        }
    }
}

struct WidgetBackgroundSettingsView: View {
    @State private var pickerItem: PhotosPickerItem?
    @State private var sourceData: Data?
    @State private var previewImage: UIImage?
    @State private var position = LargeWidgetPosition.top
    @State private var statusText = WidgetBackgroundStore.loadData() == nil ? "尚未设置" : "已设置"

    var body: some View {
        Form {
            Section("1. 准备截图") {
                Text("在一个空白主屏幕页面截屏，截图中不要放置组件。MottoPing 会截取大号组件所在区域作为背景。")
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("选择主屏幕截图", systemImage: "photo")
                }
            }
            Section("2. 选择组件位置") {
                Picker("位置", selection: $position) {
                    ForEach(LargeWidgetPosition.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("请把组件放在这里选择的纵向位置。不同机型可能存在几像素误差，可重新截屏校准。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let previewImage {
                Section("裁切预览") {
                    Image(uiImage: previewImage)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                }
            }
            Section {
                Button("应用到大号组件", systemImage: "checkmark.circle") { applyBackground() }
                    .disabled(sourceData == nil)
                if WidgetBackgroundStore.loadData() != nil {
                    Button("移除伪透明背景", systemImage: "trash", role: .destructive) {
                        try? WidgetBackgroundStore.remove()
                        previewImage = nil
                        statusText = "已移除"
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
                LabeledContent("状态", value: statusText)
            }
        }
        .navigationTitle("组件背景")
        .onChange(of: pickerItem) { _, item in
            Task {
                sourceData = try? await item?.loadTransferable(type: Data.self)
                updatePreview()
            }
        }
        .onChange(of: position) { _, _ in updatePreview() }
    }

    private func updatePreview() {
        guard let sourceData, let image = UIImage(data: sourceData) else {
            previewImage = nil
            return
        }
        previewImage = cropWidgetBackground(from: image, position: position)
    }

    private func applyBackground() {
        guard let image = previewImage,
              let data = image.jpegData(compressionQuality: 0.94) else { return }
        do {
            try WidgetBackgroundStore.save(data)
            statusText = "已应用；返回桌面查看"
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            statusText = "保存失败：\(error.localizedDescription)"
        }
    }

    private func cropWidgetBackground(from image: UIImage, position: LargeWidgetPosition) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let rect = CGRect(
            x: width * 0.065,
            y: height * position.normalizedY,
            width: width * 0.87,
            height: height * 0.424
        ).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard rect.width > 0, rect.height > 0, let cropped = cgImage.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
    }
}

private extension StoredMotto {
    var notificationValue: MottoValue {
        MottoValue(
            id: id,
            text: text,
            categoryID: categoryID,
            subcategoryID: subcategoryID,
            isFavorite: isFavorite,
            createdAt: createdAt,
            updatedAt: updatedAt,
            enabled: enabled
        )
    }
}
