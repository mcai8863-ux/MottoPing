import Foundation

final class MottoSelector {
    private let store: DataStore

    init(store: DataStore) {
        self.store = store
    }

    func nextMotto(
        ignoringPinnedSelection: Bool = false,
        excludingMottoID: UUID? = nil
    ) -> Motto? {
        let enabled = store.enabledMottos(
            in: store.settings.activeCategoryId,
            subcategoryId: store.settings.activeSubcategoryId,
            favoritesOnly: store.settings.favoritesOnly
        )
        guard !enabled.isEmpty else { return nil }

        if !ignoringPinnedSelection,
           store.settings.selectionMode == .pinned,
           let pinnedID = store.settings.pinnedMottoId,
           let pinned = enabled.first(where: { $0.id == pinnedID }) {
            return pinned
        }

        let enabledIDs = Set(enabled.map(\.id))
        let shown = store.settings.shownMottoIdsInCurrentCycle.filter { enabledIDs.contains($0) }
        var remaining = enabled.filter { !shown.contains($0.id) }
        if let excludingMottoID {
            remaining.removeAll { $0.id == excludingMottoID }
        }

        if remaining.isEmpty {
            store.resetCycle()
            remaining = enabled.filter { $0.id != excludingMottoID }
            if remaining.isEmpty {
                remaining = enabled
            }
        } else if shown.count != store.settings.shownMottoIdsInCurrentCycle.count {
            store.resetCycle(keepingShown: shown)
        }

        let picked: Motto?
        if store.settings.selectionMode == .sequentialCycle {
            picked = remaining.first
        } else {
            picked = remaining.randomElement()
        }

        guard let picked else { return nil }
        store.markShown(picked.id)
        return picked
    }

    func previousMottoInOrder(relativeTo currentMottoID: UUID?) -> Motto? {
        let enabled = store.enabledMottos(
            in: store.settings.activeCategoryId,
            subcategoryId: store.settings.activeSubcategoryId,
            favoritesOnly: store.settings.favoritesOnly
        )
        guard !enabled.isEmpty else { return nil }

        let previous: Motto
        if let currentMottoID,
           let currentIndex = enabled.firstIndex(where: { $0.id == currentMottoID }) {
            let previousIndex = currentIndex == enabled.startIndex
                ? enabled.index(before: enabled.endIndex)
                : enabled.index(before: currentIndex)
            previous = enabled[previousIndex]
        } else {
            previous = enabled[enabled.index(before: enabled.endIndex)]
        }

        store.markShown(previous.id)
        return previous
    }

    func nextMottoInOrder(relativeTo currentMottoID: UUID?) -> Motto? {
        let enabled = store.enabledMottos(
            in: store.settings.activeCategoryId,
            subcategoryId: store.settings.activeSubcategoryId,
            favoritesOnly: store.settings.favoritesOnly
        )
        guard !enabled.isEmpty else { return nil }

        let next: Motto
        if let currentMottoID,
           let currentIndex = enabled.firstIndex(where: { $0.id == currentMottoID }) {
            let nextIndex = enabled.index(after: currentIndex)
            next = nextIndex == enabled.endIndex ? enabled[enabled.startIndex] : enabled[nextIndex]
        } else {
            next = enabled[enabled.startIndex]
        }

        store.markShown(next.id)
        return next
    }
}
