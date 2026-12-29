import Foundation

struct WidgetMotto: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var createdAt: Date
}

struct WidgetSnapshot: Codable, Equatable {
    var mottos: [WidgetMotto]
    var currentMottoID: UUID?
    var selectionMode: String
    var pinnedMottoID: UUID?
    var shownMottoIDs: [UUID]
    var historyMottoIDs: [UUID]?
    var forwardMottoIDs: [UUID]?
    var currentTextPage: Int?
    var updatedAt: Date

    static let empty = WidgetSnapshot(
        mottos: [],
        currentMottoID: nil,
        selectionMode: "randomCycle",
        pinnedMottoID: nil,
        shownMottoIDs: [],
        historyMottoIDs: nil,
        forwardMottoIDs: nil,
        currentTextPage: nil,
        updatedAt: Date()
    )

    var currentMotto: WidgetMotto? {
        if selectionMode == "pinned",
           let pinnedMottoID,
           let pinned = mottos.first(where: { $0.id == pinnedMottoID }) {
            return pinned
        }
        if let currentMottoID,
           let current = mottos.first(where: { $0.id == currentMottoID }) {
            return current
        }
        return mottos.first
    }

    var canGoBack: Bool {
        (historyMottoIDs?.count ?? 0) > 1
    }
}

enum WidgetSnapshotStore {
    static let appGroupID = "group.com.mottoping.shared"
    private static let key = "widget.snapshot.v1"

    static func load() -> WidgetSnapshot {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    @discardableResult
    static func advance() -> WidgetSnapshot {
        var snapshot = load()
        guard !snapshot.mottos.isEmpty, snapshot.selectionMode != "pinned" else { return snapshot }

        let validIDs = Set(snapshot.mottos.map(\.id))
        snapshot.shownMottoIDs = snapshot.shownMottoIDs.filter { validIDs.contains($0) }
        var history = (snapshot.historyMottoIDs ?? snapshot.currentMottoID.map { [$0] } ?? [])
            .filter { validIDs.contains($0) }
        var forward = (snapshot.forwardMottoIDs ?? []).filter { validIDs.contains($0) }

        if let forwardID = forward.popLast(),
           snapshot.mottos.contains(where: { $0.id == forwardID }) {
            snapshot.currentMottoID = forwardID
            if history.last != forwardID { history.append(forwardID) }
            snapshot.historyMottoIDs = Array(history.suffix(100))
            snapshot.forwardMottoIDs = forward
            snapshot.currentTextPage = 0
            snapshot.updatedAt = Date()
            save(snapshot)
            return snapshot
        }

        var remaining = snapshot.mottos.filter { !snapshot.shownMottoIDs.contains($0.id) }
        if remaining.isEmpty {
            snapshot.shownMottoIDs.removeAll()
            remaining = snapshot.mottos
        }

        let next: WidgetMotto
        if snapshot.selectionMode == "sequentialCycle" {
            next = remaining.sorted { lhs, rhs in
                if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
                return lhs.createdAt < rhs.createdAt
            }[0]
        } else {
            next = remaining.randomElement() ?? remaining[0]
        }
        snapshot.currentMottoID = next.id
        snapshot.shownMottoIDs.append(next.id)
        if history.last != next.id { history.append(next.id) }
        snapshot.historyMottoIDs = Array(history.suffix(100))
        snapshot.forwardMottoIDs = []
        snapshot.currentTextPage = 0
        snapshot.updatedAt = Date()
        save(snapshot)
        return snapshot
    }

    @discardableResult
    static func retreat() -> WidgetSnapshot {
        var snapshot = load()
        guard !snapshot.mottos.isEmpty, snapshot.selectionMode != "pinned" else { return snapshot }

        let validIDs = Set(snapshot.mottos.map(\.id))
        var history = (snapshot.historyMottoIDs ?? snapshot.currentMottoID.map { [$0] } ?? [])
            .filter { validIDs.contains($0) }
        guard history.count > 1, let currentID = history.popLast() else { return snapshot }

        var forward = (snapshot.forwardMottoIDs ?? []).filter { validIDs.contains($0) }
        forward.append(currentID)
        snapshot.currentMottoID = history.last
        snapshot.historyMottoIDs = history
        snapshot.forwardMottoIDs = forward
        snapshot.currentTextPage = 0
        snapshot.updatedAt = Date()
        save(snapshot)
        return snapshot
    }

    @discardableResult
    static func changeTextPage(by offset: Int) -> WidgetSnapshot {
        var snapshot = load()
        guard let motto = snapshot.currentMotto else { return snapshot }
        let pages = WidgetTextPaginator.pages(for: motto.text)
        guard pages.count > 1 else { return snapshot }
        snapshot.currentTextPage = min(max((snapshot.currentTextPage ?? 0) + offset, 0), pages.count - 1)
        snapshot.updatedAt = Date()
        save(snapshot)
        return snapshot
    }
}

enum WidgetTextPaginator {
    static let maximumCharactersPerPage = 125
    private static let preferredBreaks = Set<Character>("。！？；!?;：:\n")

    static func pages(for text: String) -> [String] {
        let characters = Array(text)
        guard characters.count > maximumCharactersPerPage else { return [text] }

        var result: [String] = []
        var start = 0
        while start < characters.count {
            var end = min(start + maximumCharactersPerPage, characters.count)
            if end < characters.count {
                let earliestPreferredBreak = start + maximumCharactersPerPage * 3 / 5
                if let breakIndex = stride(from: end - 1, through: earliestPreferredBreak, by: -1)
                    .first(where: { preferredBreaks.contains(characters[$0]) }) {
                    end = breakIndex + 1
                }
            }
            let page = String(characters[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !page.isEmpty { result.append(page) }
            start = end
        }
        return result.isEmpty ? [text] : result
    }
}

enum WidgetBackgroundStore {
    static let fileName = "widget-large-background.jpg"

    static func loadData() -> Data? {
        guard let url = fileURL else { return nil }
        return try? Data(contentsOf: url)
    }

    static func save(_ data: Data) throws {
        guard let url = fileURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        try data.write(to: url, options: .atomic)
    }

    static func remove() throws {
        guard let url = fileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshotStore.appGroupID)?
            .appendingPathComponent(fileName)
    }
}
