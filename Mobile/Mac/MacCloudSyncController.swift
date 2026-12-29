import AppKit
import Foundation
@preconcurrency import MultipeerConnectivity

private struct MacLANSyncMotto: Codable {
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

private struct MacLANSyncCategory: Codable {
    var id: UUID
    var name: String
    var parentID: UUID?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
}

private struct MacLANSyncPreferences: Codable {
    var selectionMode: String
    var pinnedMottoID: UUID?
    var activeCategoryID: UUID?
    var activeSubcategoryID: UUID?
    var favoritesOnly: Bool?
    var updatedAt: Date
}

private struct MacLANSyncSnapshot: Codable {
    var generatedAt: Date
    var mottos: [MacLANSyncMotto]
    var categories: [MacLANSyncCategory]
    var preferences: MacLANSyncPreferences
}

private struct MacLANSyncPacket: Codable {
    var requestID: UUID
    var isResponse: Bool
    var snapshot: MacLANSyncSnapshot
}

struct MacLANSyncPeer: Equatable {
    var name: String
}

final class MacLANSyncController: NSObject {
    private static let serviceType = "mottoping-sync"
    private let store: DataStore
    private let localPeer: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private var discovered: [String: MCPeerID] = [:]
    private var pendingPeerName: String?

    private(set) var peers: [MacLANSyncPeer] = []
    private(set) var statusText = "正在查找同一局域网中的 iPhone…"
    private(set) var isSyncing = false
    var onChange: (() -> Void)?

    init(store: DataStore) {
        self.store = store
        localPeer = MCPeerID(displayName: "\(Host.current().localizedName ?? "Mac") · Mac")
        session = MCSession(peer: localPeer, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: localPeer, discoveryInfo: ["platform": "Mac"], serviceType: Self.serviceType)
        browser = MCNearbyServiceBrowser(peer: localPeer, serviceType: Self.serviceType)
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
    }

