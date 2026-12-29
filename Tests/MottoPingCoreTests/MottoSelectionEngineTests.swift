import XCTest
@testable import MottoPingCore

final class MottoSelectionEngineTests: XCTestCase {
    func testRandomCycleDoesNotRepeatUntilCycleCompletes() {
        let mottos = makeMottos(count: 3)
        var state = SelectionState(mode: .randomCycle)

        let picks = (0..<3).compactMap { _ in
            MottoSelectionEngine.next(from: mottos, state: &state, randomIndex: { _ in 0 })
        }

        XCTAssertEqual(Set(picks.map(\.id)).count, 3)
        XCTAssertEqual(state.shownMottoIDs.count, 3)
    }

    func testSequentialCycleUsesCreationOrder() {
        let mottos = makeMottos(count: 3).reversed()
        var state = SelectionState(mode: .sequentialCycle)

        let picks = (0..<3).compactMap { _ in
            MottoSelectionEngine.next(from: Array(mottos), state: &state)
        }

        XCTAssertEqual(picks.map(\.text), ["0", "1", "2"])
    }

    func testPinnedFallsBackWhenMottoIsDisabled() {
        var mottos = makeMottos(count: 2)
        mottos[0].enabled = false
        var state = SelectionState(mode: .pinned, pinnedMottoID: mottos[0].id)

        let picked = MottoSelectionEngine.next(from: mottos, state: &state, randomIndex: { _ in 0 })

        XCTAssertEqual(picked?.id, mottos[1].id)
        XCTAssertEqual(state.mode, .randomCycle)
        XCTAssertNil(state.pinnedMottoID)
    }

    func testCategoryAndSubcategoryFilters() {
        let category = UUID()
        let subcategory = UUID()
        let matching = MottoValue(text: "match", categoryID: category, subcategoryID: subcategory)
        let other = MottoValue(text: "other", categoryID: category)

        let result = MottoSelectionEngine.eligibleMottos(
            from: [matching, other],
            categoryID: category,
            subcategoryID: subcategory
        )

        XCTAssertEqual(result.map(\.id), [matching.id])
    }

    func testFavoritesFilterKeepsOnlyFavoriteMottos() {
        let favorite = MottoValue(text: "favorite", isFavorite: true)
        let regular = MottoValue(text: "regular")

        let result = MottoSelectionEngine.eligibleMottos(
            from: [regular, favorite],
            favoritesOnly: true
        )

        XCTAssertEqual(result.map(\.id), [favorite.id])
    }

    func testLegacyMottoWithoutFavoriteFieldDefaultsToFalse() throws {
        let motto = MottoValue(text: "legacy")
        let encoded = try JSONEncoder().encode(motto)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "isFavorite")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(MottoValue.self, from: legacyData)

        XCTAssertFalse(decoded.isFavorite)
    }

    private func makeMottos(count: Int) -> [MottoValue] {
        (0..<count).map { index in
            MottoValue(
                text: String(index),
                createdAt: Date(timeIntervalSince1970: TimeInterval(index))
            )
        }
    }
}
