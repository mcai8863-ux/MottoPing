import Foundation

final class ReminderController: DataStoreObserver {
    private let store: DataStore
    private let selector: MottoSelector
    private var timer: Timer?
    private var popup: PopupWindowController?
    private var wasReminderEnabled: Bool
    private var scheduledIntervalSeconds: Int
    private var currentMottoID: UUID?
    private var navigationHistory: [UUID] = []
    private var navigationIndex: Int?

    init(store: DataStore) {
        self.store = store
        selector = MottoSelector(store: store)
        wasReminderEnabled = store.settings.reminderEnabled
        scheduledIntervalSeconds = store.settings.intervalSeconds
        store.addObserver(self)
        reschedule()
    }

    func dataStoreDidChange(_ store: DataStore) {
        let reminderWasDisabled = wasReminderEnabled && !store.settings.reminderEnabled
        let timingChanged = wasReminderEnabled != store.settings.reminderEnabled ||
            scheduledIntervalSeconds != store.settings.intervalSeconds
        wasReminderEnabled = store.settings.reminderEnabled
        scheduledIntervalSeconds = store.settings.intervalSeconds
        if timingChanged {
            reschedule()
        }
        if reminderWasDisabled {
            popup?.close()
            popup = nil
        }
    }

    func handleSystemWake() {
        guard store.settings.reminderEnabled else { return }
        reschedule()
        showNow(replacePinned: true)
    }

    @discardableResult
    func showNow(ignoreReminderEnabled: Bool = false, replacePinned: Bool = false) -> Bool {
        guard ignoreReminderEnabled || store.settings.reminderEnabled else { return false }
        if popup?.isPinned == true, !replacePinned {
            return false
        }
        guard let motto = selector.nextMotto() else { return false }
        recordNewHistoryEntry(motto.id)
        display(motto)
        return true
    }

    @discardableResult
    func showPreviousFromShortcut() -> Bool {
        if let navigationIndex, navigationIndex > 0 {
            let previousIndex = navigationIndex - 1
            if let motto = enabledMotto(withID: navigationHistory[previousIndex]) {
                self.navigationIndex = previousIndex
                display(motto)
                return true
            }
            navigationHistory.remove(at: previousIndex)
            self.navigationIndex = max(previousIndex - 1, 0)
            return showPreviousFromShortcut()
        }

        guard let motto = selector.previousMottoInOrder(relativeTo: currentMottoID) else {
            return false
        }
        navigationHistory.insert(motto.id, at: 0)
        navigationIndex = 0
        display(motto)
        return true
    }

    @discardableResult
    func showNextFromShortcut() -> Bool {
        showNext(replacing: popup)
    }

    @discardableResult
    private func showNext(replacing currentPopup: PopupWindowController?) -> Bool {
        if let currentPopup, popup !== currentPopup {
            return false
        }

        if let navigationIndex, navigationIndex + 1 < navigationHistory.count {
            let nextIndex = navigationIndex + 1
            if let motto = enabledMotto(withID: navigationHistory[nextIndex]) {
                self.navigationIndex = nextIndex
                display(motto)
                return true
            }
            navigationHistory.remove(at: nextIndex)
            return showNext(replacing: currentPopup)
        }

        guard let motto = selector.nextMottoInOrder(relativeTo: currentMottoID) else {
            return false
        }
        recordNewHistoryEntry(motto.id)
        display(motto)
        return true
    }

    private func display(_ motto: Motto) {
        popup?.close()
        let controller = PopupWindowController(
            motto: motto,
            duration: TimeInterval(store.settings.displayDurationSeconds)
        )
        controller.onPrevious = { [weak self] in
            self?.showPreviousFromShortcut()
        }
        controller.onNext = { [weak self, weak controller] in
            self?.showNext(replacing: controller)
        }
        controller.onFavoriteChanged = { [weak self] isFavorite in
            self?.store.setMottoFavorite(id: motto.id, isFavorite: isFavorite)
        }
        controller.onDelete = { [weak self, weak controller] in
            guard let self, self.popup === controller else { return }
            self.store.deleteMotto(id: motto.id)
            self.navigationHistory.removeAll { $0 == motto.id }
            if self.navigationHistory.isEmpty {
                self.navigationIndex = nil
            } else if let navigationIndex = self.navigationIndex {
                self.navigationIndex = min(navigationIndex, self.navigationHistory.count - 1)
            }
            self.currentMottoID = nil
            self.popup = nil
        }
        controller.onClosed = { [weak self, weak controller] in
            guard let self, self.popup === controller else { return }
            self.popup = nil
        }
        popup = controller
        currentMottoID = motto.id
        controller.showInPrimaryScreen()
    }

    private func enabledMotto(withID id: UUID) -> Motto? {
        store.enabledMottos(
            in: store.settings.activeCategoryId,
            subcategoryId: store.settings.activeSubcategoryId,
            favoritesOnly: store.settings.favoritesOnly
        ).first { $0.id == id }
    }

    private func recordNewHistoryEntry(_ id: UUID) {
        if let navigationIndex, navigationIndex + 1 < navigationHistory.count {
            navigationHistory.removeSubrange((navigationIndex + 1)..<navigationHistory.count)
        }
        if navigationHistory.last != id {
            navigationHistory.append(id)
        }
        navigationIndex = navigationHistory.indices.last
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
