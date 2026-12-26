import SwiftUI
import XCTest
@testable import HealthOSSync

/// The Cycle page: that a save changes the day as it's stored right then, what a day is, and the web's words.
@MainActor
final class CycleTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func fixture() throws -> CycleData {
        try JSONDecoder().decode(CycleData.self, from: Data(contentsOf: root.appendingPathComponent("ios/HealthOSSyncTests/Fixtures/cycle-v2.json")))
    }

    /// A server that keeps one entry a day and replaces the whole of it, as POST /api/cycle/day does.
    @MainActor final class Server {
        var data: CycleData
        var stored: [String: CycleFields] = [:]
        var writes = 0
        var fails = false
        var here = true

        init(_ data: CycleData) { self.data = data }

        var calls: CycleModel.Calls {
            CycleModel.Calls(
                read: {
                    var now = self.data
                    now.days = self.stored.map { CycleLogDay(day: CycleDay(date: $0.key), manual: $0.value) }
                    try await Task.sleep(for: .milliseconds(5))
                    return now
                },
                write: { date, fields in
                    try await Task.sleep(for: .milliseconds(5))
                    if self.fails { throw APIError.network("You're offline.") }
                    self.writes += 1
                    self.stored[date] = fields
                },
                whose: { { self.here } },
                saved: {})
        }
    }

    private func until(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(done(), "never happened")
    }

    // MARK: Saving

    func testTwoQuickTapsAreBothKept() async throws {
        let server = Server(try Self.fixture()), model = CycleModel(calls: server.calls)
        await model.load()
        let today = server.data.today
        model.tap { $0.flow = "light" }
        model.tap { $0.symptoms = ["cramps"] }
        XCTAssertEqual(model.todayShown, CycleFields(flow: "light", symptoms: ["cramps"]), "both show at once")
        XCTAssertEqual(model.status, "Saving…")
        try await until { model.status == "Saved" }
        XCTAssertEqual(server.stored[today], CycleFields(flow: "light", symptoms: ["cramps"]))
        XCTAssertEqual(server.writes, 2)
    }

    func testATapKeepsWhatAnotherDeviceLoggedSinceThePageLoaded() async throws {
        let server = Server(try Self.fixture()), model = CycleModel(calls: server.calls)
        await model.load()
        let today = server.data.today
        server.stored[today] = CycleFields(mucus: "creamy", bbt: 36.52)
        model.tap { $0.flow = "medium" }
        try await until { model.status == "Saved" }
        XCTAssertEqual(server.stored[today], CycleFields(flow: "medium", mucus: "creamy", bbt: 36.52))
        // The page reads the day again once it's saved.
        try await until { model.todayShown == CycleFields(flow: "medium", mucus: "creamy", bbt: 36.52) }
    }

    func testTwoPagesSaveOneAfterTheOther() async throws {
        let server = Server(try Self.fixture()), a = CycleModel(calls: server.calls), b = CycleModel(calls: server.calls)
        async let one: Void = a.save("2026-10-02") { $0.spotting = true }
        async let two: Void = b.save("2026-10-02") { $0.mucus = "dry" }
        _ = try await (one, two)
        XCTAssertEqual(server.stored["2026-10-02"], CycleFields(spotting: true, mucus: "dry"))
    }

    func testATapThatFailsIsTakenBackAndSaysSo() async throws {
        let server = Server(try Self.fixture()), model = CycleModel(calls: server.calls)
        await model.load()
        server.fails = true
        model.tap { $0.flow = "light" }
        try await until { model.saveError != nil }
        XCTAssertNil(model.todayShown.flow)
        XCTAssertEqual(model.saveError, "That didn't save, so it's back to what was logged before. You're offline.")
        server.fails = false
        model.tap { $0.flow = "heavy" }
        try await until { model.status == "Saved" }
        XCTAssertNil(model.saveError)
        XCTAssertEqual(server.stored[server.data.today]?.flow, "heavy")
    }

    func testASaveNeverRunsForWhoeverSignedInSince() async throws {
        let server = Server(try Self.fixture()), model = CycleModel(calls: server.calls)
        async let save: Void = model.save("2026-10-02") { $0.flow = "light" }
        server.here = false
        do { try await save; XCTFail("it was saved") } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(server.writes, 0)
    }

    func testTheWholeDayIsSentAndClearedByItsDateAlone() throws {
        let full = try APIClient.cycleDay("2026-10-02", CycleFields(flow: "light", bbt: 36.5, symptoms: ["acne", "cramps"]))
        XCTAssertEqual(NSDictionary(dictionary: full), ["date": "2026-10-02", "flow": "light", "bbt": 36.5, "symptoms": ["acne", "cramps"]])
        XCTAssertEqual(NSDictionary(dictionary: try APIClient.cycleDay("2026-10-02", CycleFields())), ["date": "2026-10-02"])
    }

    // MARK: Reading a day

    func testADayIsWhatTheWebSaysItIs() throws {
        let data = try Self.fixture(), read = CycleDayReader(data)
        let start = try XCTUnwrap(data.current?.start)
        XCTAssertEqual(read(start).day, 1)
        XCTAssertEqual(read(start).kind, .period)
        XCTAssertEqual(read(start).words, ["Period"])
        let fertile = try XCTUnwrap(data.fertility.first { $0.level == "high" })
        XCTAssertEqual(read(fertile.date).kind, .fertile)
        XCTAssertEqual(read(fertile.date).words.first, "Very fertile, estimated")
        let next = try XCTUnwrap(data.estimate?.nextPeriod)
        XCTAssertEqual(read(next.latest).words, ["Next period may start"])
        // An earlier cycle's ovulation was found, so nothing after it is called an estimate.
        let before = try XCTUnwrap(data.history.first), found = try XCTUnwrap(before.ovulation?.date)
        XCTAssertTrue(read(found).words.contains("Ovulation"))
        XCTAssertEqual(read(Day.add(found, 1)).words, ["After ovulation"])
        XCTAssertNil(read(Day.add(data.history[0].start, -400)).day)
    }

    func testTheHeadlineNeverCallsAPeriodLate() throws {
        let data = try Self.fixture()
        XCTAssertTrue(CycleWords.headline(data).hasPrefix("Day 13. Your next period is likely to start between "))
        let past = try JSONDecoder().decode(CycleData.self, from: Data(#"{"enabled":true,"today":"2026-09-30","days":[],"periods":[],"cycles":[],"current":{"start":"2026-08-26","day":36},"estimate":{"nextPeriod":{"date":"2026-09-24","earliest":"2026-09-24","latest":"2026-09-24"},"ovulation":"2026-09-11","fertile":{"start":"2026-09-04","end":"2026-09-15"}}}"#.utf8))
        XCTAssertEqual(CycleWords.headline(past), "Day 36. Your period was likely to start around \(Fmt.day("2026-09-24")).")
    }

    func testAMonthsWeeksStartOnMonday() {
        let weeks = CycleCalendar.weeks("2026-12")
        XCTAssertEqual(weeks.first, [nil, "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"])
        XCTAssertEqual(weeks.last?.compactMap { $0 }, ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31"])
        XCTAssertEqual(CycleCalendar.weeks("2027-02").count, 4, "February 2027 starts on a Monday")
        XCTAssertEqual(CycleCalendar.weeks("2017-01").first?[6], "2017-01-01", "and before the day it counts from")
    }

    func testATypedTemperature() throws {
        XCTAssertEqual(try CycleDaySheet.celsius(" 36,5 ", .metric), 36.5)
        XCTAssertEqual(try XCTUnwrap(CycleDaySheet.celsius("97.7", .imperial)), 36.5, accuracy: 0.0001)
        XCTAssertNil(try CycleDaySheet.celsius("", .metric))
        for bad in ["41", "abc", "97.7"] {
            XCTAssertThrowsError(try CycleDaySheet.celsius(bad, .metric)) { XCTAssertEqual($0.localizedDescription, "Write the temperature as a number between 34 and 40°C.") }
        }
    }

    // MARK: The web's words, colours and privacy

    func testTheWordsAreTheWebs() throws {
        let words = try String(contentsOf: Self.root.appendingPathComponent("src/components/cycle/words.ts"), encoding: .utf8)
        let lists = [CycleWords.flow, CycleWords.test, CycleWords.mucus, CycleWords.sex, CycleWords.disturbed, CycleWords.symptom, CycleWords.source, CycleWords.readings, CycleWords.fertile]
        for (key, label) in lists.flatMap({ $0 }) { XCTAssertTrue(words.contains("\(key): '\(label)'"), "\(key): \(label)") }
        for (key, p) in CycleWords.phase { XCTAssertTrue(words.contains("\(key): { name: '\(p.name)', note: '\(p.note)', when: '\(p.when)' }"), key) }
        for kind in CycleKind.allCases { XCTAssertTrue(words.contains("'\(kind.name)'"), kind.name) }
        XCTAssertTrue(words.contains("DAYS = \(CycleWords.days)"))
        XCTAssertTrue(words.contains("period: 'var(--data-3)', start: 'var(--data-3)', fertile: 'var(--data-2)', after: 'var(--accent)'"), "a phase keeps one colour everywhere")
        XCTAssertEqual(CycleKind.allCases.map(\.color), [.data3, .data2, .accent, .data3])
    }

    /// The page's sentences, word for word: every quoted line of the iPhone's page is in the web's files.
    func testThePagesSentencesAreTheWebs() throws {
        let web = try ["src/pages/Cycle.tsx", "src/components/cycle/LogDay.tsx", "src/components/cycle/Calendar.tsx", "src/components/cycle/History.tsx", "src/components/cycle/Strip.tsx"]
            .map { try String(contentsOf: Self.root.appendingPathComponent($0), encoding: .utf8) }.joined()
        for line in ["Cycle tracking is off", "Turn it on to log periods, symptoms and temperature, and to see when your next period is likely to start. Only you can see it.", "Turn it on in your profile",
                     "If it has started, log its first day in the calendar below.", "Log your most recent one to see estimates again.", "They can still be wrong, so don’t use them as contraception: a day outside the fertile days isn’t a safe day.",
                     "Each tap saves by itself.", "Tests, temperature and more", "Clear what you logged on this day?", "It can't be undone. Anything from Apple Health stays.", "Taken with a thermometer, before getting up.",
                     "This leaves the morning’s readings, from your thermometer, Watch and WHOOP, out of the search for a rise.", "Fertile, deeper when more so", "Something else logged", "Fertile, taller when more so",
                     "Temperature through your cycle", "It rises a little after ovulation and stays up until the next period.", "Cover line, which a rise has to pass", "A hollow dot is a reading left out of the search for a rise.",
                     "That’s outside the ranges doctors usually see (FIGO). It’s often nothing, but worth mentioning to one if it goes on.", "No temperatures in this cycle.", "These show after a few cycles:"] {
            XCTAssertTrue(web.contains(line), line)
        }
    }

    /// Nothing about the cycle is logged, kept on disk, copied, or put in a notification or a widget.
    func testTheCycleIsNeverLoggedOrKept() throws {
        let folder = Self.root.appendingPathComponent("ios/HealthOSSync/Cycle")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 4)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["print(", "NSLog", "Logger", "os_log", "UserDefaults", "AppStorage", "SceneStorage", "FileManager", ".write(to", "UNUserNotification", "UNMutable", "WidgetCenter", "UIPasteboard", "ShareLink", "NSUserActivity"] {
                XCTAssertFalse(text.contains(word), "\(word) in \(file.lastPathComponent)")
            }
        }
    }
}
