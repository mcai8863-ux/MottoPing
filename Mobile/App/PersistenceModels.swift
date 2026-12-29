import Foundation
import SwiftData

@Model
final class StoredMotto {
    var id: UUID = UUID()
    var text: String = ""
    var categoryID: UUID?
    var subcategoryID: UUID?
    var isFavorite: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var enabled: Bool = true
    var deletedAt: Date?

    init(
        id: UUID = UUID(),
        text: String,
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        enabled: Bool = true,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.categoryID = categoryID
        self.subcategoryID = subcategoryID
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
        self.deletedAt = deletedAt
    }
}

@Model
final class StoredCategory {
    var id: UUID = UUID()
    var name: String = ""
    var parentID: UUID?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    init(id: UUID = UUID(), name: String, parentID: UUID? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.deletedAt = nil
    }
}

@Model
final class StoredPreferences {
    var id: UUID = UUID()
    var selectionModeRaw: String = "randomCycle"
    var pinnedMottoID: UUID?
    var previousRotatingModeRaw: String = "randomCycle"
    var activeCategoryID: UUID?
    var activeSubcategoryID: UUID?
    var favoritesOnly: Bool = false
    var updatedAt: Date = Date()

    init() {}
}

enum PersistenceFactory {
    static func makeContainer() -> (container: ModelContainer, cloudEnabled: Bool) {
        let schema = Schema([StoredMotto.self, StoredCategory.self, StoredPreferences.self])
        let local = ModelConfiguration("MottoPingLocal", schema: schema, cloudKitDatabase: .none)
        do {
            return (try ModelContainer(for: schema, configurations: [local]), false)
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
    }

}
