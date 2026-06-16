import Foundation

protocol DataStoreObserver: AnyObject {
    func dataStoreDidChange(_ store: DataStore)
}

final class DataStore {
    static let uncategorizedCategoryName = "未分类"

    private(set) var mottos: [Motto]
    private(set) var categories: [MottoCategory]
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
            categories = decoded.categories
            settings = decoded.settings
        } else {
            mottos = []
            categories = []
            settings = .default
            save()
        }
        migrateCategoriesIfNeeded()
        reconcilePinnedMotto()
    }

    func addObserver(_ observer: DataStoreObserver) {
        observers.add(observer)
    }

    func allMottos() -> [Motto] {
        mottos.sorted { $0.createdAt < $1.createdAt }
    }

    func allMottos(in categoryId: UUID?) -> [Motto] {
        guard let categoryId else { return allMottos() }
        return allMottos().filter { $0.categoryId == categoryId }
    }

    func enabledMottos(in categoryId: UUID? = nil) -> [Motto] {
        allMottos(in: categoryId).filter(\.enabled)
    }

    func categoryName(for categoryId: UUID?) -> String {
        guard let categoryId else { return Self.uncategorizedCategoryName }
        return categories.first(where: { $0.id == categoryId })?.name ?? Self.uncategorizedCategoryName
    }

    func createCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !categories.contains(where: { $0.name == trimmed }) else { return }
        categories.append(MottoCategory(name: trimmed))
        persistAndNotify()
    }

    func renameCategory(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = categories.firstIndex(where: { $0.id == id }),
              !categories.contains(where: { $0.id != id && $0.name == trimmed }) else { return }
        categories[index].name = trimmed
        persistAndNotify()
    }

    func setActiveCategory(id: UUID?) {
        if let id, categories.contains(where: { $0.id == id }) {
            settings.activeCategoryId = id
        } else {
            settings.activeCategoryId = nil
        }
        settings.shownMottoIdsInCurrentCycle.removeAll()
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func addMotto(text: String, categoryId: UUID? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mottos.append(Motto(text: trimmed, categoryId: categoryId ?? defaultCategoryId()))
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

    func importMottos(from url: URL, categoryId: UUID? = nil) throws {
        let data = try Data(contentsOf: url)
        let imported: [Motto]
        if url.pathExtension.lowercased() == "json" {
            imported = try decoder.decode([Motto].self, from: data)
        } else {
            let content = String(decoding: data, as: UTF8.self)
            imported = content
                .split(whereSeparator: \.isNewline)
                .compactMap { line -> Motto? in
                    var text = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty,
                          text != "<!---->",
                          text != "\\",
                          !text.hasPrefix("###") else { return nil }
                    if text.hasPrefix("*") {
                        text.removeFirst()
                    }
                    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    while let first = text.first, first == "." || first == "。" {
                        text.removeFirst()
                    }
                    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return nil }
                    return Motto(text: text, categoryId: categoryId ?? defaultCategoryId())
                }
        }

        let targetCategoryId = categoryId ?? settings.activeCategoryId ?? defaultCategoryId()
        var seen = Set(mottos.filter { $0.categoryId == targetCategoryId }.map { $0.text })
        let unique = imported.compactMap { motto -> Motto? in
            let text = motto.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !seen.contains(text) else { return nil }
            seen.insert(text)
            var importedMotto = motto
            importedMotto.text = text
            importedMotto.categoryId = targetCategoryId
            return importedMotto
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
        let appData = AppData(mottos: mottos, categories: categories, settings: settings)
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
           !enabledMottos(in: settings.activeCategoryId).contains(where: { $0.id == pinned }) {
            settings.pinnedMottoId = nil
            settings.selectionMode = .randomCycle
        }
        if let active = settings.activeCategoryId,
           !categories.contains(where: { $0.id == active }) {
            settings.activeCategoryId = nil
        }
    }

    private func defaultCategoryId() -> UUID {
        migrateCategoriesIfNeeded()
        return categories.first(where: { $0.name == Self.uncategorizedCategoryName })?.id ?? categories[0].id
    }

    private func migrateCategoriesIfNeeded() {
        if categories.isEmpty {
            categories.append(MottoCategory(name: Self.uncategorizedCategoryName))
        }
        guard let uncategorizedId = categories.first(where: { $0.name == Self.uncategorizedCategoryName })?.id else { return }
        var changed = false
        for index in mottos.indices where mottos[index].categoryId == nil {
            mottos[index].categoryId = uncategorizedId
            changed = true
        }
        if changed {
            save()
        }
    }
}
