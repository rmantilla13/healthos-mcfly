import SwiftUI
import XCTest
@testable import HealthOSSync

/// Home's words and choices against the web's own files (src/pages/Home.tsx, src/App.tsx), from made-up readings.
@MainActor
final class HomeTests: MadeUpCase {
    private func day(_ query: [String: String] = [:]) throws -> HomeDay {
        let asked = ["metrics": Reading.metrics(HomeDay.signals).joined(separator: ","), "days": "30", "usual": "1"].merging(query) { $1 }
        return HomeDay(summary: try JSONDecoder().decode(Summary.self, from: MadeUp.fixture("summary")), trends: try JSONDecoder().decode(Trends.self, from: MadeUp.trends(asked)))
    }

    /// What's outside the usual comes first and the rest keep their order; energy stands in for strain only without it; a
    /// temperature shows only on a day it's outside the usual.
    func testWhichReadingsShowAndInWhatOrder() throws {
        let all = try day().readings(units: .metric) { _ in true }
        XCTAssertEqual(all.first?.signal.id, "hrv")
        XCTAssertTrue(all.first?.isOut == true)
        XCTAssertEqual(all.filter(\.isOut).count, 1)
        XCTAssertTrue(all.contains { $0.metric == "strain" })
        XCTAssertFalse(all.contains { $0.metric == "active_energy" || $0.metric == "wrist_temp" })
        MadeUp.without = ["strain"]
        XCTAssertTrue(try day().readings(units: .metric) { _ in true }.contains { $0.metric == "active_energy" })
        XCTAssertFalse(try day().readings(units: .metric) { $0 != "home.load" }.contains { $0.metric == "active_energy" }, "hidden with strain's choice")
        XCTAssertFalse(try day().readings(units: .metric) { $0 != "home.hrv" }.contains { $0.signal.id == "hrv" })

        var trends = try day().trends
        trends["wrist_temp"] = trends["wrist_temp"]?.enumerated().map { i, p in i == 29 ? Point(date: p.date, value: 38.5, low: p.low, high: p.high) : p }
        let hot = HomeDay(summary: try day().summary, trends: trends).readings(units: .metric) { _ in true }
        XCTAssertTrue(hot.contains { $0.metric == "wrist_temp" })
    }

    func testTheFirstSentenceStandsOut() {
        XCTAssertEqual(HomeSay.parts("Your sleep is 8.4 h, above your usual 7 to 8. Everything else is as usual.").first, "Your sleep is 8.4 h, above your usual 7 to 8.")
        XCTAssertEqual(HomeSay.parts("Your sleep is 8.4 h, above your usual 7 to 8. Everything else is as usual.").rest, "Everything else is as usual.")
        XCTAssertEqual(HomeSay.parts("No readings for this day.").rest, "")
    }

    // MARK: Food and journal

    private func entry(_ values: [String: Double], date: String = MadeUp.today) -> FoodEntry {
        FoodEntry(id: UUID().uuidString, date: date, time: "08:00", name: "Made up", portion: "1", quantity: 1, values: values, method: "quick", ref: nil, version: 1, origin: "web")
    }

    /// Calories only for someone who chose to see every number.
    func testTheFoodRowSaysWhatWasLogged() {
        let log = [entry(["energy_kcal": 640, "protein_g": 20]), entry(["energy_kcal": 600]), entry(["water_ml": 250]), entry(["energy_kcal": 900], date: "2026-10-15")]
        let said = { (e: [FoodEntry], day: String, mode: NutritionMode?) in HomeLog.said(e, day: day, today: MadeUp.today, mode: mode) }
        XCTAssertEqual(said(log, MadeUp.today, .all), "2 entries today, 1,240 kcal")
        for mode in [NutritionMode.noEnergy, .none, nil] { XCTAssertEqual(said(log, MadeUp.today, mode), "2 entries today") }
        XCTAssertEqual(said(log, "2026-10-15", .noEnergy), "1 entry that day")
        XCTAssertEqual(said([log[2]], MadeUp.today, .all), "Only water today")
        XCTAssertEqual(said([], "2026-10-14", .all), "Nothing logged that day")
    }

