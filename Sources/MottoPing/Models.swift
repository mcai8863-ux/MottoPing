import Foundation

struct Motto: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var createdAt: Date
    var updatedAt: Date
    var enabled: Bool

    init(id: UUID = UUID(), text: String, createdAt: Date = Date(), updatedAt: Date = Date(), enabled: Bool = true) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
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

    static let `default` = AppSettings(
        reminderEnabled: true,
        intervalSeconds: 300,
        displayDurationSeconds: 60,
        launchAtLogin: false,
        selectionMode: .randomCycle,
        shownMottoIdsInCurrentCycle: [],
        pinnedMottoId: nil
    )
}

struct AppData: Codable {
    var mottos: [Motto]
    var settings: AppSettings

    static let empty = AppData(mottos: [], settings: .default)
}
