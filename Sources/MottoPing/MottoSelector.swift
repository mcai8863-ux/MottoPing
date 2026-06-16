import Foundation

final class MottoSelector {
    private let store: DataStore

    init(store: DataStore) {
        self.store = store
    }

    func nextMotto() -> Motto? {
        let enabled = store.enabledMottos(in: store.settings.activeCategoryId)
        guard !enabled.isEmpty else { return nil }

        if store.settings.selectionMode == .pinned,
           let pinnedID = store.settings.pinnedMottoId,
           let pinned = enabled.first(where: { $0.id == pinnedID }) {
            return pinned
        }

        let enabledIDs = Set(enabled.map(\.id))
        let shown = store.settings.shownMottoIdsInCurrentCycle.filter { enabledIDs.contains($0) }
        var remaining = enabled.filter { !shown.contains($0.id) }

        if remaining.isEmpty {
            store.resetCycle()
            remaining = enabled
        } else if shown.count != store.settings.shownMottoIdsInCurrentCycle.count {
            store.resetCycle(keepingShown: shown)
        }

        guard let picked = remaining.randomElement() else { return nil }
        store.markShown(picked.id)
        return picked
    }
}
