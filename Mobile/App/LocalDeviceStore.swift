import Foundation
import MottoPingCore

@MainActor
final class LocalDeviceStore: ObservableObject {
    private enum Keys {
        static let reminderPlans = "reminder.plans.v1"
        static let selectionState = "selection.device.v1"
        static let pauseUntil = "reminder.pauseUntil"
        static let scheduledThrough = "reminder.scheduledThrough"
    }

    private let defaults: UserDefaults
    @Published var reminderPlans: [ReminderPlanValue] { didSet { persistPlans() } }
    @Published var selectionState: SelectionState { didSet { persistSelection() } }
    @Published var pauseUntil: Date? { didSet { defaults.set(pauseUntil, forKey: Keys.pauseUntil) } }
    @Published var scheduledThrough: Date? { didSet { defaults.set(scheduledThrough, forKey: Keys.scheduledThrough) } }

    init() {
        defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard
        reminderPlans = Self.decode([ReminderPlanValue].self, key: Keys.reminderPlans, defaults: defaults) ?? []
        selectionState = Self.decode(SelectionState.self, key: Keys.selectionState, defaults: defaults) ?? SelectionState()
        pauseUntil = defaults.object(forKey: Keys.pauseUntil) as? Date
        scheduledThrough = defaults.object(forKey: Keys.scheduledThrough) as? Date
    }

    func addDefaultPlan() {
        reminderPlans.append(ReminderPlanValue())
    }

    func upsert(_ plan: ReminderPlanValue) {
        if let index = reminderPlans.firstIndex(where: { $0.id == plan.id }) {
            reminderPlans[index] = plan
        } else {
            reminderPlans.append(plan)
        }
    }

    func deletePlan(id: UUID) {
        reminderPlans.removeAll { $0.id == id }
    }

    func reloadVolatileState() {
        pauseUntil = defaults.object(forKey: Keys.pauseUntil) as? Date
        scheduledThrough = defaults.object(forKey: Keys.scheduledThrough) as? Date
    }

    private func persistPlans() { Self.encode(reminderPlans, key: Keys.reminderPlans, defaults: defaults) }
    private func persistSelection() { Self.encode(selectionState, key: Keys.selectionState, defaults: defaults) }

    private static func encode<T: Encodable>(_ value: T, key: String, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
