import Foundation

public enum MottoSelectionEngine {
    public static func eligibleMottos(
        from mottos: [MottoValue],
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        favoritesOnly: Bool = false
    ) -> [MottoValue] {
        mottos
            .filter { motto in
                guard motto.enabled else { return false }
                if let categoryID, motto.categoryID != categoryID { return false }
                if let subcategoryID, motto.subcategoryID != subcategoryID { return false }
                if favoritesOnly, !motto.isFavorite { return false }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.createdAt == rhs.createdAt { return lhs.id.uuidString < rhs.id.uuidString }
                return lhs.createdAt < rhs.createdAt
            }
    }

    public static func next(
        from mottos: [MottoValue],
        state: inout SelectionState,
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        favoritesOnly: Bool = false,
        randomIndex: (Int) -> Int = { Int.random(in: 0..<$0) }
    ) -> MottoValue? {
        let eligible = eligibleMottos(
            from: mottos,
            categoryID: categoryID,
            subcategoryID: subcategoryID,
            favoritesOnly: favoritesOnly
        )
        guard !eligible.isEmpty else {
            state.shownMottoIDs.removeAll()
            return nil
        }

        if state.mode == .pinned,
           let pinnedID = state.pinnedMottoID,
           let pinned = eligible.first(where: { $0.id == pinnedID }) {
            return pinned
        }

        if state.mode == .pinned {
            state.mode = .randomCycle
            state.pinnedMottoID = nil
        }

        let eligibleIDs = Set(eligible.map(\.id))
        state.shownMottoIDs = state.shownMottoIDs.filter { eligibleIDs.contains($0) }
        var remaining = eligible.filter { !state.shownMottoIDs.contains($0.id) }

        if remaining.isEmpty {
            state.shownMottoIDs.removeAll()
            remaining = eligible
        }

        let picked: MottoValue
        switch state.mode {
        case .sequentialCycle:
            picked = remaining[0]
        case .randomCycle, .pinned:
            let rawIndex = randomIndex(remaining.count)
            let index = min(max(rawIndex, 0), remaining.count - 1)
            picked = remaining[index]
        }

        state.shownMottoIDs.append(picked.id)
        return picked
    }

    public static func previewSequence(
        from mottos: [MottoValue],
        state: SelectionState,
        count: Int,
        categoryID: UUID? = nil,
        subcategoryID: UUID? = nil,
        favoritesOnly: Bool = false,
        randomIndex: (Int) -> Int = { Int.random(in: 0..<$0) }
    ) -> [MottoValue] {
        guard count > 0 else { return [] }
        var mutableState = state
        return (0..<count).compactMap { _ in
            next(
                from: mottos,
                state: &mutableState,
                categoryID: categoryID,
                subcategoryID: subcategoryID,
                favoritesOnly: favoritesOnly,
                randomIndex: randomIndex
            )
        }
    }
}
