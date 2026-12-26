import SwiftUI
import XCTest
@testable import HealthOSSync

// The Sleep page (Sleep/): the night's decoding, what the page says of a night and of nights over time, and its words,
// against src/pages/Sleep.tsx. The fixtures are a local test server's made-up demo answers (Fixtures/sleep-*.json).

func sleepFixture(_ name: String) throws -> Data {
    let url = Bundle(for: SleepTests.self).url(forResource: name, withExtension: "json")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
    return try Data(contentsOf: url)
}

func sleepDecode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    try JSONDecoder().decode(T.self, from: try sleepFixture(name))
}

func sleepStatus(_ json: String) throws -> ServerStatus {
    try JSONDecoder().decode(ServerStatus.self, from: Data(json.utf8))
}

/// The demo's status: demo data on, WHOOP connected, every card at its default.
let sleepDemoStatus = #"{"hosted":false,"demo":true,"settings":{"name":"Sam","hiddenCards":[],"shownCards":[],"timeZone":"America/New_York"},"whoop":{"configured":true,"connected":true,"lastSync":null},"apple":{"lastSync":null,"lastImport":null},"fitbit":{"lastImport":null}}"#
/// A new account: no source and no night ever.
let sleepNewStatus = #"{"hosted":false,"demo":false,"settings":{"name":"Sam","hiddenCards":[],"shownCards":[]},"whoop":{"configured":true,"connected":false,"lastSync":null},"apple":{"lastSync":null,"lastImport":null},"fitbit":{"lastImport":null}}"#

@MainActor
final class SleepTests: XCTestCase {
    // MARK: The night

    func testTheDemoNightDecodes() throws {
        let n = try sleepDecode(SleepNightDetail.self, "sleep-night")
        XCTAssertEqual(n.date, "2026-10-26")
        XCTAssertEqual(n.source, "apple")
        XCTAssertGreaterThan(n.segments.count, 10)
        XCTAssertTrue(n.staged)
        XCTAssertNotNil(n.performance)
        XCTAssertNotNil(n.efficiency)
        XCTAssertEqual(n.lastNight, .night("2026-10-26"))
        XCTAssertFalse(n.noNights)
        XCTAssertEqual(n.insights.map(\.id), ["latency", "consistency"])
        let empty = try sleepDecode(SleepNightDetail.self, "sleep-night-empty")
        XCTAssertNil(empty.asleepHours)
        XCTAssertTrue(empty.segments.isEmpty)
        XCTAssertNil(empty.stageTotals)
    }

