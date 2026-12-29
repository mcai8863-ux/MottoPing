import Foundation

public enum MottoSelectionMode: String, Codable, CaseIterable, Sendable {
    case randomCycle
    case sequentialCycle
    case pinned
}

public struct MottoValue: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var categoryID: UUID?
    public var subcategoryID: UUID?
    public var isFavorite: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        enabled: Bool = true
    ) {
        self.id = id
        self.text = text
        self.categoryID = categoryID
        self.subcategoryID = subcategoryID
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, categoryID, subcategoryID, isFavorite, createdAt, updatedAt, enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        categoryID = try container.decodeIfPresent(UUID.self, forKey: .categoryID)
        subcategoryID = try container.decodeIfPresent(UUID.self, forKey: .subcategoryID)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        enabled = try container.decode(Bool.self, forKey: .enabled)
    }
}

public struct SelectionState: Codable, Equatable, Sendable {
    public var mode: MottoSelectionMode
    public var pinnedMottoID: UUID?
    public var shownMottoIDs: [UUID]

    public init(
        mode: MottoSelectionMode = .randomCycle,
        pinnedMottoID: UUID? = nil,
        shownMottoIDs: [UUID] = []
    ) {
        self.mode = mode
        self.pinnedMottoID = pinnedMottoID
        self.shownMottoIDs = shownMottoIDs
    }
}

public struct ReminderPlanValue: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var intervalMinutes: Int
    public var startMinuteOfDay: Int
    public var endMinuteOfDay: Int
    public var repeatWeekdays: Set<Int>
    public var categoryID: UUID?
    public var subcategoryID: UUID?
    public var soundEnabled: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String = "日常提醒",
        enabled: Bool = true,
        intervalMinutes: Int = 60,
        startMinuteOfDay: Int = 9 * 60,
        endMinuteOfDay: Int = 22 * 60,
        repeatWeekdays: Set<Int> = Set(1...7),
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        soundEnabled: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.intervalMinutes = min(max(intervalMinutes, 5), 24 * 60)
        self.startMinuteOfDay = min(max(startMinuteOfDay, 0), 24 * 60 - 1)
        self.endMinuteOfDay = min(max(endMinuteOfDay, 0), 24 * 60 - 1)
        self.repeatWeekdays = repeatWeekdays.filter { (1...7).contains($0) }
        self.categoryID = categoryID
        self.subcategoryID = subcategoryID
        self.soundEnabled = soundEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
