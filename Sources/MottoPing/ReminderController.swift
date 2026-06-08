import Foundation

final class ReminderController: DataStoreObserver {
    private let store: DataStore
    private let selector: MottoSelector
    private var timer: Timer?
    private var popup: PopupWindowController?

    init(store: DataStore) {
        self.store = store
        selector = MottoSelector(store: store)
        store.addObserver(self)
        reschedule()
    }

    func dataStoreDidChange(_ store: DataStore) {
        reschedule()
        if !store.settings.reminderEnabled {
            popup?.close()
            popup = nil
        }
    }

    func showNow(ignoreReminderEnabled: Bool = false) {
        guard ignoreReminderEnabled || store.settings.reminderEnabled else { return }
        guard let motto = selector.nextMotto() else { return }
        popup?.close()
        let controller = PopupWindowController(
            motto: motto,
            duration: TimeInterval(store.settings.displayDurationSeconds)
        )
        popup = controller
        controller.showInPrimaryScreen()
    }

    private func reschedule() {
        timer?.invalidate()
        timer = nil
        guard store.settings.reminderEnabled else { return }

        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(store.settings.intervalSeconds), repeats: true) { [weak self] _ in
            self?.showNow()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }
}
