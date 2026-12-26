import SwiftUI
import XCTest
@testable import HealthOSSync

/// The Nutrition section (src/pages/Nutrition.tsx). Fixtures come from a scratch server on the Neka layout, filled with
/// made-up food, in each of the three modes; the committed server shape (no targets, hydration or insights) must read too.
@MainActor
final class NutritionScreenTests: XCTestCase {
    private func fixture(_ name: String) throws -> NutritionData {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try JSONDecoder().decode(NutritionData.self, from: Data(contentsOf: url))
    }

    /// The composer's example takes two lines at large text: its box grows, however little room the page offers.
    func testABoxNeverPressesItsWords() {
        let box = UIHostingController(rootView: Text("Two eggs on toast\nand a coffee").inputBox())
        XCTAssertEqual(box.sizeThatFits(in: CGSize(width: 300, height: 20)).height, box.sizeThatFits(in: CGSize(width: 300, height: 900)).height)
        XCTAssertGreaterThan(box.sizeThatFits(in: CGSize(width: 300, height: 20)).height, 50)
    }

    func testDecodesTheReplyInEachMode() throws {
        let all = try fixture("nutrition-all")
        XCTAssertTrue(all.enabled)
        XCTAssertEqual(all.mode, .all)
        XCTAssertEqual([all.start, all.end, all.today], ["2026-10-06", "2026-10-19", "2026-10-19"])
        XCTAssertEqual(all.days.count, 12)
        XCTAssertEqual(all.days.last?.app, "MyFitnessPal")
        XCTAssertEqual(all.days.last?.otherApps, ["Lose It!"])
        XCTAssertEqual(all.days.last?.values["energy_kcal"], 2150)
        XCTAssertEqual(all.targets, ["energy_kcal": 2200, "protein_g": 120, "water_ml": 2000])
        XCTAssertEqual(all.water.count, 12)
        XCTAssertEqual(all.caffeine.count, 14)
        XCTAssertEqual(all.insights.count, 1)

        let noEnergy = try fixture("nutrition-no-energy")
        XCTAssertEqual(noEnergy.mode, .noEnergy)
        XCTAssertTrue(noEnergy.days.allSatisfy { $0.values["energy_kcal"] == nil })
        XCTAssertNil(noEnergy.targets?["energy_kcal"])
        XCTAssertEqual(noEnergy.targets?["protein_g"], 120)

        let none = try fixture("nutrition-none")
        XCTAssertEqual(none.mode, .none)
        XCTAssertEqual(none.days.count, 12, "the logged days still show")
        XCTAssertTrue(none.days.allSatisfy(\.values.isEmpty))
        XCTAssertEqual(none.targets ?? [:], [:])
        XCTAssertTrue(none.water.isEmpty && none.caffeine.isEmpty && none.insights.isEmpty)
    }

