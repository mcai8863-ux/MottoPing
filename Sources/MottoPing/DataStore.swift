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
    private(set) var lastPersistenceError: String?
    var onPersistenceError: ((String) -> Void)?

    init() {
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MottoPing", isDirectory: true)
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        dataURL = supportDirectory.appendingPathComponent("data.json")

        // The original non-sandboxed Mac app stored its library directly in the
        // user's Application Support folder. The CloudKit-enabled app is
        // sandboxed, so copy that library into the container the first time it
        // launches instead of making the user import it again.
        let legacyDataURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MottoPing/data.json")
        let sourceDataURL = FileManager.default.fileExists(atPath: dataURL.path)
            ? dataURL
            : legacyDataURL

        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: sourceDataURL),
           let decoded = try? decoder.decode(AppData.self, from: data) {
            mottos = decoded.mottos
            categories = decoded.categories
            settings = decoded.settings
            if sourceDataURL != dataURL {
                save()
            }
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
        mottos.filter { $0.deletedAt == nil }.sorted(by: Self.mottoOrder)
    }

    func allMottos(
        in categoryId: UUID?,
        subcategoryId: UUID? = nil,
        favoritesOnly: Bool = false
    ) -> [Motto] {
        var result = allMottos()
        if let categoryId {
            result = result.filter { $0.categoryId == categoryId }
        }
        if let subcategoryId {
            result = result.filter { $0.subcategoryId == subcategoryId }
        }
        if favoritesOnly {
            result = result.filter(\.isFavorite)
        }
        return result
    }

    func enabledMottos(
        in categoryId: UUID? = nil,
        subcategoryId: UUID? = nil,
        favoritesOnly: Bool = false
    ) -> [Motto] {
        allMottos(
            in: categoryId,
            subcategoryId: subcategoryId,
            favoritesOnly: favoritesOnly
        ).filter(\.enabled)
    }

    func activeFilteredMottos(enabledOnly: Bool = false) -> [Motto] {
        let mottos = allMottos(
            in: settings.activeCategoryId,
            subcategoryId: settings.activeSubcategoryId,
            favoritesOnly: settings.favoritesOnly
        )
        return enabledOnly ? mottos.filter(\.enabled) : mottos
    }

    func topLevelCategories() -> [MottoCategory] {
        categories.filter { $0.deletedAt == nil && $0.parentId == nil }.sorted(by: Self.categoryOrder)
    }

    func subcategories(for parentId: UUID) -> [MottoCategory] {
        categories.filter { $0.deletedAt == nil && $0.parentId == parentId }.sorted(by: Self.categoryOrder)
    }

    func activeFilterDescription() -> String {
        if settings.favoritesOnly { return "收藏" }
        guard let categoryId = settings.activeCategoryId else { return "全部格言" }
        let name = categoryName(for: categoryId)
        guard let subcategoryId = settings.activeSubcategoryId else { return name }
        return "\(name) / \(categoryName(for: subcategoryId))"
    }

    func categoryName(for categoryId: UUID?) -> String {
        guard let categoryId else { return Self.uncategorizedCategoryName }
        return categories.first(where: { $0.id == categoryId })?.name ?? Self.uncategorizedCategoryName
    }

    func createCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !topLevelCategories().contains(where: { $0.name == trimmed }) else { return }
        categories.append(MottoCategory(name: trimmed))
        persistAndNotify()
    }

    func createSubcategory(name: String, parentId: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              topLevelCategories().contains(where: { $0.id == parentId }) else { return }
        guard !subcategories(for: parentId).contains(where: { $0.name == trimmed }) else { return }
        categories.append(MottoCategory(name: trimmed, parentId: parentId))
        persistAndNotify()
    }

    func renameCategory(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = categories.firstIndex(where: { $0.id == id }) else { return }
        let parentId = categories[index].parentId
        let siblings = categories.filter { $0.parentId == parentId && $0.id != id }
        guard !siblings.contains(where: { $0.name == trimmed }) else { return }
        categories[index].name = trimmed
        categories[index].updatedAt = Date()
        persistAndNotify()
    }

    func setActiveCategory(id: UUID?) {
        settings.favoritesOnly = false
        if let id, topLevelCategories().contains(where: { $0.id == id }) {
            settings.activeCategoryId = id
        } else {
            settings.activeCategoryId = nil
        }
        settings.activeSubcategoryId = nil
        settings.shownMottoIdsInCurrentCycle.removeAll()
        settings.sharedPreferencesUpdatedAt = Date()
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func setActiveFavorites() {
        settings.favoritesOnly = true
        settings.activeCategoryId = nil
        settings.activeSubcategoryId = nil
        settings.shownMottoIdsInCurrentCycle.removeAll()
        settings.sharedPreferencesUpdatedAt = Date()
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func setActiveSubcategory(id: UUID?) {
        guard let categoryId = settings.activeCategoryId else {
            settings.activeSubcategoryId = nil
            settings.sharedPreferencesUpdatedAt = Date()
            reconcilePinnedMotto()
            persistAndNotify()
            return
        }
        if let id,
           let subcategory = subcategories(for: categoryId).first(where: { $0.id == id }) {
            settings.activeSubcategoryId = subcategory.id
        } else {
            settings.activeSubcategoryId = nil
        }
        settings.shownMottoIdsInCurrentCycle.removeAll()
        settings.sharedPreferencesUpdatedAt = Date()
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func addMotto(text: String, categoryId: UUID? = nil, subcategoryId: UUID? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let resolvedCategoryId = categoryId ?? settings.activeCategoryId ?? defaultCategoryId()
        let resolvedSubcategoryId = resolveSubcategoryId(
            subcategoryId ?? settings.activeSubcategoryId,
            categoryId: resolvedCategoryId
        )
        mottos.append(Motto(
            text: trimmed,
            categoryId: resolvedCategoryId,
            subcategoryId: resolvedSubcategoryId,
            sortOrder: nextMottoSortOrder(),
            isFavorite: settings.favoritesOnly
        ))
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
        deleteMottos(ids: [id])
    }

    func deleteMottos(ids: [UUID]) {
        let idSet = Set(ids)
        guard !idSet.isEmpty else { return }
        let deletionDate = Date()
        for index in mottos.indices where idSet.contains(mottos[index].id) {
            mottos[index].deletedAt = deletionDate
            mottos[index].updatedAt = deletionDate
            mottos[index].enabled = false
        }
        settings.shownMottoIdsInCurrentCycle.removeAll { idSet.contains($0) }
        if let pinned = settings.pinnedMottoId, idSet.contains(pinned) {
            settings.pinnedMottoId = nil
            settings.selectionMode = .randomCycle
            settings.sharedPreferencesUpdatedAt = Date()
        }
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

    func setMottoFavorite(id: UUID, isFavorite: Bool) {
        guard let index = mottos.firstIndex(where: { $0.id == id && $0.deletedAt == nil }),
              mottos[index].isFavorite != isFavorite else { return }
        mottos[index].isFavorite = isFavorite
        mottos[index].updatedAt = Date()
        settings.shownMottoIdsInCurrentCycle.removeAll { $0 == id }
        reconcilePinnedMotto()
        persistAndNotify()
    }

    func toggleMottoFavorite(id: UUID) {
        guard let motto = mottos.first(where: { $0.id == id && $0.deletedAt == nil }) else { return }
        setMottoFavorite(id: id, isFavorite: !motto.isFavorite)
    }

    func pinMotto(id: UUID?) {
        if let id, mottos.contains(where: { $0.id == id && $0.enabled }) {
            settings.pinnedMottoId = id
            settings.selectionMode = .pinned
        } else {
            settings.pinnedMottoId = nil
            if settings.selectionMode == .pinned {
                settings.selectionMode = .randomCycle
            }
        }
        settings.sharedPreferencesUpdatedAt = Date()
        persistAndNotify()
    }

    func setRotatingSelectionMode(_ mode: SelectionMode) {
        guard mode == .randomCycle || mode == .sequentialCycle else { return }
        settings.selectionMode = mode
        settings.pinnedMottoId = nil
        settings.shownMottoIdsInCurrentCycle.removeAll()
        settings.sharedPreferencesUpdatedAt = Date()
        persistAndNotify()
    }

    func sharedPreferencesValue() -> SharedPreferencesValue {
        SharedPreferencesValue(
            selectionMode: settings.selectionMode,
            pinnedMottoId: settings.pinnedMottoId,
            activeCategoryId: settings.activeCategoryId,
            activeSubcategoryId: settings.activeSubcategoryId,
            favoritesOnly: settings.favoritesOnly,
            updatedAt: settings.sharedPreferencesUpdatedAt
        )
    }

    func mergeCloudContent(
        mottos cloudMottos: [Motto],
        mottoDeletions: [UUID: Date],
        categories cloudCategories: [MottoCategory],
        preferences cloudPreferences: SharedPreferencesValue?
    ) {
        var changed = false
        var mottoByID = Dictionary(uniqueKeysWithValues: mottos.map { ($0.id, $0) })

        for (id, deletedAt) in mottoDeletions {
            if let local = mottoByID[id], local.updatedAt <= deletedAt {
                mottoByID.removeValue(forKey: id)
                changed = true
            }
        }
        for cloudMotto in cloudMottos {
            if let deletedAt = mottoDeletions[cloudMotto.id], deletedAt >= cloudMotto.updatedAt {
                continue
            }
            if let local = mottoByID[cloudMotto.id] {
                if cloudMotto.updatedAt > local.updatedAt {
                    mottoByID[cloudMotto.id] = cloudMotto
                    changed = true
                }
            } else {
                mottoByID[cloudMotto.id] = cloudMotto
                changed = true
            }
        }

        var categoryByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        for cloudCategory in cloudCategories {
            if let local = categoryByID[cloudCategory.id] {
                if cloudCategory.updatedAt > local.updatedAt {
                    categoryByID[cloudCategory.id] = cloudCategory
                    changed = true
                }
            } else {
                categoryByID[cloudCategory.id] = cloudCategory
                changed = true
            }
        }

        if let cloudPreferences,
           cloudPreferences.updatedAt > settings.sharedPreferencesUpdatedAt {
            settings.selectionMode = cloudPreferences.selectionMode
            settings.pinnedMottoId = cloudPreferences.pinnedMottoId
            settings.activeCategoryId = cloudPreferences.activeCategoryId
            settings.activeSubcategoryId = cloudPreferences.activeSubcategoryId
            settings.favoritesOnly = cloudPreferences.favoritesOnly
            settings.sharedPreferencesUpdatedAt = cloudPreferences.updatedAt
            settings.shownMottoIdsInCurrentCycle.removeAll()
            changed = true
        }

        guard changed else { return }
        mottos = mottoByID.values.sorted(by: Self.mottoOrder)
        categories = categoryByID.values.sorted(by: Self.categoryOrder)
        reconcilePinnedMotto()
        save()
        notifyObservers()
    }

    func mergeLANContent(
        mottos remoteMottos: [Motto],
        categories remoteCategories: [MottoCategory],
        preferences remotePreferences: SharedPreferencesValue?
    ) {
        var changed = false
        var mottoByID = Dictionary(uniqueKeysWithValues: mottos.map { ($0.id, $0) })
        for remote in remoteMottos {
            let remoteTimestamp = max(remote.updatedAt, remote.deletedAt ?? .distantPast)
            if let local = mottoByID[remote.id] {
                let localTimestamp = max(local.updatedAt, local.deletedAt ?? .distantPast)
                if remoteTimestamp > localTimestamp {
                    mottoByID[remote.id] = remote
                    changed = true
                }
            } else {
                mottoByID[remote.id] = remote
                changed = true
            }
        }

        var categoryByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        for remote in remoteCategories {
            let remoteTimestamp = max(remote.updatedAt, remote.deletedAt ?? .distantPast)
            if let local = categoryByID[remote.id] {
                let localTimestamp = max(local.updatedAt, local.deletedAt ?? .distantPast)
                if remoteTimestamp > localTimestamp {
                    categoryByID[remote.id] = remote
                    changed = true
                }
            } else {
                categoryByID[remote.id] = remote
                changed = true
            }
        }

        if let remotePreferences,
           remotePreferences.updatedAt > settings.sharedPreferencesUpdatedAt {
            settings.selectionMode = remotePreferences.selectionMode
            settings.pinnedMottoId = remotePreferences.pinnedMottoId
            settings.activeCategoryId = remotePreferences.activeCategoryId
            settings.activeSubcategoryId = remotePreferences.activeSubcategoryId
            settings.favoritesOnly = remotePreferences.favoritesOnly
            settings.sharedPreferencesUpdatedAt = remotePreferences.updatedAt
            settings.shownMottoIdsInCurrentCycle.removeAll()
            changed = true
        }

        guard changed else { return }
        mottos = mottoByID.values.sorted(by: Self.mottoOrder)
        categories = categoryByID.values.sorted(by: Self.categoryOrder)
        reconcilePinnedMotto()
        save()
        notifyObservers()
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

    @discardableResult
    func importMottos(
        from url: URL,
        categoryId: UUID? = nil,
        subcategoryId: UUID? = nil
    ) throws -> Int {
        let data = try Data(contentsOf: url)
        let imported: [Motto]
        let isJSONImport = url.pathExtension.lowercased() == "json"
        if isJSONImport {
            imported = try decoder.decode([Motto].self, from: data)
        } else {
            let content = String(decoding: data, as: UTF8.self)
            imported = parsePlainTextMottos(from: content, categoryId: categoryId ?? defaultCategoryId())
        }

        let targetCategoryId = categoryId ?? settings.activeCategoryId ?? defaultCategoryId()
        let targetSubcategoryId = resolveSubcategoryId(subcategoryId, categoryId: targetCategoryId)
        var seen = Set(
            mottos
                .filter {
                    $0.categoryId == targetCategoryId && $0.subcategoryId == targetSubcategoryId
                }
                .map(\.text)
        )
        let unique = imported.compactMap { motto -> Motto? in
            let text = motto.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !seen.contains(text) else { return nil }
            seen.insert(text)
            var importedMotto = motto
            importedMotto.text = text
            importedMotto.categoryId = targetCategoryId
            importedMotto.subcategoryId = targetSubcategoryId
            return importedMotto
        }
        mottos.append(contentsOf: unique)
        if !isJSONImport {
            applyPlainTextImportOrder(
                imported,
                categoryId: targetCategoryId,
                subcategoryId: targetSubcategoryId
            )
        }
        persistAndNotify()
        return unique.count
    }

    private func normalizeImportContent(_ content: String) -> String {
        var normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if normalized.hasPrefix("\u{FEFF}") {
            normalized.removeFirst()
        }
        return normalized
    }

    private func isDividerLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.allSatisfy { $0 == "-" }
    }

    private func isQuestionHeaderLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first == "Q" else { return false }
        let digits = trimmed.dropFirst().prefix { $0.isNumber }
        guard !digits.isEmpty else { return false }
        let next = trimmed.index(trimmed.startIndex, offsetBy: digits.count)
        guard next < trimmed.endIndex else { return false }
        return trimmed[next] == "_" || trimmed[next] == "."
    }

    private func isChapterHeaderLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("第"),
              let chapterMarker = trimmed.firstIndex(of: "章") else { return false }
        let numberStart = trimmed.index(after: trimmed.startIndex)
        guard numberStart < chapterMarker else { return false }
        let chapterNumber = trimmed[numberStart..<chapterMarker]
        let chineseNumerals = "零〇一二三四五六七八九十百千"
        return chapterNumber.allSatisfy { $0.isNumber || chineseNumerals.contains($0) }
    }

    private func splitPlainTextBlocks(from content: String) -> [String] {
        let normalized = normalizeImportContent(content)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        if lines.contains(where: isDividerLine) {
            var current: [String] = []
            var collected: [String] = []
            for line in lines {
                if isDividerLine(line) {
                    let block = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !block.isEmpty {
                        collected.append(block)
                    }
                    current = []
                } else {
                    current.append(line)
                }
            }
            let block = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !block.isEmpty {
                collected.append(block)
            }
            return collected
        }

        if normalized.contains("\n---\n") {
            return normalized
                .components(separatedBy: "\n---\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        let headerIndexes = lines.enumerated().compactMap { index, line in
            isQuestionHeaderLine(line) ? index : nil
        }
        if headerIndexes.count >= 2 {
            var collected: [String] = []
            for (position, start) in headerIndexes.enumerated() {
                let end = position + 1 < headerIndexes.count ? headerIndexes[position + 1] : lines.count
                let block = lines[start..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !block.isEmpty {
                    collected.append(block)
                }
            }
            return collected
        }

        return lines
    }

    private func parsePlainTextMottos(from content: String, categoryId: UUID) -> [Motto] {
        let blocks = splitPlainTextBlocks(from: content)
        return blocks.compactMap { block in
            sanitizeImportedMottoText(block).map { Motto(text: $0, categoryId: categoryId) }
        }
    }

    private func sanitizeImportedMottoText(_ block: String) -> String? {
        var text = block.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              text != "<!---->",
              text != "\\",
              !text.hasPrefix("###"),
              !(isChapterHeaderLine(text) && !text.contains("\n")),
              !isDividerLine(text) else { return nil }
        if text.hasPrefix("*") {
            text.removeFirst()
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("\n") {
            while let first = text.first, first == "." || first == "。" {
                text.removeFirst()
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty else { return nil }
        return text
    }

    private func applyPlainTextImportOrder(
        _ imported: [Motto],
        categoryId: UUID,
        subcategoryId: UUID?
    ) {
        var targetIndexByText: [String: Int] = [:]
        for index in mottos.indices {
            let motto = mottos[index]
            guard motto.deletedAt == nil,
                  motto.categoryId == categoryId,
                  motto.subcategoryId == subcategoryId else { continue }
            targetIndexByText[motto.text] = index
        }

        var seen = Set<String>()
        let orderedTexts = imported.compactMap { motto -> String? in
            let text = motto.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text).inserted else { return nil }
            return text
        }
        let startOrder = nextMottoSortOrder()
        let updateDate = Date()
        for (offset, text) in orderedTexts.enumerated() {
            guard let index = targetIndexByText[text] else { continue }
            mottos[index].sortOrder = startOrder + Int64(offset)
            mottos[index].updatedAt = updateDate
        }
        if settings.activeCategoryId == categoryId,
           settings.activeSubcategoryId == subcategoryId {
            settings.shownMottoIdsInCurrentCycle.removeAll()
        }
    }

    func exportMottos(to url: URL) throws {
        if url.pathExtension.lowercased() == "json" {
            let data = try encoder.encode(allMottos())
            try data.write(to: url, options: .atomic)
        } else {
            let blocks = allMottos().map(\.text)
            let content = blocks.joined(separator: "\n---\n")
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func persistAndNotify() {
        save()
        notifyObservers()
    }

    @discardableResult
    private func save() -> Bool {
        let appData = AppData(mottos: mottos, categories: categories, settings: settings)
        do {
            let data = try encoder.encode(appData)
            try data.write(to: dataURL, options: .atomic)
            lastPersistenceError = nil
            return true
        } catch {
            let message = "无法保存数据：\(error.localizedDescription)"
            lastPersistenceError = message
            NSLog("MottoPing persistence error: %@", message)
            onPersistenceError?(message)
            return false
        }
    }

    private func notifyObservers() {
        for observer in observers.allObjects {
            (observer as? DataStoreObserver)?.dataStoreDidChange(self)
        }
    }

    private func nextMottoSortOrder() -> Int64 {
        (mottos.compactMap(\.sortOrder).max() ?? Int64(mottos.count)) + 1
    }

    private func clampSettings() {
        settings.intervalSeconds = min(max(settings.intervalSeconds, 60), 14_400)
        settings.displayDurationSeconds = min(max(settings.displayDurationSeconds, 5), 600)
        if settings.favoritesOnly {
            settings.activeCategoryId = nil
            settings.activeSubcategoryId = nil
        }
    }

    private func reconcilePinnedMotto() {
        if let pinned = settings.pinnedMottoId,
           !enabledMottos(
               in: settings.activeCategoryId,
               subcategoryId: settings.activeSubcategoryId,
               favoritesOnly: settings.favoritesOnly
           ).contains(where: { $0.id == pinned }) {
            settings.pinnedMottoId = nil
            settings.selectionMode = .randomCycle
            settings.sharedPreferencesUpdatedAt = Date()
        }
        if let active = settings.activeCategoryId,
           !topLevelCategories().contains(where: { $0.id == active }) {
            settings.activeCategoryId = nil
            settings.activeSubcategoryId = nil
        }
        if let activeSubcategory = settings.activeSubcategoryId {
            let valid = categories.contains { category in
                category.id == activeSubcategory &&
                category.parentId == settings.activeCategoryId
            }
            if !valid {
                settings.activeSubcategoryId = nil
            }
        }
    }

    private func resolveSubcategoryId(_ subcategoryId: UUID?, categoryId: UUID) -> UUID? {
        guard let subcategoryId,
              subcategories(for: categoryId).contains(where: { $0.id == subcategoryId }) else {
            return nil
        }
        return subcategoryId
    }

    private func defaultCategoryId() -> UUID {
        migrateCategoriesIfNeeded()
        return categories.first(where: { $0.name == Self.uncategorizedCategoryName && $0.parentId == nil })?.id ?? categories.first(where: { $0.parentId == nil })!.id
    }

    private func migrateCategoriesIfNeeded() {
        if categories.isEmpty {
            categories.append(MottoCategory(name: Self.uncategorizedCategoryName))
        }
        guard let uncategorizedId = categories.first(where: { $0.name == Self.uncategorizedCategoryName && $0.parentId == nil })?.id else { return }
        var changed = false
        for index in mottos.indices where mottos[index].categoryId == nil {
            mottos[index].categoryId = uncategorizedId
            changed = true
        }
        if changed {
            save()
        }
    }

    private static func mottoOrder(_ lhs: Motto, _ rhs: Motto) -> Bool {
        if let lhsOrder = lhs.sortOrder,
           let rhsOrder = rhs.sortOrder,
           lhsOrder != rhsOrder {
            return lhsOrder < rhsOrder
        }
        if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
        return lhs.createdAt < rhs.createdAt
    }

    private static func categoryOrder(_ lhs: MottoCategory, _ rhs: MottoCategory) -> Bool {
        if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
        return lhs.createdAt < rhs.createdAt
    }
}
