import XCTest
@testable import HealthOSSync

/// Where the app shows each card: each page's own table (Home/HomeCards.swift, Sleep/SleepCards.swift,
/// Body/BodyCards.swift, Nutrition/NutritionCards.swift). The first test holds for every table; each page's own test
/// says what it shows now, and changes with that page.
final class CardPlacesTests: XCTestCase {
    private let tables: [(CardPage, [String: CardPlace])] = [
        (.home, HomeCards.places), (.sleep, SleepCards.places), (.body, BodyCards.places), (.nutrition, NutritionCards.places),
    ]

    func testEveryPlacedCardIsTheRegistrysOnItsOwnPage() {
        var seen: Set<String> = []
        for (page, table) in tables {
            for (id, place) in table {
                let card = Cards.card(id)
                XCTAssertNotNil(card, "\(id) is in shared/cards.ts")
                XCTAssertEqual(card?.page, page, "\(id) is in its own page's table")
                XCTAssertEqual(place.page, id == "body.heart" ? .vitals : page.appPage, "\(id) shows on its own page, or on Vitals, which shares Body's choices")
                XCTAssertTrue(seen.insert(id).inserted, "\(id) is placed once")
                XCTAssertEqual(card?.place, place)
            }
        }
        // A card in no table shows on the web dashboard only, and Profile → Cards says so.
        XCTAssertEqual(Set(Cards.all.filter { $0.place != nil }.map(\.id)), seen)
        XCTAssertNil(Cards.place(of: "future.card"))
    }

    /// The parts only an older iPhone app had are placed nowhere, so Profile doesn't offer them, as on the web.
    func testWhatThisAppNoLongerShowsIsWhatTheWebLeavesOut() throws {
        let choices = try webFile("src/components/CardChoices.tsx")
        let list = try XCTUnwrap(choices.range(of: "const ON_THE_IPHONE = new Set([").map { choices[$0.upperBound...].prefix { $0 != "]" } })
        let gone = Set(list.components(separatedBy: "'").enumerated().filter { $0.offset % 2 == 1 }.map(\.element))
        XCTAssertEqual(Set(Cards.all.filter { $0.place == nil }.map(\.id)), gone)
        XCTAssertTrue(Set(Cards.pages(nutrition: true).flatMap(\.cards).map(\.id)).isDisjoint(with: gone))
    }

    func testSleepPlaces() {
        XCTAssertEqual(Cards.ids(in: .sleep), ["sleep.total", "sleep.score", "sleep.efficiency", "sleep.rhr", "sleep.stages", "sleep.insights", "sleep.timeline"])
    }

    func testNutritionPlaces() {
        XCTAssertEqual(Cards.ids(in: .nutritionOverview),
                       ["nutrition.energy", "nutrition.protein", "nutrition.water", "nutrition.logged", "nutrition.macros", "nutrition.insights"])
    }
}
