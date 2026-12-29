import Foundation

struct Motto: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var categoryId: UUID?
    var subcategoryId: UUID?
    var sortOrder: Int64?
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date
    var enabled: Bool
    var deletedAt: Date?

    init(
        id: UUID = UUID(),
        text: String,
        categoryId: UUID? = nil,
        subcategoryId: UUID? = nil,
        sortOrder: Int64? = nil,
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        enabled: Bool = true,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.categoryId = categoryId
        self.subcategoryId = subcategoryId
        self.sortOrder = sortOrder
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
        self.deletedAt = deletedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case categoryId
        case subcategoryId
        case sortOrder
        case isFavorite
        case createdAt
        case updatedAt
        case enabled
        case deletedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        categoryId = try container.decodeIfPresent(UUID.self, forKey: .categoryId)
        subcategoryId = try container.decodeIfPresent(UUID.self, forKey: .subcategoryId)
        sortOrder = try container.decodeIfPresent(Int64.self, forKey: .sortOrder)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
    }
}

struct MottoCategory: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var parentId: UUID?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        parentId: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.parentId = parentId
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case parentId
        case createdAt
        case updatedAt
        case deletedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        parentId = try container.decodeIfPresent(UUID.self, forKey: .parentId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
    }

    var isSubcategory: Bool { parentId != nil }
}

enum SelectionMode: String, Codable {
    case randomCycle
    case sequentialCycle
    case pinned
}

struct AppSettings: Codable, Equatable {
    var reminderEnabled: Bool
    var intervalSeconds: Int
    var displayDurationSeconds: Int
    var launchAtLogin: Bool
    var selectionMode: SelectionMode
    var shownMottoIdsInCurrentCycle: [UUID]
    var pinnedMottoId: UUID?
    var activeCategoryId: UUID?
    var activeSubcategoryId: UUID?
    var favoritesOnly: Bool
    var sharedPreferencesUpdatedAt: Date

    static let `default` = AppSettings(
        reminderEnabled: true,
        intervalSeconds: 300,
        displayDurationSeconds: 60,
        launchAtLogin: false,
        selectionMode: .randomCycle,
        shownMottoIdsInCurrentCycle: [],
        pinnedMottoId: nil,
        activeCategoryId: nil,
        activeSubcategoryId: nil,
        favoritesOnly: false,
        sharedPreferencesUpdatedAt: Date.distantPast
    )

    private enum CodingKeys: String, CodingKey {
        case reminderEnabled
        case intervalSeconds
        case displayDurationSeconds
        case launchAtLogin
        case selectionMode
        case shownMottoIdsInCurrentCycle
        case pinnedMottoId
        case activeCategoryId
        case activeSubcategoryId
        case favoritesOnly
        case sharedPreferencesUpdatedAt
    }

    init(
        reminderEnabled: Bool,
        intervalSeconds: Int,
        displayDurationSeconds: Int,
        launchAtLogin: Bool,
        selectionMode: SelectionMode,
        shownMottoIdsInCurrentCycle: [UUID],
        pinnedMottoId: UUID?,
        activeCategoryId: UUID?,
        activeSubcategoryId: UUID?,
        favoritesOnly: Bool = false,
        sharedPreferencesUpdatedAt: Date = .distantPast
    ) {
        self.reminderEnabled = reminderEnabled
        self.intervalSeconds = intervalSeconds
        self.displayDurationSeconds = displayDurationSeconds
        self.launchAtLogin = launchAtLogin
        self.selectionMode = selectionMode
        self.shownMottoIdsInCurrentCycle = shownMottoIdsInCurrentCycle
        self.pinnedMottoId = pinnedMottoId
        self.activeCategoryId = activeCategoryId
        self.activeSubcategoryId = activeSubcategoryId
        self.favoritesOnly = favoritesOnly
        self.sharedPreferencesUpdatedAt = sharedPreferencesUpdatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reminderEnabled = try container.decode(Bool.self, forKey: .reminderEnabled)
        intervalSeconds = try container.decode(Int.self, forKey: .intervalSeconds)
        displayDurationSeconds = try container.decode(Int.self, forKey: .displayDurationSeconds)
        launchAtLogin = try container.decode(Bool.self, forKey: .launchAtLogin)
        selectionMode = try container.decode(SelectionMode.self, forKey: .selectionMode)
        shownMottoIdsInCurrentCycle = try container.decode([UUID].self, forKey: .shownMottoIdsInCurrentCycle)
        pinnedMottoId = try container.decodeIfPresent(UUID.self, forKey: .pinnedMottoId)
        activeCategoryId = try container.decodeIfPresent(UUID.self, forKey: .activeCategoryId)
        activeSubcategoryId = try container.decodeIfPresent(UUID.self, forKey: .activeSubcategoryId)
        favoritesOnly = try container.decodeIfPresent(Bool.self, forKey: .favoritesOnly) ?? false
        sharedPreferencesUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .sharedPreferencesUpdatedAt) ?? .distantPast
    }
}

struct SharedPreferencesValue: Equatable {
    var selectionMode: SelectionMode
    var pinnedMottoId: UUID?
    var activeCategoryId: UUID?
    var activeSubcategoryId: UUID?
    var favoritesOnly: Bool
    var updatedAt: Date
}

struct AppData: Codable {
    var mottos: [Motto]
    var categories: [MottoCategory]
    var settings: AppSettings

    static let empty = AppData(mottos: [], categories: [], settings: .default)

    private enum CodingKeys: String, CodingKey {
        case mottos
        case categories
        case settings
    }

    init(mottos: [Motto], categories: [MottoCategory], settings: AppSettings) {
        self.mottos = mottos
        self.categories = categories
        self.settings = settings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mottos = try container.decode([Motto].self, forKey: .mottos)
        categories = try container.decodeIfPresent([MottoCategory].self, forKey: .categories) ?? []
        settings = try container.decode(AppSettings.self, forKey: .settings)
    }
}