    /// Home says that something was written, never what.
    func testTheJournalRowNeverShowsWhatWasWritten() throws {
        let data = try JSONDecoder().decode(JournalData.self, from: Data(#"{"today":"2026-10-16","entries":[{"id":"1","date":"2026-10-16","time":"07:30","text":"Private words","mood":null,"origin":"web","createdAt":"2026-10-16T12:30:00Z","updatedAt":"2026-10-16T12:30:00Z"}]}"#.utf8))
        let now = HomeLog.written(data.entries, day: MadeUp.today, today: MadeUp.today)
        XCTAssertEqual(now.note, "Written at \(Fmt.clockTime("07:30"))")
        XCTAssertEqual(now.button, "Write more")
        XCTAssertEqual(HomeLog.written([], day: MadeUp.today, today: MadeUp.today).button, "Write a check-in")
        XCTAssertEqual(HomeLog.written([], day: "2026-10-15", today: MadeUp.today).note, "Nothing written that day")
        XCTAssertEqual(HomeLog.written([], day: "2026-10-15", today: MadeUp.today).button, "Open Journal")
    }

    // MARK: The week

    func testTheWeekNextToTheOneBefore() throws {
        let write = { (v: Double) in Fmt.number(v) }
        XCTAssertNil(HomeWeek.change(5, nil, small: 1, write, more: "more", less: "less"))
        XCTAssertEqual(HomeWeek.change(5.5, 5, small: 1, write, more: "more", less: "less"), "about the same")
        XCTAssertEqual(HomeWeek.change(8, 5, small: 1, write, more: "more", less: "less"), "3 more")
        XCTAssertEqual(HomeWeek.change(2, 5, small: 1, write, more: "more", less: "fewer"), "3 fewer")
        let s = try day().summary, week = try XCTUnwrap(s.week)
        let items = HomeWeek.figures(week, today: s.today)
        XCTAssertEqual(items.map(\.name), ["Sleep a night", "Steps a day", "Workouts", "Resting heart rate", "Heart rate variability", "Recovery"])
        XCTAssertEqual(items[0].note, "about the same")
        XCTAssertEqual(items[1].note, "20% more\nup to yesterday\ngoal met on 3 of 5 days")
        XCTAssertEqual(items[2].note, "5h 40m in all")
        XCTAssertEqual(HomeWeek.span(week), "Monday to Friday")
        for name in items.map(\.name) { XCTAssertTrue(try webFile("src/pages/Home.tsx").contains(name), name) }
    }

    /// Beside the week's own figures, only the insights those don't already say.
    func testInsightsDontRepeatTheWeek() throws {
        let s = try day().summary
        XCTAssertEqual(HomeWeek.insights(s, try dashboard(["shownCards": ["home.insights", "home.week"]]))?.map(\.id), ["recovery", "bedtime"])
        XCTAssertEqual(HomeWeek.insights(s, try dashboard(["shownCards": ["home.insights"]]))?.map(\.id), ["rhr", "recovery", "steps", "bedtime"])
        XCTAssertFalse(HomeWeek.shows(s, try dashboard()), "off until turned on")
    }

    // MARK: Words from the web

    func testTheWordsAreTheWebs() throws {
        let home = try webFile("src/pages/Home.tsx"), app = try webFile("src/App.tsx"), shell = try webFile("src/components/shell/Shell.tsx")
        for words in ["Your readings", "Your usual", "Each small line is one of the 30 days before. Your usual is where most of them fall.", "Keep track of what you eat and drink.",
                      "The log here goes back a month", "How are you feeling today?", "Write a check-in", "Choose what Home shows", "This fills in after a week or two of readings.",
                      ", next to the same days last week"] {
            XCTAssertTrue(home.contains(words), words)
        }
        XCTAssertTrue(app.contains(HomeNotices.connect))
        for words in ["Your family can see your daily status and your last 30 days on the", "page. You can turn that off in", "Got it", "Connect a device"] { XCTAssertTrue(app.contains(words), words) }
        XCTAssertTrue(shell.contains("healthOS shows your own measurements. It doesn't diagnose."))
    }

    func testNothingConnected() throws {
        func says(_ json: String) throws -> Bool { HomeNotices.noSources(try JSONDecoder().decode(ServerStatus.self, from: Data(json.utf8))) }
        XCTAssertTrue(try says(#"{"demo":false,"apple":{},"whoop":{"connected":false}}"#))
        XCTAssertFalse(try says(#"{"demo":true,"apple":{},"whoop":{"connected":false}}"#), "demo data shows")
        XCTAssertFalse(try says(#"{"demo":false,"apple":{"lastSync":{"syncedAt":"2026-10-19T08:00:00Z"}},"whoop":{"connected":false}}"#))
        XCTAssertFalse(try says(#"{"demo":false,"apple":{},"whoop":{"connected":true}}"#))
        XCTAssertFalse(try says(#"{"demo":false,"apple":{},"whoop":{},"fitbit":{"lastImport":{"importedAt":"2026-10-19","metrics":[]}}}"#))
        XCTAssertFalse(try says("{}"), "a status that says nothing about sources says nothing")
        XCTAssertFalse(HomeNotices.noSources(nil))
    }

    // MARK: Sync

    func testWhenTheReadingsLastCameIn() throws {
        let now = Date()
        XCTAssertEqual(SyncFreshness.of(syncing: true, last: now.addingTimeInterval(-90_000), now: now), .syncing)
        XCTAssertEqual(SyncFreshness.of(syncing: false, last: now.addingTimeInterval(-86_400), now: now), .synced(now.addingTimeInterval(-86_400)), "exactly 24 hours still counts")
        XCTAssertEqual(SyncFreshness.of(syncing: false, last: now.addingTimeInterval(-86_401), now: now), .stale(now.addingTimeInterval(-86_401)))
        XCTAssertEqual(SyncFreshness.syncing.words(now: now), "Syncing…")
        XCTAssertEqual(SyncFreshness.synced(now.addingTimeInterval(-20)).words(now: now), "Synced just now")
        XCTAssertEqual(SyncFreshness.stale(nil).words(now: now), "Not synced yet")
        XCTAssertTrue(SyncFreshness.stale(now.addingTimeInterval(-2 * 86_400)).words(now: now).hasPrefix("Last synced "))
    }

    /// Only a sync that went through counts; the server's last syncs, which outlast a relaunch, do too, WHOOP's only while
    /// it's connected.
    func testOnlyASyncThatWentThroughCounts() throws {
        let now = Date()
        let skipped = SourcesSyncStatus(finishedAt: now, apple: .skipped("Signed out."), whoop: .skipped("Sign in."), hint: nil)
        XCTAssertNil(SyncFreshness.lastSynced(report: nil, sources: skipped, status: nil))
        let failed = SourcesSyncStatus(finishedAt: now, apple: .failed("Offline"), whoop: .skipped("Not connected"), hint: nil)
        XCTAssertNil(SyncFreshness.lastSynced(report: SyncReport(finishedAt: now, ok: false, message: "Offline"), sources: failed, status: nil))
        XCTAssertEqual(SyncFreshness.lastSynced(report: nil, sources: SourcesSyncStatus(finishedAt: now, apple: .ok, whoop: .failed("WHOOP is down"), hint: nil), status: nil), now)
        func status(connected: Bool) throws -> ServerStatus {
            try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"apple":{"lastSync":{"syncedAt":"2026-10-20T08:00:00.000Z"}},"whoop":{"connected":\#(connected),"lastSync":"2026-10-21T09:30:00Z"}}"#.utf8))
        }
        let fmt = ISO8601DateFormatter.flexible
        XCTAssertEqual(SyncFreshness.lastSynced(report: nil, sources: nil, status: try status(connected: true)), fmt.flexibleDate("2026-10-21T09:30:00Z"))
        XCTAssertEqual(SyncFreshness.lastSynced(report: nil, sources: nil, status: try status(connected: false)), fmt.flexibleDate("2026-10-20T08:00:00.000Z"))
    }

    // MARK: Pressing

    /// A row opens its metric's sheet, and every row can be pressed.
    func testEachReadingOpensWhatItMeans() async throws {
        let d = try dashboard(["shownCards": ["home.load", "home.activity"]])
        let readings = try day().readings(units: .metric, shown: d.cardShown)
        var opened: [String] = []
        try await HostedAccessibility.onScreen(HomeReadings(readings: readings, today: MadeUp.today) { opened.append($0.signal.id) }.environment(d), height: 1400) { elements in
            for r in readings {
                let row = try XCTUnwrap(elements.first { Self.identifier($0) == "reading-\(r.signal.id)" }, r.signal.id)
                XCTAssertTrue(row.accessibilityActivate())
                XCTAssertTrue(row.accessibilityLabel?.contains(r.signal.name) == true)
            }
        }
        XCTAssertEqual(opened, readings.map(\.signal.id))
    }

    /// Home asks for nothing it doesn't show: no food log without Nutrition, no cycle without tracking, no hidden journal.
    func testHomeReadsOnlyWhatItShows() async throws {
        let d = try dashboard(["hiddenCards": ["home.journal"]])
        try await HostedAccessibility.onScreen(onPage(TodayContent(summary: try XCTUnwrap(d.summary)), d)) { _ in }
        XCTAssertTrue(MadeUp.asked.contains { $0.hasPrefix("/api/trends") })
        XCTAssertFalse(MadeUp.asked.contains { $0.hasPrefix("/api/nutrition") || $0.hasPrefix("/api/cycle") || $0.hasPrefix("/api/journal") }, "\(MadeUp.asked)")
    }

    /// Log food opens Nutrition with its composer, once per press, so coming back to the tab never raises the keyboard.
    func testLogFoodOpensNutritionsComposerOncePerPress() async throws {
        XCTAssertTrue(try webFile("src/pages/Home.tsx").contains("#/nutrition?compose=1"))
        let d = try dashboard(["nutrition": true, "nutritionNumbers": "all"])
        var link = NutritionLink()
        try await HostedAccessibility.onScreen(onPage(TodayContent(summary: try XCTUnwrap(d.summary)), d), height: 2600) { elements in
            let button = try XCTUnwrap(elements.first { Self.identifier($0) == "home.logFood" })
            XCTAssertTrue(button.accessibilityActivate())
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(d.tab, .nutrition)
            XCTAssertEqual(link.take(d.request(for: .nutrition))?.compose, true)
            XCTAssertNil(link.take(d.request(for: .nutrition)), "applied once")
        }
    }

    /// Home is one person's on one server: another server, or someone else, makes it anew.
    func testHomeIsMadeAnewForAnotherServerOrPerson() throws {
        func status(_ id: String) throws -> ServerStatus {
            try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"user":{"id":"\#(id)","email":"\#(id)@example.test","role":"member"}}"#.utf8))
        }
        let d = Dashboard()
        Config.serverText = "https://one.example.test"
        d.apply(status: try status("owner"))
        let first = TodayScreen.identity(of: d)
        XCTAssertEqual(TodayScreen.identity(of: d), first, "the same person on the same server keeps their Home")
        Config.serverText = "http://192.168.0.2:8080"
        XCTAssertNotEqual(TodayScreen.identity(of: d), first, "the same account id on another server")
        Config.serverText = "https://one.example.test"
        d.apply(status: try status("u-sam"))
        XCTAssertNotEqual(TodayScreen.identity(of: d), first, "someone else")
    }
}