    /// lastNight missing (an older server) is the full page; null is "no night ever"; one bad stretch is dropped.
    func testOlderAndOddShapes() throws {
        let older = try JSONDecoder().decode(SleepNightDetail.self, from: Data(#"{"date":"2026-10-20","today":"2026-10-27","segments":[],"insights":[]}"#.utf8))
        XCTAssertEqual(older.lastNight, .unknown)
        XCTAssertFalse(older.noNights)
        XCTAssertNil(older.performance, "servers older than the three cards send no performance")
        let none = try JSONDecoder().decode(SleepNightDetail.self, from: Data(#"{"date":"2026-10-27","today":"2026-10-27","lastNight":null,"segments":[],"insights":[]}"#.utf8))
        XCTAssertEqual(none.lastNight, .none)
        XCTAssertTrue(none.noNights)
        let odd = try JSONDecoder().decode(SleepNightDetail.self, from: Data(#"""
        {"date":"2026-10-26","today":"2026-10-27","asleepHours":"seven","stages":{"awake":0.5},
         "segments":[{"start":"2026-10-25T23:00:00-04:00","end":"2026-10-25T23:30:00-04:00","stage":"light"},{"start":3}],
         "insights":[{"id":"a","icon":"moon","text":"One"},{"oops":true}]}
        """#.utf8))
        XCTAssertNil(odd.asleepHours)
        XCTAssertNil(odd.stages, "a stage total it can't read is no totals, not zeros")
        XCTAssertEqual(odd.segments.count, 1)
        XCTAssertEqual(odd.insights.map(\.id), ["a"])
        XCTAssertEqual(odd.stageTotals?.light ?? 0, 0.5, accuracy: 0.001, "a staged night with no totals adds up its stretches")
    }

    func testANightsOffsetIsItsOwn() {
        XCTAssertEqual(SleepClock.offset("2026-10-25T23:18:00-04:00"), -240)
        XCTAssertEqual(SleepClock.offset("2026-10-25T23:18:00+05:30"), 330)
        XCTAssertEqual(SleepClock.offset("2026-10-25T23:18:00Z"), 0)
        XCTAssertNotNil(SleepClock.time("2026-10-26T04:00:00.000Z"))
    }

    // MARK: What the page says of a night

    private func night(_ json: String) throws -> SleepNightDetail { try JSONDecoder().decode(SleepNightDetail.self, from: Data(json.utf8)) }
    private func point(_ value: Double, _ low: Double? = nil, _ high: Double? = nil) -> [Point] { [Point(date: "2026-10-26", value: value, low: low, high: high)] }

    func testTheDemosNight() throws {
        let detail = try sleepDecode(SleepNightDetail.self, "sleep-night")
        let usual: Trends = ["sleep_hours": point(7.163, 6.5, 7.8), "sleep_deep": point(1.372, 0.4, 0.8), "sleep_performance": point(89, 80, 95), "sleep_efficiency": point(93, 95, 97)]
        let nap = TimelineEvent(id: "n", kind: "nap", title: "Nap", start: "2026-10-26T14:00:00-04:00", end: "2026-10-26T14:25:00-04:00", detail: nil)
        let r = NightReading(detail, usual: usual, naps: [nap], shown: { _ in true })
        XCTAssertEqual(r.asleep, 7.163, "the night's own figure is rounded; the trend's isn't")
        XCTAssertEqual(r.at, .within)
        XCTAssertEqual(r.times, "In bed at \(Fmt.clockTime("22:52")), asleep at \(Fmt.clockTime("23:18")), up at \(Fmt.clockTime("06:34")).")
        XCTAssertEqual(r.parts.map(\.stage.label), ["Awake", "REM", "Light", "Deep"])
        XCTAssertEqual(r.parts.map(\.share), [7, 20, 56, 18])
        XCTAssertEqual(r.parts.map(\.at?.isAbove), [nil, nil, nil, true], "no usual, nothing said")
        XCTAssertEqual(r.rest.map(\.name), ["Time to fall asleep", "Sleep performance", "Sleep efficiency", "Nap"])
        XCTAssertEqual(r.rest.map(\.value), ["26m", "89%", "93%", "25m"])
        XCTAssertEqual(r.rest.map(\.metric), [nil, .sleepPerformance, .sleepEfficiency, nil])
        XCTAssertEqual(r.rest[0].note, "6 min slower than usual", "the server's sentence, without what the name says")
        XCTAssertEqual(r.rest[1].note, "WHOOP's score of the sleep you got against the sleep you needed")
        XCTAssertEqual(r.rest[2].note, "Time asleep as a share of the 7h 42m in bed")
        XCTAssertTrue(r.rest[2].at?.isBelow == true)
        XCTAssertEqual(r.rest[3].note, "\(Fmt.clockTime("14:00")) to \(Fmt.clockTime("14:25")), counted in the total")
    }

    /// WHOOP's and NOOP's records begin on getting into bed, and have no stages through the night.
    func testAStrapsNight() throws {
        let r = NightReading(try night(#"""
        {"date":"2026-10-26","today":"2026-10-27","source":"noop","fellAsleep":"2026-10-25T23:05:00-04:00","wokeUp":"2026-10-26T06:50:00-04:00",
         "asleepHours":7.2,"performance":84,"stages":{"awake":0.4,"light":3.9,"deep":1.5,"rem":1.8},"segments":[],"insights":[]}
        """#), usual: nil, naps: [], shown: { _ in true })
        XCTAssertEqual(r.times, "In bed at \(Fmt.clockTime("23:05")), up at \(Fmt.clockTime("06:50")).")
        XCTAssertNil(r.total)
        XCTAssertEqual(r.rest.map(\.note), ["NOOP's estimate of the sleep you got against the sleep you needed"])
        XCTAssertEqual(r.noTimes, NightReading.noTimes["noop"])
    }

    func testAWatchsNightWithoutItsStages() throws {
        let words = { (date: String) in NightReading(SleepNightDetail(date: date, today: "2026-10-27", source: "apple"), usual: nil, naps: [], shown: { _ in true }).noTimes }
        XCTAssertTrue(words("2026-09-27").contains("arrive once"), "30 days: the iPhone sends it again")
        XCTAssertTrue(words("2026-09-26").contains("aren't available"))
    }

    func testWhatIsHiddenIsntThere() throws {
        let detail = try sleepDecode(SleepNightDetail.self, "sleep-night")
        XCTAssertTrue(NightReading(detail, usual: nil, naps: [], shown: { _ in false }).hidden)
        XCTAssertEqual(NightReading(detail, usual: nil, naps: [], shown: { $0 == "sleep.score" }).rest.map(\.name), ["Sleep performance"])
        XCTAssertTrue(NightReading(try sleepDecode(SleepNightDetail.self, "sleep-night-empty"), usual: nil, naps: [], shown: { _ in true }).empty)
    }

    // MARK: Nights over time

    func testTheUsualTimes() throws {
        let stats = { (json: String) in try JSONDecoder().decode(SleepTiming.Stats.self, from: Data(json.utf8)) }
        let few = try stats(#"{"nights":3,"avgBedMin":330,"avgWakeMin":390,"debtNights":0}"#)
        XCTAssertEqual(BedToWake.title(few), "Bed to wake")
        XCTAssertEqual(BedToWake.note(few), "Your usual times show after a week of nights. So far there are 3.")
        let steady = try stats(#"{"nights":28,"avgBedMin":330,"avgWakeMin":390,"bedSd":24,"wakeSd":31,"socialJetlag":48,"debtNights":7}"#)
        XCTAssertEqual(BedToWake.title(steady), "You usually sleep from \(Fmt.clockTime("23:30")) to \(Fmt.clockTime("06:30"))")
        XCTAssertEqual(BedToWake.note(steady), "Give or take 24m at bedtime and 31m at wake-up. Weekends run 48m later.")
        let even = try stats(#"{"nights":28,"avgBedMin":330,"avgWakeMin":390,"bedSd":24,"wakeSd":31,"socialJetlag":-20,"debtNights":7}"#)
        XCTAssertEqual(BedToWake.note(even), "Give or take 24m at bedtime and 31m at wake-up.")
        XCTAssertNil(BedToWake.note(nil))
        XCTAssertEqual(SleepNeed.missing(few), "This shows after two weeks of nights, and you have 3 so far.")
        XCTAssertEqual(SleepNeed.title(debt: 0.01), "You got the sleep you need")
        XCTAssertEqual(SleepNeed.title(debt: 2.5), "You missed 2h 30m on short nights")
    }

    func testStagesAreANightOrAWeek() {
        let made: Trends = ["sleep_deep": [Point(date: "2026-10-19", value: 1), Point(date: "2026-10-20", value: 2)], "sleep_rem": [Point(date: "2026-10-20", value: 2)]]
        XCTAssertEqual(SleepTimePage.stages(made, days: 30), [BarRow(date: "2026-10-19", values: ["sleep_deep": 1]), BarRow(date: "2026-10-20", values: ["sleep_deep": 2, "sleep_rem": 2])])
        XCTAssertEqual(SleepTimePage.stages(made, days: 365), [BarRow(date: "2026-10-19", values: ["sleep_deep": 1.5, "sleep_rem": 2])], "past three months, each stage's average over its week")
        let year = (0..<365).map { Point(date: Day.add("2026-01-01", $0), value: Double($0)) }
        XCTAssertEqual(SleepTimePage.thin(year).count, 29)
        XCTAssertEqual(SleepTimePage.thin(year).first, 6, "the first 13 days' average")
        XCTAssertEqual(SleepTimePage.thin(Array(year.prefix(3))), [0, 1, 2])
    }

    // MARK: Words and links

    /// Every sentence the page shows is the web's own.
    func testTheWordsAreTheWebs() throws {
        let web = try webFile("src/pages/Sleep.tsx") + webFile("src/charts/Night.tsx")
        let app = try ["Sleep/SleepScreen", "Sleep/SleepOneNight", "Sleep/SleepOverTime", "Charts/NightChart", "Charts/BedToWakeChart"].map { try webFile("ios/HealthOSSync/\($0).swift") }.joined()
        for words in [
            "Last night", "Night to ", "Over time", "No nights yet", "Connect a device", "Each night shows here once your watch or strap has sent it. If yours doesn't record sleep, connect one that does.",
            "Connect a watch or a strap that records sleep, and each night shows here.", "No sleep recorded for this night", "No sleep recorded for last night", "Show the night to ",
            "Your watch or strap may not have sent it yet.", "Everything about the night is hidden", "Choose what Sleep shows", "Your night", "You slept ", "Also from this night", "counted in the total",
            "No stages for this night. Apple Watch, WHOOP and Fitbit all record them.", "Deeper sleep reaches lower", "Through the night", "Heart rate. Dashed: your usual day.",
            "WHOOP shares each stage's total, not when in the night it happened.", "The stages through the night arrive once the healthOS iPhone app is updated and syncs.",
            "NOOP's export has this night's stage totals, not when in the night each happened.", "The Fitbit export has this night's stage totals, not when in the night each happened.",
            "The stages through the night aren't available for this night.", "No nights in this range", "Nights from a watch or a strap show here. If yours are older, choose a longer range.",
            "all of this range", "your sleep", "Your usual bedtime and wake-up", "Time asleep", "Stages, a week at a time", "Stages each night", "How much sleep you need",
            "Your need here is the middle of your last 60 nights, kept between 7 and 9 hours. Longer nights aren't taken off.", " Sleep performance uses your strap's own figure.",
            "On average", "Time in bed", "Sleep consistency", "How alike your sleep times are", "What goes with your sleep", "your patterns", "When each night began and ended",
            "These compare your own days with each other. They show what tends to go together, not what causes what.",
            "Nothing stands out yet. Patterns need a few months of days with and without each habit.",
        ] {
            XCTAssertTrue(web.contains(words), "the web says “\(words)”")
            XCTAssertTrue(app.contains(words), "the app says “\(words)”")
        }
        XCTAssertTrue(web.contains("const RESENT_DAYS = \(NightReading.resentDays)"))
    }

    func testALinksTab() throws {
        for tab in ["trends", "stages", "coaching"] { XCTAssertEqual(SleepTab(query: tab), .trends) }
        XCTAssertEqual(SleepTab(query: nil), .night)
        XCTAssertEqual(SleepTab(query: "nonsense"), .night)
        XCTAssertTrue(try webFile("src/components/shell/nav.ts").contains("['trends', 'stages', 'coaching']"))
    }

    func testASource() throws {
        XCTAssertTrue(SleepNoNights.hasSource(try sleepStatus(sleepDemoStatus)))
        XCTAssertFalse(SleepNoNights.hasSource(try sleepStatus(sleepNewStatus)))
        XCTAssertFalse(SleepNoNights.hasSource(nil))
    }
}