    func testTheCommittedShapeAndAnOddDayStillRead() throws {
        // nutrition-phase1 f48d113: no targets, hydration or insights. One day here has a value the app can't read.
        let json = #"""
        {"enabled":true,"numbers":"all","today":"2026-10-18","start":"2026-09-19","end":"2026-10-18","apps":["MyFitnessPal"],"app":null,
         "days":[{"date":"2026-10-17","app":"MyFitnessPal","values":{"energy_kcal":2100},"otherApps":[]},
                 {"date":"2026-10-18","app":"MyFitnessPal","values":{"energy_kcal":"lots"},"otherApps":[]}]}
        """#
        let d = try JSONDecoder().decode(NutritionData.self, from: Data(json.utf8))
        XCTAssertEqual(d.days.map(\.date), ["2026-10-17"])
        XCTAssertNil(d.targets)
        XCTAssertTrue(d.water.isEmpty && d.caffeine.isEmpty && d.insights.isEmpty)
        // Off: nothing to show, and no mode.
        let off = try JSONDecoder().decode(NutritionData.self, from: Data(#"{"enabled":false,"numbers":null,"today":"2026-10-18","start":"2026-10-18","end":"2026-10-18","apps":[],"app":null,"days":[]}"#.utf8))
        XCTAssertFalse(off.enabled)
    }

    private func status(_ settings: String) throws -> ServerStatus {
        try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"hosted":false,"settings":\#(settings)}"#.utf8))
    }

    func testTheScreenShowsOnlyWhileNutritionIsOnWithAChoice() throws {
        let d = Dashboard()
        d.apply(status: try status(#"{"units":"metric","nutrition":true,"nutritionNumbers":"no_energy","nutritionTargets":{"energy_kcal":null,"protein_g":120,"water_ml":null}}"#))
        XCTAssertEqual(d.nutritionMode, .noEnergy)
        XCTAssertTrue(d.nutritionAvailable)
        XCTAssertEqual(d.status?.settings?.nutritionTargets, NutritionTargets(energy_kcal: nil, protein_g: 120, water_ml: nil))
        // Its own tab: a link to the "nutrition" page opens it.
        XCTAssertEqual(AppRoute(page: "nutrition")?.page.tab, .nutrition)

        // Turned off on the web: the tab offers to turn it on again.
        d.apply(status: try status(#"{"units":"metric","nutrition":false,"nutritionNumbers":"all"}"#))
        XCTAssertNil(d.nutritionMode)
        XCTAssertTrue(d.nutritionAvailable)

        // On without a choice yet, or a mode this build doesn't know: the screen stays off. An older server without
        // Nutrition can't turn it on at all.
        d.apply(status: try status(#"{"nutrition":true,"nutritionNumbers":null}"#))
        XCTAssertNil(d.nutritionMode)
        d.apply(status: try status(#"{"nutrition":true,"nutritionNumbers":"grams_only"}"#))
        XCTAssertNil(d.nutritionMode)
        d.apply(status: try status(#"{"units":"metric"}"#))
        XCTAssertNil(d.nutritionMode)
        XCTAssertFalse(d.nutritionAvailable)
    }

    func testTheChoicesAreTheWebsInItsOrder() {
        // CHOICES in src/pages/Nutrition.tsx: none is chosen in advance, and the server refuses "on" without one.
        XCTAssertEqual(NutritionChoice.all.map(\.mode), [.all, .noEnergy, .none])
        XCTAssertEqual(NutritionChoice.all.map(\.title), ["Everything", "Everything except calories", "No amounts"])
        XCTAssertEqual(NutritionChoice.all.map(\.text), [
            "Calories, protein, carbs, fat, fiber, sugar, sodium and drinks.",
            "The same, with no calories anywhere, Ask McFly included.",
            "Only what you logged, and when.",
        ])
    }

    func testAnOddTargetsObjectDoesNotBlankTheSettings() throws {
        let s = try status(#"{"units":"imperial","nutrition":true,"nutritionNumbers":"all","nutritionTargets":"soon"}"#)
        XCTAssertEqual(s.settings?.units, "imperial")
        XCTAssertEqual(s.settings?.nutrition, true)
        XCTAssertNil(s.settings?.nutritionTargets)
    }

    // MARK: What each choice shows

    /// Calories and amounts only where the person's choice says so: what can be typed, a day's totals, its shares, the
    /// lanes over time and the words of an estimate. Checked against a reply with everything in it, as if the server had
    /// let it through.
    func testEachChoiceShowsOnlyItsAmounts() throws {
        let data = try fixture("nutrition-all"), date = data.today
        let rows: [(mode: NutritionMode, typed: Int, main: [String], alsoAny: Bool, lanes: [String], share: String, rough: String?)] = [
            (.all, 5, ["energy_kcal", "protein_g", "carbs_g", "fat_g"], true, FoodSeries.lanes, "Where the calories come from",
             "These are rough, often a third off on calories. You can change them here, or any time after."),
            (.noEnergy, 4, ["protein_g", "carbs_g", "fat_g"], true, FoodSeries.lanes.filter { $0 != "energy_kcal" }, "Protein, carbs and fat by weight",
             "These are rough. You can change them here, or any time after."),
            (.none, 0, [], false, [], "", nil),
        ]
        for row in rows {
            XCTAssertEqual(FoodField.typed(row.mode).count, row.typed, "\(row.mode)")
            let t = FoodTotals(data, date: date, mode: row.mode)
            XCTAssertEqual(t.main, row.main, "\(row.mode)")
            XCTAssertEqual(t.alsoWords(.metric) != nil, row.alsoAny, "\(row.mode)")
            XCTAssertTrue(Set(t.amounts.keys).isSubset(of: Set(FoodText.amounts.map(\.key).filter(row.mode.shows))), "\(row.mode)")
            XCTAssertEqual(t.parts.isEmpty, row.mode == .none, "\(row.mode)")
            if row.mode != .none { XCTAssertEqual(FoodTotals.shareTitle(row.mode), row.share) }
            let lanes = FoodSeries.lanes.filter { !FoodSeries($0, data, mode: row.mode, units: .metric).points.isEmpty }
            XCTAssertTrue(Set(lanes).isSubset(of: Set(row.lanes)), "\(row.mode): \(lanes)")
            XCTAssertEqual(lanes.isEmpty, row.mode == .none, "\(row.mode)")
            XCTAssertEqual(EstimateReview.rough(row.mode), row.rough)
        }
        let page = try web("src/pages/Nutrition.tsx")
        XCTAssertTrue(page.contains("Where the calories come from") && page.contains("Protein, carbs and fat by weight"))
    }

    // MARK: A day

    func testSharesAreOfTheCaloriesOrOfTheWeight() throws {
        let data = try fixture("nutrition-all")
        // 125 g protein, 210 g carbs, 90 g fat: at 4, 4 and 9 kcal a gram, then by weight.
        func percents(_ mode: NutritionMode) -> [Int] { FoodTotals(data, date: data.today, mode: mode).parts.map { Int(($0.share * 100).rounded()) } }
        XCTAssertEqual(percents(.all), [23, 39, 38])
        XCTAssertEqual(percents(.noEnergy), [29, 49, 21])
        let empty = FoodTotals(data, date: "2026-10-15", mode: .all)
        XCTAssertNil(empty.day)
        XCTAssertTrue(empty.main.isEmpty && empty.parts.isEmpty, "a day with nothing logged is nothing, never zeros")
    }

    // MARK: Over time

    private func data(_ days: [(String, [String: Double])], start: String, end: String) throws -> NutritionData {
        let json: [String: Any] = ["enabled": true, "numbers": "all", "today": end, "start": start, "end": end, "apps": ["X"], "app": NSNull(),
                                   "days": days.map { ["date": $0.0, "app": "X", "values": $0.1, "otherApps": []] as [String: Any] }]
        return try JSONDecoder().decode(NutritionData.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Averaged over only the days with a drink, a week with one night out would read as drinking every day.
    func testADayLoggedWithoutAlcoholCountsAsNone() throws {
        let some = try data([("2026-10-13", ["protein_g": 100, "alcohol_drinks": 3]), ("2026-10-14", ["protein_g": 80]), ("2026-10-16", ["energy_kcal": 2000])],
                            start: "2026-10-13", end: "2026-10-19")
        let alcohol = FoodSeries("alcohol_drinks", some, mode: .all, units: .metric).points
        XCTAssertEqual(alcohol.map(\.value), [3, 0, 0], "the day with nothing logged at all stays out")
        XCTAssertEqual(alcohol.average, 1)
        // Every other amount averages the days it was logged.
        XCTAssertEqual(FoodSeries("protein_g", some, mode: .all, units: .metric).points.average, 90)
        // Someone who never logs any isn't told they had none.
        let never = try data([("2026-10-13", ["protein_g": 100]), ("2026-10-14", ["protein_g": 80, "alcohol_drinks": 0])], start: "2026-10-13", end: "2026-10-19")
        XCTAssertEqual(FoodSeries("alcohol_drinks", never, mode: .all, units: .metric).points.map(\.value), [0], "only the day that says so")
    }

    func testLongRangesAreAnAverageDayInEachWeek() throws {
        let start = "2026-07-06"
        let days = (0..<100).map { (Day.add(start, $0), ["protein_g": $0 < 7 ? 70.0 : 100]) }
        let long = try data(days.map { $0 }, start: start, end: Day.add(start, 99))
        XCTAssertTrue(FoodSeries.byWeek(long))
        let bars = FoodSeries("protein_g", long, mode: .all, units: .metric).bars
        XCTAssertEqual(bars.first, Point(date: "2026-07-06", value: 70))
        XCTAssertEqual(bars.dropFirst().first?.value, 100)
        XCTAssertFalse(FoodSeries.byWeek(try data([], start: start, end: Day.add(start, 89))))
        // Water is in the person's own unit, from every app.
        let all = try fixture("nutrition-all")
        let ounces = FoodSeries("water_ml", all, mode: .all, units: .imperial)
        XCTAssertEqual(ounces.points.count, all.water.count)
        XCTAssertEqual(try XCTUnwrap(ounces.points.first?.value), all.water[0].value / 29.5735, accuracy: 0.001)
        XCTAssertEqual(ounces.written(8), "8\u{a0}fl oz")
    }

    func testTheDaysLoggedAreEveryDayOfTheRange() throws {
        let data = try fixture("nutrition-all")
        let cells = DaysLogged.cells(data)
        XCTAssertEqual(cells.count, 14)
        XCTAssertEqual(cells.filter(\.on).count, 12)
        XCTAssertFalse(try XCTUnwrap(cells.first { $0.date == "2026-10-15" }).on)
        // October 6, 2026 is a Tuesday: the second column of the first week.
        XCTAssertEqual([cells[0].week, cells[0].weekday], [0, 1])
        XCTAssertEqual([cells[6].week, cells[6].weekday], [1, 0])
        // A year's months, every other one.
        let year = DaysLogged.cells(try self.data([], start: "2025-10-20", end: "2026-10-19"))
        XCTAssertEqual(DaysLogged.months(year).map(\.date), ["2025-12-01", "2026-02-01", "2026-04-01", "2026-06-01", "2026-08-01", "2026-10-01"])
    }

    // MARK: Words

    /// No scores, nothing left to eat, no praise and no blame, anywhere on the page; and its words are the web's.
    func testThePagesWords() throws {
        let app = try ["Dashboard/NutritionScreen", "Nutrition/FoodDayView", "Nutrition/FoodComposer", "Nutrition/FoodEntrySheet", "Nutrition/FoodOverTime", "Nutrition/EstimateReview",
                       "Nutrition/NutritionChatModel", "Nutrition/FoodDayModel"].map { try web("ios/HealthOSSync/\($0).swift") }.joined()
        for word in ["remaining", " left to", "over your", "under your", "Good job", "Great", "cheat", "burn", "Tone.watch", "Tone.error", "Palette.watch", "Palette.error"] {
            XCTAssertFalse(app.contains(word), word)
        }
        let page = try ["src/pages/Nutrition.tsx", "src/pages/NutritionChat.tsx", "src/pages/FoodLog.tsx"].map(web).joined().replacing(/\s+/, with: " ")
        for words in ["What did you have?", "Two eggs on toast and a coffee", "Greek yogurt, or the number under a barcode", "Working it out", "Make the list", "Estimate", "Look it up",
                      "Search foods", "Remove the photo", "The photo you chose", "Know the amounts?", "Type them in", "Check this before it's saved", "Something wrong?",
                      "The coffee had no milk", "Estimate again", "Together", "Discard", "Log again", "Nothing found. Try fewer words, or other ones.",
                      "Type in the amounts from its label instead.", "Search for the food by name instead.", "healthOS's server sends them your search, never your name.",
                      "What you logged", "Nothing logged here", "What you add shows here. Choose an entry to change or delete it.", "So far today", "The whole day",
                      "No amounts came with what was logged.", "This adds up what you log. There's nothing yet.", "Nothing was logged that day.", "Choose which", "None logged.",
                      "logged here, to change or delete", "Type it in", "Change this", "You can leave this empty.", "What was it?", "How many",
                      "The amounts for this food aren't known.", "Add to the log", "Save changes", "Delete entry", "It goes from this day's log and its totals. You can't undo this.",
                      "Only you can see what you log.", "Change what shows, set your own targets, or turn Nutrition off", "Your target", "An average day in each week",
                      "Protein, carbs and fat", "What tends to go together", "That doesn't show that one causes the other", "Which app counts",
                      "When two apps have the same day, use", "The one with the most in it", "Food apps copy each other's logs, so healthOS counts one a day and never adds them up.",
                      "Nothing logged in these days", "Log something", "Keep track of what you eat and drink", "How much do you want to see?", "It stays yours", "Only you see it",
                      "Never on the Family board, and never in the admin screens.", "Off until you choose", "McFly sees what you see", "No scores and no targets",
                      "You can set a target of your own. healthOS never suggests one."] {
            XCTAssertTrue(app.contains(words), "here: \(words)")
            XCTAssertTrue(page.contains(words), "the web: \(words)")
        }
        // The iPhone's own part keeps its privacy words.
        XCTAssertEqual(FoodDayPage.healthWords(.noEnergy), "Food you log on this iPhone is saved to Apple Health too, with only the amounts you see. healthOS doesn't count it twice.")
        XCTAssertEqual(FoodDayPage.healthWords(.none), "You chose to see no amounts, so what you log here isn't saved to Apple Health.")
    }

    private func web(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }
}
