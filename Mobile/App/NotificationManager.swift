import Foundation
import MottoPingCore
import UIKit
import UserNotifications

@MainActor
final class NotificationManager: ObservableObject {
    static let categoryID = "MOTTO_REMINDER"
    static let nextActionID = "NEXT_MOTTO"
    static let pauseActionID = "PAUSE_ONE_HOUR"
    static let viewActionID = "VIEW_FULL_MOTTO"

    private let center = UNUserNotificationCenter.current()
    private let deviceStore: LocalDeviceStore
    private var schedulingGeneration = 0
    private var cachedPlans: [ReminderPlanValue] = []
    private var cachedMottos: [MottoValue] = []
    private var cachedState = SelectionState()
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var lockScreenSetting: UNNotificationSetting = .notSupported
    @Published private(set) var notificationCenterSetting: UNNotificationSetting = .notSupported
    @Published private(set) var alertSetting: UNNotificationSetting = .notSupported
    @Published private(set) var alertStyle: UNAlertStyle = .none
    @Published var lastError: String?

    init(deviceStore: LocalDeviceStore) {
        self.deviceStore = deviceStore
        registerActions()
        Task { await refreshSettings() }
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            await refreshSettings()
            return granted
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func refreshSettings() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        lockScreenSetting = settings.lockScreenSetting
        notificationCenterSetting = settings.notificationCenterSetting
        alertSetting = settings.alertSetting
        alertStyle = settings.alertStyle
    }

    func openSystemNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func pauseForOneHour() {
        pause(until: Date().addingTimeInterval(3600))
    }

    func pauseForToday(calendar: Calendar = .current) {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))
        pause(until: tomorrow)
    }

    func resume() {
        deviceStore.pauseUntil = nil
        Task { await rescheduleCachedNotifications() }
    }

    func schedule(plans: [ReminderPlanValue], mottos: [MottoValue], state: SelectionState) async {
        cachedPlans = plans
        cachedMottos = mottos
        cachedState = state
        schedulingGeneration += 1
        let generation = schedulingGeneration

        await removeScheduledReminderRequests()
        guard generation == schedulingGeneration else { return }
        let now = Date()
        let schedulingStart = max(now, deviceStore.pauseUntil ?? now)
        let occurrences = ReminderScheduleCalculator.mergedUpcomingDates(
            for: plans.filter(\.enabled),
            after: schedulingStart,
            limit: 60
        )

        var planStates: [UUID: SelectionState] = [:]
        var scheduledThrough: Date?
        for occurrence in occurrences {
            var planState = planStates[occurrence.plan.id] ?? state
            guard let motto = MottoSelectionEngine.next(
                from: mottos,
                state: &planState,
                categoryID: occurrence.plan.categoryID,
                subcategoryID: occurrence.plan.subcategoryID
            ) else { continue }
            planStates[occurrence.plan.id] = planState

            let content = UNMutableNotificationContent()
            content.title = "MottoPing"
            content.body = motto.text
            content.categoryIdentifier = Self.categoryID
            content.userInfo = ["mottoId": motto.id.uuidString, "planId": occurrence.plan.id.uuidString]
            if occurrence.plan.soundEnabled { content.sound = .default }

            let interval = max(1, occurrence.date.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(
                identifier: "motto.\(occurrence.plan.id.uuidString).\(UUID().uuidString)",
                content: content,
                trigger: trigger
            )
            do {
                try await center.add(request)
                guard generation == schedulingGeneration else {
                    center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                    return
                }
                scheduledThrough = max(scheduledThrough ?? occurrence.date, occurrence.date)
            } catch {
                lastError = error.localizedDescription
            }
        }
        deviceStore.scheduledThrough = scheduledThrough
    }

    func testNotification(with motto: MottoValue?) async {
        guard let motto else { return }
        let content = UNMutableNotificationContent()
        content.title = "MottoPing"
        content.body = motto.text
        content.categoryIdentifier = Self.categoryID
        content.userInfo = ["mottoId": motto.id.uuidString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "motto.test", content: content, trigger: trigger))
    }

    private func registerActions() {
        let next = UNNotificationAction(identifier: Self.nextActionID, title: "下一句")
        let pause = UNNotificationAction(identifier: Self.pauseActionID, title: "暂停 1 小时")
        let view = UNNotificationAction(identifier: Self.viewActionID, title: "查看全文", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.categoryID, actions: [next, pause, view], intentIdentifiers: [])
        ])
    }

    private func pause(until date: Date?) {
        deviceStore.pauseUntil = date
        Task { await rescheduleCachedNotifications() }
    }

    private func rescheduleCachedNotifications() async {
        guard !cachedPlans.isEmpty || !cachedMottos.isEmpty else {
            await removeScheduledReminderRequests(before: deviceStore.pauseUntil)
            return
        }
        await schedule(plans: cachedPlans, mottos: cachedMottos, state: cachedState)
    }

    private func removeScheduledReminderRequests(before cutoff: Date? = nil) async {
        let requests = await center.pendingNotificationRequests()
        let identifiers = requests.compactMap { request -> String? in
            guard request.content.userInfo["planId"] != nil else { return nil }
            guard let cutoff else { return request.identifier }
            guard let triggerDate = Self.nextTriggerDate(for: request.trigger), triggerDate < cutoff else { return nil }
            return request.identifier
        }
        if !identifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
    }

    nonisolated static func nextTriggerDate(for trigger: UNNotificationTrigger?) -> Date? {
        if let trigger = trigger as? UNTimeIntervalNotificationTrigger {
            return trigger.nextTriggerDate()
        }
        if let trigger = trigger as? UNCalendarNotificationTrigger {
            return trigger.nextTriggerDate()
        }
        return nil
    }
}
