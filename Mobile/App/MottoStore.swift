import Foundation
import MottoPingCore
@preconcurrency import MultipeerConnectivity
import SwiftData
import UIKit
import WidgetKit

@MainActor
final class MottoStore: ObservableObject {
    let container: ModelContainer
    let cloudEnabled: Bool
    private let context: ModelContext
    private let deviceStore: LocalDeviceStore

    @Published private(set) var mottos: [StoredMotto] = []
    @Published private(set) var categories: [StoredCategory] = []
    @Published private(set) var preferences = StoredPreferences()
    @Published private(set) var currentMottoID: UUID?
    @Published var lastError: String?

    init(container: ModelContainer, cloudEnabled: Bool, deviceStore: LocalDeviceStore) {
        self.container = container
        self.cloudEnabled = cloudEnabled
        self.deviceStore = deviceStore
        context = ModelContext(container)
        reload()
    }

    var currentMotto: StoredMotto? {
        if selectionMode == .pinned,
           let pinned = preferences.pinnedMottoID,
           let motto = mottos.first(where: { $0.id == pinned && $0.enabled }) {
            return motto
        }
        return mottos.first(where: { $0.id == currentMottoID })
    }

    var selectionMode: MottoSelectionMode {
        MottoSelectionMode(rawValue: preferences.selectionModeRaw) ?? .randomCycle
    }

    var activeCategoryID: UUID? { preferences.activeCategoryID }
    var activeSubcategoryID: UUID? { preferences.activeSubcategoryID }
    var favoritesOnly: Bool { preferences.favoritesOnly }

    var mottoValues: [MottoValue] { mottos.map(\.value) }

    var topLevelCategories: [StoredCategory] {
        categories.filter { $0.parentID == nil }
    }

    func subcategories(for parentID: UUID?) -> [StoredCategory] {
        guard let parentID else { return [] }
        return categories.filter { $0.parentID == parentID }
    }

