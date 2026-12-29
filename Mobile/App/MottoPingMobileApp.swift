import SwiftUI
import SwiftData
import MottoPingCore
import UIKit
import UserNotifications
import WidgetKit

extension Notification.Name {
    static let openMottoFromNotification = Notification.Name("openMottoFromNotification")
    static let openMottoLibrary = Notification.Name("openMottoLibrary")
}

final class MobileAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        switch response.actionIdentifier {
        case NotificationManager.pauseActionID:
            let pauseUntil = Date().addingTimeInterval(3600)
            let defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)
            defaults?.set(pauseUntil, forKey: "reminder.pauseUntil")
            let pending = await center.pendingNotificationRequests()
            let identifiers = pending.compactMap { request -> String? in
                guard request.content.userInfo["planId"] != nil,
                      let triggerDate = NotificationManager.nextTriggerDate(for: request.trigger),
                      triggerDate < pauseUntil else { return nil }
                return request.identifier
            }
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        case NotificationManager.nextActionID:
            let snapshot = WidgetSnapshotStore.advance()
            WidgetCenter.shared.reloadAllTimelines()
            if let motto = snapshot.currentMotto {
                let content = UNMutableNotificationContent()
                content.title = "MottoPing"
                content.body = motto.text
                content.categoryIdentifier = NotificationManager.categoryID
                content.userInfo = ["mottoId": motto.id.uuidString]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "motto.next", content: content, trigger: trigger))
            }
        default:
            if let rawID = response.notification.request.content.userInfo["mottoId"] as? String,
               let id = UUID(uuidString: rawID) {
                await MainActor.run {
                    NotificationCenter.default.post(name: .openMottoFromNotification, object: id)
                }
            }
        }
    }
}

@main
@MainActor
struct MottoPingMobileApp: App {
    @UIApplicationDelegateAdaptor(MobileAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var deviceStore: LocalDeviceStore
    @StateObject private var store: MottoStore
    @StateObject private var notificationManager: NotificationManager
    @StateObject private var lanSyncController: MobileLANSyncController
    private let modelContainer: ModelContainer

    init() {
        let deviceStore = LocalDeviceStore()
        let persistence = PersistenceFactory.makeContainer()
        modelContainer = persistence.container
        _deviceStore = StateObject(wrappedValue: deviceStore)
        let store = MottoStore(
            container: persistence.container,
            cloudEnabled: persistence.cloudEnabled,
            deviceStore: deviceStore
        )
        _store = StateObject(wrappedValue: store)
        _notificationManager = StateObject(wrappedValue: NotificationManager(deviceStore: deviceStore))
        _lanSyncController = StateObject(wrappedValue: MobileLANSyncController(store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(deviceStore)
                .environmentObject(notificationManager)
                .environmentObject(lanSyncController)
                .onOpenURL(perform: openDeepLink)
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    deviceStore.reloadVolatileState()
                    store.reload()
                    Task {
                        await notificationManager.refreshSettings()
                        await rescheduleNotifications()
                    }
                }
                .onChange(of: store.mottoValues) { _, _ in
                    Task { await rescheduleNotifications() }
                }
                .onChange(of: deviceStore.reminderPlans) { _, _ in
                    Task { await rescheduleNotifications() }
                }
                .onChange(of: store.preferences.updatedAt) { _, _ in
                    Task { await rescheduleNotifications() }
                }
        }
        .modelContainer(modelContainer)
    }

    private func openDeepLink(_ url: URL) {
        switch MottoDeepLinkDestination(url: url) {
        case .motto(let id):
            NotificationCenter.default.post(name: .openMottoFromNotification, object: id)
        case .library:
            NotificationCenter.default.post(name: .openMottoLibrary, object: nil)
        case nil:
            break
        }
    }

    private func rescheduleNotifications() async {
        await notificationManager.schedule(
            plans: deviceStore.reminderPlans,
            mottos: store.mottoValues,
            state: deviceStore.selectionState
        )
    }
}
