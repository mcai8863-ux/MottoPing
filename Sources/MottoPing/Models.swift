import Foundation

struct Motto: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var categoryId: UUID?
    var createdAt: Date
    var updatedAt: Date
    var enabled: Bool

    init(id: UUID = UUID(), text: String, categoryId: UUID? = nil, createdAt: Date = Date(), updatedAt: Date = Date(), enabled: Bool = true) {
        self.id = id
        self.text = text
        self.categoryId = categoryId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case categoryId
        case createdAt
        case updatedAt
        case enabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        categoryId = try container.decodeIfPresent(UUID.self, forKey: .categoryId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        enabled = try container.decode(Bool.self, forKey: .enabled)
    }
}

struct MottoCategory: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

enum SelectionMode: String, Codable {
    case randomCycle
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

    static let `default` = AppSettings(
        reminderEnabled: true,
        intervalSeconds: 300,
        displayDurationSeconds: 60,
        launchAtLogin: false,
        selectionMode: .randomCycle,
        shownMottoIdsInCurrentCycle: [],
        pinnedMottoId: nil,
        activeCategoryId: nil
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
    }

    init(
        reminderEnabled: Bool,
        intervalSeconds: Int,
        displayDurationSeconds: Int,
        launchAtLogin: Bool,
        selectionMode: SelectionMode,
        shownMottoIdsInCurrentCycle: [UUID],
        pinnedMottoId: UUID?,
        activeCategoryId: UUID?
    ) {
        self.reminderEnabled = reminderEnabled
        self.intervalSeconds = intervalSeconds
        self.displayDurationSeconds = displayDurationSeconds
        self.launchAtLogin = launchAtLogin
        self.selectionMode = selectionMode
        self.shownMottoIdsInCurrentCycle = shownMottoIdsInCurrentCycle
        self.pinnedMottoId = pinnedMottoId
        self.activeCategoryId = activeCategoryId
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
    }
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