    func categoryName(for id: UUID?) -> String? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })?.name
    }

    func reload() {
        do {
            var mottoDescriptor = FetchDescriptor<StoredMotto>(sortBy: [SortDescriptor(\.createdAt)])
            mottoDescriptor.includePendingChanges = true
            mottos = try context.fetch(mottoDescriptor)
                .filter { $0.deletedAt == nil }
                .sorted(by: Self.mottoOrder)
            categories = try context.fetch(FetchDescriptor<StoredCategory>(sortBy: [SortDescriptor(\.createdAt)]))
                .filter { $0.deletedAt == nil }
                .sorted(by: Self.categoryOrder)
            let fetchedPreferences = try context.fetch(FetchDescriptor<StoredPreferences>())
            if let existing = fetchedPreferences.first {
                preferences = existing
            } else {
                let created = StoredPreferences()
                context.insert(created)
                preferences = created
                try context.save()
            }
            reconcileSelection()
            if currentMotto == nil { _ = nextMotto() }
            refreshWidgetSnapshot()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addMotto(text: String, categoryID: UUID?, subcategoryID: UUID?, enabled: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let validSubcategory = categories.contains { $0.id == subcategoryID && $0.parentID == categoryID }
        context.insert(StoredMotto(
            text: trimmed,
            categoryID: categoryID,
            subcategoryID: validSubcategory ? subcategoryID : nil,
            isFavorite: preferences.favoritesOnly,
            enabled: enabled
        ))
        commitAndReload()
    }

    func updateMotto(_ motto: StoredMotto, text: String, categoryID: UUID?, subcategoryID: UUID?, enabled: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        motto.text = trimmed
        motto.categoryID = categoryID
        motto.subcategoryID = categories.contains { $0.id == subcategoryID && $0.parentID == categoryID } ? subcategoryID : nil
        motto.enabled = enabled
        motto.updatedAt = Date()
        commitAndReload()
    }

    func deleteMotto(_ motto: StoredMotto) {
        motto.deletedAt = Date()
        motto.updatedAt = motto.deletedAt ?? Date()
        motto.enabled = false
        if preferences.pinnedMottoID == motto.id {
            preferences.pinnedMottoID = nil
            preferences.selectionModeRaw = preferences.previousRotatingModeRaw
        }
        deviceStore.selectionState.shownMottoIDs.removeAll { $0 == motto.id }
        if currentMottoID == motto.id { currentMottoID = nil }
        commitAndReload()
    }

    func toggleEnabled(_ motto: StoredMotto) {
        motto.enabled.toggle()
        motto.updatedAt = Date()
        if !motto.enabled, preferences.pinnedMottoID == motto.id {
            preferences.pinnedMottoID = nil
            preferences.selectionModeRaw = preferences.previousRotatingModeRaw
        }
        deviceStore.selectionState.shownMottoIDs.removeAll { $0 == motto.id }
        commitAndReload()
    }

    func toggleFavorite(_ motto: StoredMotto) {
        motto.isFavorite.toggle()
        motto.updatedAt = Date()
        deviceStore.selectionState.shownMottoIDs.removeAll { $0 == motto.id }
        if preferences.favoritesOnly, !motto.isFavorite, currentMottoID == motto.id {
            currentMottoID = nil
        }
        commitAndReload()
    }

    func createCategory(name: String, parentID: UUID? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let duplicate = categories.contains {
            $0.parentID == parentID && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }
        guard !duplicate else { return }
        context.insert(StoredCategory(name: trimmed, parentID: parentID))
        commitAndReload()
    }

    func renameCategory(_ category: StoredCategory, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let duplicate = categories.contains {
            $0.id != category.id && $0.parentID == category.parentID &&
            $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }
        guard !duplicate else { return }
        category.name = trimmed
        category.updatedAt = Date()
        commitAndReload()
    }

    func setMode(_ mode: MottoSelectionMode) {
        guard mode != .pinned else { return }
        preferences.selectionModeRaw = mode.rawValue
        preferences.previousRotatingModeRaw = mode.rawValue
        preferences.pinnedMottoID = nil
        preferences.updatedAt = Date()
        deviceStore.selectionState = SelectionState(mode: mode)
        commitAndReload()
    }

    func pin(_ motto: StoredMotto?) {
        if let motto, motto.enabled {
            if selectionMode != .pinned { preferences.previousRotatingModeRaw = selectionMode.rawValue }
            preferences.selectionModeRaw = MottoSelectionMode.pinned.rawValue
            preferences.pinnedMottoID = motto.id
            currentMottoID = motto.id
        } else {
            preferences.selectionModeRaw = preferences.previousRotatingModeRaw
            preferences.pinnedMottoID = nil
        }
        preferences.updatedAt = Date()
        commitAndReload()
    }

    func setActiveCategory(_ id: UUID?) {
        preferences.favoritesOnly = false
        preferences.activeCategoryID = topLevelCategories.contains(where: { $0.id == id }) ? id : nil
        preferences.activeSubcategoryID = nil
        resetSelectionForScopeChange()
    }

    func setActiveFavorites() {
        preferences.favoritesOnly = true
        preferences.activeCategoryID = nil
        preferences.activeSubcategoryID = nil
        resetSelectionForScopeChange()
    }

    func setActiveSubcategory(_ id: UUID?) {
        if let categoryID = preferences.activeCategoryID,
           subcategories(for: categoryID).contains(where: { $0.id == id }) {
            preferences.activeSubcategoryID = id
        } else {
            preferences.activeSubcategoryID = nil
        }
        resetSelectionForScopeChange()
    }

    @discardableResult
    func nextMotto(categoryID: UUID? = nil, subcategoryID: UUID? = nil) -> StoredMotto? {
        let resolvedCategoryID = categoryID ?? preferences.activeCategoryID
        let resolvedSubcategoryID = subcategoryID ?? (categoryID == nil ? preferences.activeSubcategoryID : nil)
        let resolvedFavoritesOnly = categoryID == nil && subcategoryID == nil && preferences.favoritesOnly
        var state = deviceStore.selectionState
        state.mode = selectionMode
        state.pinnedMottoID = preferences.pinnedMottoID
        let values = mottos.map(\.value)
        guard let next = MottoSelectionEngine.next(
            from: values,
            state: &state,
            categoryID: resolvedCategoryID,
            subcategoryID: resolvedSubcategoryID,
            favoritesOnly: resolvedFavoritesOnly
        ) else {
            currentMottoID = nil
            refreshWidgetSnapshot()
            return nil
        }
        deviceStore.selectionState = state
        currentMottoID = next.id
        refreshWidgetSnapshot()
        return mottos.first(where: { $0.id == next.id })
    }

    func motto(id: UUID) -> StoredMotto? { mottos.first { $0.id == id } }

    func refreshWidgetSnapshot() {
        let enabled = mottos.filter { motto in
            guard motto.enabled else { return false }
            if let categoryID = preferences.activeCategoryID, motto.categoryID != categoryID { return false }
            if let subcategoryID = preferences.activeSubcategoryID, motto.subcategoryID != subcategoryID { return false }
            if preferences.favoritesOnly, !motto.isFavorite { return false }
            return true
        }.map {
            WidgetMotto(id: $0.id, text: $0.text, createdAt: $0.createdAt)
        }
        let snapshot = WidgetSnapshot(
            mottos: enabled,
            currentMottoID: currentMottoID,
            selectionMode: selectionMode.rawValue,
            pinnedMottoID: preferences.pinnedMottoID,
            shownMottoIDs: deviceStore.selectionState.shownMottoIDs,
            updatedAt: Date()
        )
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func lanSyncSnapshot() -> LANSyncSnapshot {
        let allMottos = (try? context.fetch(FetchDescriptor<StoredMotto>())) ?? []
        let allCategories = (try? context.fetch(FetchDescriptor<StoredCategory>())) ?? []
        return LANSyncSnapshot(
            generatedAt: Date(),
            mottos: allMottos.map {
                LANSyncMotto(
                    id: $0.id, text: $0.text, categoryID: $0.categoryID,
                    subcategoryID: $0.subcategoryID, isFavorite: $0.isFavorite, createdAt: $0.createdAt,
                    updatedAt: $0.updatedAt, enabled: $0.enabled, deletedAt: $0.deletedAt
                )
            },
            categories: allCategories.map {
                LANSyncCategory(
                    id: $0.id, name: $0.name, parentID: $0.parentID,
                    createdAt: $0.createdAt, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt
                )
            },
            preferences: LANSyncPreferences(
                selectionMode: preferences.selectionModeRaw,
                pinnedMottoID: preferences.pinnedMottoID,
                activeCategoryID: preferences.activeCategoryID,
                activeSubcategoryID: preferences.activeSubcategoryID,
                favoritesOnly: preferences.favoritesOnly,
                updatedAt: preferences.updatedAt
            )
        )
    }

    func mergeLANSyncSnapshot(_ snapshot: LANSyncSnapshot) {
        do {
            let localMottos = try context.fetch(FetchDescriptor<StoredMotto>())
            var mottoByID = Dictionary(uniqueKeysWithValues: localMottos.map { ($0.id, $0) })
            for remote in snapshot.mottos {
                let remoteTimestamp = max(remote.updatedAt, remote.deletedAt ?? .distantPast)
                if let local = mottoByID[remote.id] {
                    let localTimestamp = max(local.updatedAt, local.deletedAt ?? .distantPast)
                    guard remoteTimestamp > localTimestamp else { continue }
                    local.text = remote.text
                    local.categoryID = remote.categoryID
                    local.subcategoryID = remote.subcategoryID
                    if let isFavorite = remote.isFavorite {
                        local.isFavorite = isFavorite
                    }
                    local.createdAt = remote.createdAt
                    local.updatedAt = remote.updatedAt
                    local.enabled = remote.enabled
                    local.deletedAt = remote.deletedAt
                } else {
                    let created = StoredMotto(
                        id: remote.id, text: remote.text, categoryID: remote.categoryID,
                        subcategoryID: remote.subcategoryID, isFavorite: remote.isFavorite ?? false, createdAt: remote.createdAt,
                        updatedAt: remote.updatedAt, enabled: remote.enabled, deletedAt: remote.deletedAt
                    )
                    context.insert(created)
                    mottoByID[remote.id] = created
                }
            }

            let localCategories = try context.fetch(FetchDescriptor<StoredCategory>())
            var categoryByID = Dictionary(uniqueKeysWithValues: localCategories.map { ($0.id, $0) })
            for remote in snapshot.categories {
                let remoteTimestamp = max(remote.updatedAt, remote.deletedAt ?? .distantPast)
                if let local = categoryByID[remote.id] {
                    let localTimestamp = max(local.updatedAt, local.deletedAt ?? .distantPast)
                    guard remoteTimestamp > localTimestamp else { continue }
                    local.name = remote.name
                    local.parentID = remote.parentID
                    local.createdAt = remote.createdAt
                    local.updatedAt = remote.updatedAt
                    local.deletedAt = remote.deletedAt
                } else {
                    let created = StoredCategory(
                        id: remote.id, name: remote.name, parentID: remote.parentID,
                        createdAt: remote.createdAt
                    )
                    created.updatedAt = remote.updatedAt
                    created.deletedAt = remote.deletedAt
                    context.insert(created)
                    categoryByID[remote.id] = created
                }
            }

            if snapshot.preferences.updatedAt > preferences.updatedAt {
                preferences.selectionModeRaw = snapshot.preferences.selectionMode
                preferences.pinnedMottoID = snapshot.preferences.pinnedMottoID
                preferences.activeCategoryID = snapshot.preferences.activeCategoryID
                preferences.activeSubcategoryID = snapshot.preferences.activeSubcategoryID
                if let favoritesOnly = snapshot.preferences.favoritesOnly {
                    preferences.favoritesOnly = favoritesOnly
                }
                preferences.previousRotatingModeRaw = snapshot.preferences.selectionMode == MottoSelectionMode.pinned.rawValue
                    ? MottoSelectionMode.randomCycle.rawValue : snapshot.preferences.selectionMode
                preferences.updatedAt = snapshot.preferences.updatedAt
            }
            try context.save()
            reload()
        } catch {
            lastError = "局域网同步失败：\(error.localizedDescription)"
        }
    }

    private func reconcileSelection() {
        if preferences.favoritesOnly {
            preferences.activeCategoryID = nil
            preferences.activeSubcategoryID = nil
        }
        if let categoryID = preferences.activeCategoryID,
           !topLevelCategories.contains(where: { $0.id == categoryID }) {
            preferences.activeCategoryID = nil
            preferences.activeSubcategoryID = nil
        }
        if let subcategoryID = preferences.activeSubcategoryID,
           !subcategories(for: preferences.activeCategoryID).contains(where: { $0.id == subcategoryID }) {
            preferences.activeSubcategoryID = nil
        }
        let scopedMottos = mottos.filter { motto in
            guard motto.enabled else { return false }
            if let categoryID = preferences.activeCategoryID, motto.categoryID != categoryID { return false }
            if let subcategoryID = preferences.activeSubcategoryID, motto.subcategoryID != subcategoryID { return false }
            if preferences.favoritesOnly, !motto.isFavorite { return false }
            return true
        }
        if preferences.selectionModeRaw == MottoSelectionMode.pinned.rawValue,
           !scopedMottos.contains(where: { $0.id == preferences.pinnedMottoID }) {
            preferences.pinnedMottoID = nil
            preferences.selectionModeRaw = preferences.previousRotatingModeRaw
            try? context.save()
        }
        deviceStore.selectionState.mode = selectionMode
        deviceStore.selectionState.pinnedMottoID = preferences.pinnedMottoID

        let widgetSnapshot = WidgetSnapshotStore.load()
        if widgetSnapshot.selectionMode == selectionMode.rawValue {
            let validIDs = Set(scopedMottos.map(\.id))
            deviceStore.selectionState.shownMottoIDs = widgetSnapshot.shownMottoIDs.filter { validIDs.contains($0) }
            if let widgetCurrentID = widgetSnapshot.currentMottoID,
               validIDs.contains(widgetCurrentID) {
                currentMottoID = widgetCurrentID
            }
        }
    }

    private func resetSelectionForScopeChange() {
        preferences.updatedAt = Date()
        deviceStore.selectionState.shownMottoIDs.removeAll()
        currentMottoID = nil
        commitAndReload()
    }

    private func commitAndReload() {
        do {
            try context.save()
            reload()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private static func mottoOrder(_ lhs: StoredMotto, _ rhs: StoredMotto) -> Bool {
        if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
        return lhs.createdAt < rhs.createdAt
    }

    private static func categoryOrder(_ lhs: StoredCategory, _ rhs: StoredCategory) -> Bool {
        if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
        return lhs.createdAt < rhs.createdAt
    }
}

struct LANSyncMotto: Codable {
    var id: UUID
    var text: String
    var categoryID: UUID?
    var subcategoryID: UUID?
    var isFavorite: Bool?
    var createdAt: Date
    var updatedAt: Date
    var enabled: Bool
    var deletedAt: Date?
}

struct LANSyncCategory: Codable {
    var id: UUID
    var name: String
    var parentID: UUID?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
}

struct LANSyncPreferences: Codable {
    var selectionMode: String
    var pinnedMottoID: UUID?
    var activeCategoryID: UUID?
    var activeSubcategoryID: UUID?
    var favoritesOnly: Bool?
    var updatedAt: Date
}

struct LANSyncSnapshot: Codable {
    var generatedAt: Date
    var mottos: [LANSyncMotto]
    var categories: [LANSyncCategory]
    var preferences: LANSyncPreferences
}

private struct LANSyncPacket: Codable {
    var requestID: UUID
    var isResponse: Bool
    var snapshot: LANSyncSnapshot
}

struct LANSyncPeer: Identifiable, Equatable {
    var id: String { name }
    var name: String
}

@MainActor
final class MobileLANSyncController: NSObject, ObservableObject {
    private static let serviceType = "mottoping-sync"
    private let store: MottoStore
    private let localPeer: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private var discovered: [String: MCPeerID] = [:]
    private var pendingPeerName: String?
    private var isActive = false
    private var pendingInvitationHandler: ((Bool, MCSession?) -> Void)?

    @Published private(set) var peers: [LANSyncPeer] = []
    @Published private(set) var statusText = "正在查找同一局域网中的 Mac…"
    @Published private(set) var isSyncing = false
    @Published private(set) var invitationPeerName: String?

    init(store: MottoStore) {
        self.store = store
        localPeer = MCPeerID(displayName: "\(UIDevice.current.name) · iPhone")
        session = MCSession(peer: localPeer, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: localPeer, discoveryInfo: ["platform": "iPhone"], serviceType: Self.serviceType)
        browser = MCNearbyServiceBrowser(peer: localPeer, serviceType: Self.serviceType)
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
    }

    deinit {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    func sync(with peer: LANSyncPeer) {
        guard let target = discovered[peer.name] else {
            statusText = "设备已离线，请稍后重试。"
            return
        }
        isSyncing = true
        pendingPeerName = peer.name
        statusText = "正在连接 \(peer.name)…"
        if session.connectedPeers.contains(target) {
            sendSnapshot(to: target, isResponse: false, requestID: UUID())
        } else {
            browser.invitePeer(target, to: session, withContext: nil, timeout: 20)
        }
    }

    func activate() {
        guard !isActive else { return }
        isActive = true
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        statusText = "正在查找同一局域网中的 Mac…"
    }

    func respondToInvitation(accept: Bool) {
        pendingInvitationHandler?(accept, accept ? session : nil)
        pendingInvitationHandler = nil
        invitationPeerName = nil
        statusText = accept ? "已允许连接，等待同步…" : "已拒绝局域网同步请求。"
    }

    private func sendSnapshot(to peer: MCPeerID, isResponse: Bool, requestID: UUID) {
        do {
            let packet = LANSyncPacket(requestID: requestID, isResponse: isResponse, snapshot: store.lanSyncSnapshot())
            let data = try JSONEncoder().encode(packet)
            try session.send(data, toPeers: [peer], with: .reliable)
            statusText = isResponse ? "正在回传合并后的数据…" : "正在交换格言和分类…"
        } catch {
            isSyncing = false
            statusText = "发送失败：\(error.localizedDescription)"
        }
    }

    private func receive(_ data: Data, from peer: MCPeerID) {
        do {
            let packet = try JSONDecoder().decode(LANSyncPacket.self, from: data)
            store.mergeLANSyncSnapshot(packet.snapshot)
            if packet.isResponse {
                isSyncing = false
                statusText = "同步完成 · \(Date().formatted(date: .omitted, time: .shortened))"
            } else {
                sendSnapshot(to: peer, isResponse: true, requestID: packet.requestID)
            }
        } catch {
            isSyncing = false
            statusText = "接收失败：\(error.localizedDescription)"
        }
    }
}

extension MobileLANSyncController: MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate, MCSessionDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        guard info?["platform"] == "Mac" else { return }
        Task { @MainActor in
            discovered[peerID.displayName] = peerID
            peers = discovered.keys.sorted().map { LANSyncPeer(name: $0) }
            statusText = peers.isEmpty ? "正在查找同一局域网中的 Mac…" : "找到 \(peers.count) 台 Mac"
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            discovered.removeValue(forKey: peerID.displayName)
            peers = discovered.keys.sorted().map { LANSyncPeer(name: $0) }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in statusText = "无法查找设备：\(error.localizedDescription)" }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor [weak self] in
            guard let self else {
                invitationHandler(false, nil)
                return
            }
            self.pendingInvitationHandler?(false, nil)
            self.pendingInvitationHandler = invitationHandler
            self.invitationPeerName = peerID.displayName
            self.statusText = "收到来自 \(peerID.displayName) 的同步请求。"
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in statusText = "无法开启局域网同步：\(error.localizedDescription)" }
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                if pendingPeerName == peerID.displayName {
                    pendingPeerName = nil
                    sendSnapshot(to: peerID, isResponse: false, requestID: UUID())
                }
            case .notConnected:
                if isSyncing {
                    isSyncing = false
                    statusText = "连接已断开，请重试。"
                }
            case .connecting:
                statusText = "正在建立加密连接…"
            @unknown default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in receive(data, from: peerID) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

private extension StoredMotto {
    var value: MottoValue {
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
