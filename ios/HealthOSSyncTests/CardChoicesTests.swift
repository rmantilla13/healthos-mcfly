import XCTest
@testable import HealthOSSync

/// A page's switches (src/components/CardChoices.tsx), in Profile and in Home's "Choose what Home shows".
final class CardChoicesTests: XCTestCase {
    func testHomesSheetSaysWhatTheWebs() throws {
        let sheet = try webFile("src/components/shell/EditWidgets.tsx")
        for words in [EditWidgetsSheet.intro, "title=\"Choose what Home shows\"", "Every page's choices", "Done"] { XCTAssertTrue(sheet.contains(words), words) }
        XCTAssertTrue(try webFile("src/components/CardChoices.tsx").contains("More you can add"))
    }

    func testAPagesPartsThenItsExtras() {
        let home = CardChoices.groups(.home, nutrition: true, optionalCards: true)
        XCTAssertEqual(home.onPage.map(\.id), ["home.rhr", "home.spo2", "home.hrv", "home.sleep", "home.readiness", "home.resp", "home.nutrition", "home.journal"])
        XCTAssertEqual(home.more.map(\.id), ["home.week", "home.timeline", "home.insights", "home.load", "home.activity"])
        // A server older than optional cards: only the cards it knows, and none of them optional.
        let older = CardChoices.groups(.home, nutrition: false, optionalCards: false)
        XCTAssertTrue(older.more.isEmpty)
        XCTAssertEqual(older.onPage.map(\.id), ["home.spo2", "home.hrv", "home.sleep", "home.readiness", "home.timeline", "home.insights", "home.load", "home.activity"])
        XCTAssertTrue(CardChoices.groups(.nutrition, nutrition: false, optionalCards: true).onPage.isEmpty)
        XCTAssertFalse(CardChoices.groups(.body, nutrition: true, optionalCards: true).onPage.contains { $0.id == "body.story" })
    }
}
