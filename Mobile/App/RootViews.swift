import MottoPingCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: MottoStore
    @EnvironmentObject private var lanSync: MobileLANSyncController
    @State private var selectedTab = 0
    @State private var presentedMottoID: UUID?

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { TodayView() }
                .tabItem { Label("今日", systemImage: "quote.bubble") }
                .tag(0)
            NavigationStack { LibraryView() }
                .tabItem { Label("格言库", systemImage: "books.vertical") }
                .tag(1)
            NavigationStack { ReminderPlansView() }
                .tabItem { Label("提醒", systemImage: "bell") }
                .tag(2)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMottoFromNotification)) { note in
            presentedMottoID = note.object as? UUID
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMottoLibrary)) { _ in
            presentedMottoID = nil
            selectedTab = 1
        }
        .sheet(isPresented: Binding(
            get: { presentedMottoID != nil },
            set: { if !$0 { presentedMottoID = nil } }
        )) {
            NavigationStack {
                if let id = presentedMottoID, let motto = store.motto(id: id) {
                    MottoDetailView(motto: motto)
                } else {
                    ContentUnavailableView("这条格言已不存在", systemImage: "quote.bubble")
                }
            }
        }
        .alert("允许局域网同步？", isPresented: Binding(
            get: { lanSync.invitationPeerName != nil },
            set: { if !$0, lanSync.invitationPeerName != nil { lanSync.respondToInvitation(accept: false) } }
        )) {
            Button("允许") { lanSync.respondToInvitation(accept: true) }
            Button("拒绝", role: .cancel) { lanSync.respondToInvitation(accept: false) }
        } message: {
            Text("设备“\(lanSync.invitationPeerName ?? "未知设备")”请求交换格言和分类。请只允许你正在操作的设备。")
        }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: MottoStore
    @EnvironmentObject private var notifications: NotificationManager

    var body: some View {
        ScrollView {
            if let motto = store.currentMotto {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        if let category = store.categoryName(for: motto.categoryID) {
                            let subcategory = store.categoryName(for: motto.subcategoryID)
                            Text(subcategory.map { "\(category) / \($0)" } ?? category)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.selectionMode == .pinned {
                            Label("固定", systemImage: "pin.fill").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(motto.text)
                        .font(.system(.title2, design: .rounded, weight: .medium))
                        .lineSpacing(8)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Button { UIPasteboard.general.string = motto.text } label: { Label("复制", systemImage: "doc.on.doc") }
                        Spacer()
                        Button { store.toggleFavorite(motto) } label: {
                            Label(motto.isFavorite ? "取消收藏" : "收藏", systemImage: motto.isFavorite ? "star.fill" : "star")
                        }
                        Spacer()
                        Button { store.pin(store.selectionMode == .pinned ? nil : motto) } label: {
                            Label(store.selectionMode == .pinned ? "取消固定" : "固定", systemImage: "pin")
                        }
                        Spacer()
                        Button { store.nextMotto() } label: { Label("换一句", systemImage: "arrow.clockwise") }
                            .disabled(store.selectionMode == .pinned)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                .padding()
            } else {
                ContentUnavailableView(
                    "还没有可展示的格言",
                    systemImage: "quote.bubble",
                    description: Text("请在格言库添加或启用一条格言。")
                )
                .padding(.top, 80)
            }
        }
        .navigationTitle("今日")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("展示模式", selection: Binding(
                        get: { store.selectionMode },
                        set: { if $0 != .pinned { store.setMode($0) } }
                    )) {
                        Text("随机不重复").tag(MottoSelectionMode.randomCycle)
                        Text("按顺序").tag(MottoSelectionMode.sequentialCycle)
                    }
                    Button("暂停 1 小时") { notifications.pauseForOneHour() }
                    Button("今天不再提醒") { notifications.pauseForToday() }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var store: MottoStore
    @State private var searchText = ""
    @State private var showingEditor = false
    @State private var pendingDeletion: StoredMotto?

    private var filtered: [StoredMotto] {
        store.mottos.filter { motto in
            if let categoryID = store.activeCategoryID, motto.categoryID != categoryID { return false }
            if let subcategoryID = store.activeSubcategoryID, motto.subcategoryID != subcategoryID { return false }
            if store.favoritesOnly, !motto.isFavorite { return false }
            return searchText.isEmpty || motto.text.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("一级分类", selection: Binding(
                    get: { activeScopeID },
                    set: { setActiveScope($0) }
                )) {
                    Text("全部").tag("all")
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
                Text("这里选择的分类同时决定今日格言和桌面组件的展示范围。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("格言（\(filtered.count)）") {
                ForEach(filtered) { motto in
                    NavigationLink { MottoDetailView(motto: motto) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(motto.text).lineLimit(3)
                            HStack {
                                Text(store.categoryName(for: motto.subcategoryID) ?? store.categoryName(for: motto.categoryID) ?? "未分类")
                                Spacer()
                                if motto.isFavorite { Image(systemName: "star.fill") }
                                Image(systemName: motto.enabled ? "checkmark.circle.fill" : "pause.circle")
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button(motto.isFavorite ? "取消收藏" : "收藏") { store.toggleFavorite(motto) }
                            .tint(.yellow)
                        Button(motto.enabled ? "禁用" : "启用") { store.toggleEnabled(motto) }
                            .tint(motto.enabled ? .orange : .green)
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) { pendingDeletion = motto }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索格言")
        .navigationTitle("格言库")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink { CategoryManagerView() } label: { Image(systemName: "folder") }
                Button { showingEditor = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showingEditor) { NavigationStack { MottoEditorView() } }
        .confirmationDialog("删除这条格言？", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let pendingDeletion { store.deleteMotto(pendingDeletion) }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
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
}

struct MottoDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: MottoStore
    let motto: StoredMotto
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            Text(motto.text)
                .font(.title3).lineSpacing(7).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle("格言详情")
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = motto.text }
                Spacer()
                Button(motto.isFavorite ? "取消收藏" : "收藏", systemImage: motto.isFavorite ? "star.fill" : "star") {
                    store.toggleFavorite(motto)
                }
                Spacer()
                Button(store.selectionMode == .pinned && store.preferences.pinnedMottoID == motto.id ? "取消固定" : "固定", systemImage: "pin") {
                    store.pin(store.preferences.pinnedMottoID == motto.id ? nil : motto)
                }
                Spacer()
                Button("编辑", systemImage: "pencil") { editing = true }
                Spacer()
                Button("删除", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .sheet(isPresented: $editing) { NavigationStack { MottoEditorView(motto: motto) } }
        .confirmationDialog("删除这条格言？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) { store.deleteMotto(motto); dismiss() }
        }
    }
}