    deinit {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    func sync(with peer: MacLANSyncPeer) {
        guard let target = discovered[peer.name] else {
            updateStatus("设备已离线，请稍后重试。", syncing: false)
            return
        }
        pendingPeerName = peer.name
        updateStatus("正在连接 \(peer.name)…", syncing: true)
        if session.connectedPeers.contains(target) {
            sendSnapshot(to: target, isResponse: false, requestID: UUID())
        } else {
            browser.invitePeer(target, to: session, withContext: nil, timeout: 20)
        }
    }

    private func snapshot() -> MacLANSyncSnapshot {
        let shared = store.sharedPreferencesValue()
        return MacLANSyncSnapshot(
            generatedAt: Date(),
            mottos: store.mottos.map {
                MacLANSyncMotto(
                    id: $0.id, text: $0.text, categoryID: $0.categoryId,
                    subcategoryID: $0.subcategoryId, isFavorite: $0.isFavorite, createdAt: $0.createdAt,
                    updatedAt: $0.updatedAt, enabled: $0.enabled, deletedAt: $0.deletedAt
                )
            },
            categories: store.categories.map {
                MacLANSyncCategory(
                    id: $0.id, name: $0.name, parentID: $0.parentId,
                    createdAt: $0.createdAt, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt
                )
            },
            preferences: MacLANSyncPreferences(
                selectionMode: shared.selectionMode.rawValue,
                pinnedMottoID: shared.pinnedMottoId,
                activeCategoryID: shared.activeCategoryId,
                activeSubcategoryID: shared.activeSubcategoryId,
                favoritesOnly: shared.favoritesOnly,
                updatedAt: shared.updatedAt
            )
        )
    }

    private func apply(_ remote: MacLANSyncSnapshot) {
        store.mergeLANContent(
            mottos: remote.mottos.map { remoteMotto in
                Motto(
                    id: remoteMotto.id, text: remoteMotto.text, categoryId: remoteMotto.categoryID,
                    subcategoryId: remoteMotto.subcategoryID,
                    isFavorite: remoteMotto.isFavorite ?? store.mottos.first(where: { $0.id == remoteMotto.id })?.isFavorite ?? false,
                    createdAt: remoteMotto.createdAt,
                    updatedAt: remoteMotto.updatedAt, enabled: remoteMotto.enabled, deletedAt: remoteMotto.deletedAt
                )
            },
            categories: remote.categories.map {
                MottoCategory(
                    id: $0.id, name: $0.name, parentId: $0.parentID,
                    createdAt: $0.createdAt, updatedAt: $0.updatedAt, deletedAt: $0.deletedAt
                )
            },
            preferences: MacLANSyncPreferencesToValue(remote.preferences)
        )
    }

    private func MacLANSyncPreferencesToValue(_ value: MacLANSyncPreferences) -> SharedPreferencesValue {
        SharedPreferencesValue(
            selectionMode: SelectionMode(rawValue: value.selectionMode) ?? .randomCycle,
            pinnedMottoId: value.pinnedMottoID,
            activeCategoryId: value.activeCategoryID,
            activeSubcategoryId: value.activeSubcategoryID,
            favoritesOnly: value.favoritesOnly ?? store.settings.favoritesOnly,
            updatedAt: value.updatedAt
        )
    }

    private func sendSnapshot(to peer: MCPeerID, isResponse: Bool, requestID: UUID) {
        do {
            let data = try JSONEncoder().encode(MacLANSyncPacket(requestID: requestID, isResponse: isResponse, snapshot: snapshot()))
            try session.send(data, toPeers: [peer], with: .reliable)
            updateStatus(isResponse ? "正在回传合并后的数据…" : "正在交换格言和分类…", syncing: true)
        } catch {
            updateStatus("发送失败：\(error.localizedDescription)", syncing: false)
        }
    }

    private func receive(_ data: Data, from peer: MCPeerID) {
        do {
            let packet = try JSONDecoder().decode(MacLANSyncPacket.self, from: data)
            apply(packet.snapshot)
            if packet.isResponse {
                updateStatus("同步完成 · \(Date().formatted(date: .omitted, time: .shortened))", syncing: false)
            } else {
                sendSnapshot(to: peer, isResponse: true, requestID: packet.requestID)
            }
        } catch {
            updateStatus("接收失败：\(error.localizedDescription)", syncing: false)
        }
    }

    private func updateStatus(_ text: String, syncing: Bool? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.statusText = text
            if let syncing { self.isSyncing = syncing }
            self.onChange?()
        }
    }
}

extension MacLANSyncController: MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate, MCSessionDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        guard info?["platform"] == "iPhone" else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.discovered[peerID.displayName] = peerID
            self.peers = self.discovered.keys.sorted().map(MacLANSyncPeer.init(name:))
            self.statusText = "找到 \(self.peers.count) 台 iPhone"
            self.onChange?()
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.discovered.removeValue(forKey: peerID.displayName)
            self.peers = self.discovered.keys.sorted().map(MacLANSyncPeer.init(name:))
            self.onChange?()
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        updateStatus("无法查找设备：\(error.localizedDescription)", syncing: false)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                invitationHandler(false, nil)
                return
            }
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "允许局域网同步？"
            alert.informativeText = "设备“\(peerID.displayName)”请求交换格言和分类。请只允许你正在操作的设备。"
            alert.addButton(withTitle: "允许")
            alert.addButton(withTitle: "拒绝")
            NSApp.activate(ignoringOtherApps: true)
            let accepted = alert.runModal() == .alertFirstButtonReturn
            invitationHandler(accepted, accepted ? self.session : nil)
            self.updateStatus(accepted ? "已允许 \(peerID.displayName) 连接，等待同步…" : "已拒绝 \(peerID.displayName) 的同步请求。", syncing: false)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        updateStatus("无法开启局域网同步：\(error.localizedDescription)", syncing: false)
    }

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch state {
            case .connected:
                if self.pendingPeerName == peerID.displayName {
                    self.pendingPeerName = nil
                    self.sendSnapshot(to: peerID, isResponse: false, requestID: UUID())
                }
            case .notConnected:
                if self.isSyncing { self.updateStatus("连接已断开，请重试。", syncing: false) }
            case .connecting:
                self.updateStatus("正在建立加密连接…", syncing: true)
            @unknown default: break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in self?.receive(data, from: peerID) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}
