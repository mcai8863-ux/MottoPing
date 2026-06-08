import Foundation

protocol DataStoreObserver: AnyObject {
    func dataStoreDidChange(_ store: DataStore)
}

final class DataStore {
    private(set) var mottos: [Motto]
    private(set) var settings: AppSettings

    private let dataURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var observers = NSHashTable<AnyObject>.weakObjects()

    init() {
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MottoPing", isDirectory: true)
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        dataURL = supportDirectory.appendingPathComponent("data.json")

        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: dataURL),
           let decoded = try? decoder.decode(AppData.self, from: data) {
            mottos = decoded.mottos
            settings = decoded.settings
        } else {
            mottos = []
            settings = .default
            save()
        }
        reconcilePinnedMotto()
    }

    func addObserver(_ observer: DataStoreObserver) {
        observers.add(observer)
    }

    func allMottos() -> [Motto] {
        mottos.sorted { $0.createdAt < $1.createdAt }
    }

    func enabledMottos() -> [Motto] {
        allMottos().filter(\.enabled)
    }

    func addMotto(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mottos.append(Motto(text: trimmed))
        persistAndNotify()
    }

    func updateMotto(id: UUID, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = mottos.firstIndex(where: { $0.id == id }) else { return }
        mottos[index].text = trimmed
        mottos[index].updatedAt = Date()
        persistAndNotify()
    }

    func deleteMotto(id: UUID) {
        mottos.removeAll { $0.id == id }
        settings.shownMottoIdsInCurrentCycle.removeAll { $0 == id }
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func setMottoEnabled(id: UUID, enabled: Bool) {
        guard let index = mottos.firstIndex(where: { $0.id == id }) else { return }
        mottos[index].enabled = enabled
        mottos[index].updatedAt = Date()
        settings.shownMottoIdsInCurrentCycle.removeAll { $0 == id }
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func pinMotto(id: UUID?) {
        if let id, mottos.contains(where: { $0.id == id && $0.enabled }) {
            settings.pinnedMottoId = id
            settings.selectionMode = .pinned
        } else {
            settings.pinnedMottoId = nil
            settings.selectionMode = .randomCycle
        }
        persistAndNotify()
    }

    func updateSettings(_ transform: (inout AppSettings) -> Void) {
        transform(&settings)
        clampSettings()
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func markShown(_ id: UUID) {
        guard !settings.shownMottoIdsInCurrentCycle.contains(id) else { return }
        settings.shownMottoIdsInCurrentCycle.append(id)
        save()
    }

    func resetCycle(keepingShown ids: [UUID] = []) {
        settings.shownMottoIdsInCurrentCycle = ids
        save()
    }

    func importMottos(from url: URL) throws {
        let data = try Data(contentsOf: url)
        let imported: [Motto]
        if url.pathExtension.lowercased() == "json" {
            imported = try decoder.decode([Motto].self, from: data)
        } else {
            let content = String(decoding: data, as: UTF8.self)
            imported = content
                .split(whereSeparator: \.isNewline)
                .map { line in
                    let text = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                    return Motto(text: text)
                }
                .filter { !$0.text.isEmpty }
        }

        var seen = Set(mottos.map { $0.text })
        let unique = imported.filter { motto in
            guard !seen.contains(motto.text) else { return false }
            seen.insert(motto.text)
            return true
        }
        mottos.append(contentsOf: unique)
        persistAndNotify()
    }

    func exportMottos(to url: URL) throws {
        if url.pathExtension.lowercased() == "json" {
            let data = try encoder.encode(allMottos())
            try data.write(to: url, options: .atomic)
        } else {
            let lines = allMottos().map(\.text).joined(separator: "\n")
            try lines.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func persistAndNotify() {
        save()
        notifyObservers()
    }

    private func save() {
        let appData = AppData(mottos: mottos, settings: settings)
        if let data = try? encoder.encode(appData) {
            try? data.write(to: dataURL, options: .atomic)
        }
    }

    private func notifyObservers() {
        for observer in observers.allObjects {
            (observer as? DataStoreObserver)?.dataStoreDidChange(self)
        }
    }

    private func clampSettings() {
        settings.intervalSeconds = min(max(settings.intervalSeconds, 60), 14_400)
        settings.displayDurationSeconds = min(max(settings.displayDurationSeconds, 5), 600)
    }

    private func reconcilePinnedMotto() {
        if let pinned = settings.pinnedMottoId,
           !mottos.contains(where: { $0.id == pinned && $0.enabled }) {
            settings.pinnedMottoId = nil
            settings.selectionMode = .randomCycle
        }
    }
}
