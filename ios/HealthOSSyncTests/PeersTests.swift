import SwiftUI
import XCTest
@testable import HealthOSSync

/// Profile's People your age (Peers/): GET /api/peers read as shared/peers.ts sends it, and shown in
/// src/pages/Profile.tsx's words and formats. peers-ready.json and peers-demo.json are written by hand as server/peers.ts
/// compare() would answer (a group of 20 or more can't exist on a local server): testTheFixturesAreAnswersTheServerCanSend
/// holds them to it. peers-demo.json's group is the server's own sample group (SAMPLE, sampleGroup) for its two
/// measurements. The not-taking-part answers are a local server's.
@MainActor
final class PeersTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try XCTUnwrap(try? Data(contentsOf: url), "missing fixture \(name).json")
    }

    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }

    private func decode(_ json: String) throws -> PeerData {
        try JSONDecoder().decode(PeerData.self, from: Data(json.utf8))
    }

    private func metric(_ id: String, in data: PeerData) throws -> PeerMetric {
        try XCTUnwrap(data.metrics.first { $0.id == id }, id)
    }

    // MARK: Reading the answer

    func testNotTakingPartForEachReason() throws {
        for reason in ["off", "no_age", "under_age", "no_accounts"] {
            let data = try decode(#"{"participating":false,"reason":"\#(reason)"}"#)
            XCTAssertFalse(data.participating)
            XCTAssertEqual(data.reason, reason)
        }
    }

    func testALocalServersAnswers() throws {
        // A made-up account on a local server, taking part with an age and no readings yet.
        let none = try decode(#"{"participating":true,"ageBand":"30–39","window":{"from":"2026-09-27","to":"2026-10-26"},"metrics":[]}"#)
        XCTAssertTrue(none.participating)
        XCTAssertTrue(none.metrics.isEmpty, "shows the no-readings line")
        XCTAssertFalse(none.gathering)
    }

    func testTakingPartReadsEachMeasurementOnItsOwn() throws {
        let data = try JSONDecoder().decode(PeerData.self, from: fixture("peers-ready"))
        XCTAssertTrue(data.participating)
        XCTAssertEqual(data.ageBand, "30–39")
        XCTAssertEqual(data.window, PeerData.Window(from: "2026-09-27", to: "2026-10-26"))
        XCTAssertNil(data.demo)
        XCTAssertEqual(data.metrics.map(\.id), ["resting_hr|whoop", "sleep_hours|apple", "steps|apple", "spo2|apple", "hrv_rmssd|whoop", "recovery|whoop", "resp_rate|whoop"])
        let rhr = try metric("resting_hr|whoop", in: data)
        XCTAssertEqual(rhr.quarter, .belowP25)
        XCTAssertEqual(rhr.group, PeerMetric.Group(size: "50+", median: 60, p25: 56, p75: 65))
        XCTAssertNil(try metric("hrv_rmssd|whoop", in: data).group, "only a ready one has a group")
        // The fixture's quarters are what shared/peers.ts peerBand says for its rounded figures.
        for m in data.metrics where m.status == "ready" {
            let g = try XCTUnwrap(m.group)
            XCTAssertEqual(Peers.band(you: try XCTUnwrap(m.you), p25: g.p25, median: g.median, p75: g.p75), m.quarter, m.id)
        }
    }

    /// What compare() (server/peers.ts) can answer: every row has your own average, rounded to its pair's digits;
    /// fewer than PEER_MIN_DAYS days of yours is not_enough_days, before the group is looked at; a ready row's
    /// quartiles are rounded to the pair's digits, its quarter is peerBand's for them, and its size is a bucket.
    func testTheFixturesAreAnswersTheServerCanSend() throws {
        let server = try web("server/peers.ts")
        XCTAssertTrue(server.contains("if (own.days < PEER_MIN_DAYS) return { ...base, status: 'not_enough_days' };"))
        XCTAssertTrue(server.contains("const you = round(own.avg, digits);"))
        XCTAssertTrue(server.contains("median: round(quantile(sorted, 0.5), digits), p25: round(quantile(sorted, 0.25), digits), p75: round(quantile(sorted, 0.75), digits)"))
        func rounded(_ v: Double, _ digits: Int) -> Bool {
            let scale = pow(10, Double(digits))
            return abs((v * scale).rounded() / scale - v) < 1e-9
        }
        for name in ["peers-ready", "peers-demo"] {
            let data = try JSONDecoder().decode(PeerData.self, from: fixture(name))
            XCTAssertFalse(data.metrics.isEmpty, name)
            for m in data.metrics {
                let digits = try XCTUnwrap(Peers.pair(metric: m.metric, source: m.source), m.id).digits
                let you = try XCTUnwrap(m.you, "\(name) \(m.id): compare() always sends your average")
                XCTAssertTrue(rounded(you, digits), "\(name) \(m.id)")
                switch m.status {
                case "not_enough_days":
                    XCTAssertLessThan(m.yourDays, Peers.minDays, "\(name) \(m.id)")
                case "gathering":
                    XCTAssertGreaterThanOrEqual(m.yourDays, Peers.minDays, "\(name) \(m.id)")
                    XCTAssertNil(m.group)
                case "ready":
                    XCTAssertGreaterThanOrEqual(m.yourDays, Peers.minDays, "\(name) \(m.id)")
                    let g = try XCTUnwrap(m.group, m.id)
                    for q in [g.p25, g.median, g.p75] { XCTAssertTrue(rounded(q, digits), "\(name) \(m.id) \(q)") }
                    XCTAssertTrue(["20+", "50+", "100+"].contains(g.size), m.id)
                    XCTAssertEqual(Peers.band(you: you, p25: g.p25, median: g.median, p75: g.p75), m.quarter, "\(name) \(m.id)")
                default:
                    XCTFail("\(name) \(m.id): \(m.status)")
                }
            }
        }
        // The sample group is 64 made-up people: 50+.
        XCTAssertTrue(server.contains("const SAMPLE_SIZE = 64;"))
        XCTAssertTrue(server.contains("resting_hr: { center: 60, spread: 7 },"))
        XCTAssertTrue(server.contains("sleep_hours: { center: 7, spread: 0.7 },"))
    }

    func testOddShapesKeepWhatCanBeRead() throws {
        // A row with no metric is dropped on its own; the rest stay.
        let partial = try decode(#"{"participating":true,"ageBand":"30–39","window":{"from":"2026-09-27","to":"2026-10-26"},"metrics":[{"metric":"steps","source":"apple","you":8412,"yourDays":30,"status":"gathering"},{"source":"apple","status":"ready"}]}"#)
        XCTAssertEqual(partial.metrics.map(\.id), ["steps|apple"])
        // shared/peers.ts allows no average of your own (null): the row says so by leaving it out.
        let noAverage = try decode(#"{"participating":true,"ageBand":"30–39","window":{"from":"2026-09-27","to":"2026-10-26"},"metrics":[{"metric":"resp_rate","source":"whoop","you":null,"yourDays":9,"status":"gathering"}]}"#)
        XCTAssertNil(try XCTUnwrap(noAverage.metrics.first).you)
        // A band the app doesn't know, a group it can't read and no day count: the rest of the row stays.
        let data = try decode(#"{"participating":true,"ageBand":"70+","window":{"from":"2026-09-27","to":"2026-10-26"},"metrics":[{"metric":"steps","source":"apple","you":5000,"status":"ready","band":"top_tenth","group":"lots"}],"demo":true}"#)
        let m = try XCTUnwrap(data.metrics.first)
        XCTAssertNil(m.quarter)
        XCTAssertNil(m.group)
        XCTAssertEqual(m.yourDays, 0)
        XCTAssertEqual(data.demo, true)
        // Without `participating` it isn't an answer at all.
        XCTAssertThrowsError(try decode(#"{"reason":"off"}"#))
    }

    func testTheGatheringNoteOnlyWhileNothingIsReady() throws {
        let ready = try JSONDecoder().decode(PeerData.self, from: fixture("peers-ready"))
        XCTAssertFalse(ready.gathering, "one is ready")
        let waiting = PeerData(participating: true, metrics: ready.metrics.filter { $0.status != "ready" })
        XCTAssertTrue(waiting.gathering)
        let notEnough = PeerData(participating: true, metrics: ready.metrics.filter { $0.status == "not_enough_days" })
        XCTAssertFalse(notEnough.gathering, "too few days of your own isn't the group gathering")
        XCTAssertFalse(PeerData(participating: true).gathering)
    }

    // MARK: Words and numbers, as Profile.tsx has them

    func testTheWordsAreProfiles() throws {
        let profile = try web("src/pages/Profile.tsx").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "{PEER_MIN_OTHERS}", with: "\(Peers.minOthers)").replacingOccurrences(of: "{PEER_MIN_DAYS}", with: "\(Peers.minDays)")
        for words in [PeerWords.noAccounts, PeerWords.takingPart, PeerWords.needsAge, PeerWords.underAge, PeerWords.demo, PeerWords.gathering, PeerWords.noReadings,
                      PeerWords.waiting, PeerWords.closing, "Compare me with people my age", "People your age", "Add your age", "your comparison"] {
            XCTAssertTrue(profile.contains(words), words)
        }
        // The templates.
        XCTAssertTrue(profile.contains("Ages {data.ageBand}, with your averages from {fmtDate(data.window.from)} to {fmtDate(data.window.to)}."))
        // fmtDate reads a day as UTC midnight, so the window never moves a day with the phone's time zone.
        XCTAssertEqual(PeerWords.window(ageBand: "30–39", from: "2026-09-27", to: "2026-10-26"),
                       "Ages 30–39, with your averages from \(Fmt.day("2026-09-27")) to \(Fmt.day("2026-10-26")).")
        XCTAssertTrue(Fmt.day("2026-09-27").contains("27"))
        XCTAssertTrue(profile.contains("{m.yourDays} of 7 days so far. Your result shows after 7."))
        XCTAssertTrue(profile.contains("Half the group is between {write(group.p25)} and {write(group.p75)}, with the middle at {write(group.median)}."))
        XCTAssertTrue(profile.contains(" of {group.size} people"))
        for band in Peers.Band.allCases { XCTAssertTrue(profile.contains("\(band.rawValue): '\(PeerWords.quarter(band))'"), band.rawValue) }
        XCTAssertTrue(profile.contains("const SOURCE: Record<string, string> = { whoop: 'WHOOP', apple: 'Apple Health', demo: 'Sample' };"))
        XCTAssertEqual(["whoop", "apple", "demo", "garmin"].map { PeerWords.source(PeerMetric(metric: "steps", source: $0, you: nil, yourDays: 0, status: "")) },
                       ["WHOOP", "Apple Health", "Sample", "garmin"])
    }

    func testValuesReadAsTheWebs() throws {
        let data = try JSONDecoder().decode(PeerData.self, from: fixture("peers-ready"))
        let rhr = try metric("resting_hr|whoop", in: data)
        XCTAssertEqual([PeerWords.name(rhr), PeerWords.write(54, rhr), PeerWords.unit(rhr)], ["Resting heart rate", "54", "bpm"])
        // Sleep in hours and minutes, the minutes rounded first.
        let sleep = try metric("sleep_hours|apple", in: data)
        XCTAssertEqual(PeerWords.write(7.4, sleep), "7h 24m")
        XCTAssertEqual(PeerWords.write(7.999, sleep), "8h 00m", "never 7h 60m")
        XCTAssertEqual(PeerWords.spoken(try XCTUnwrap(sleep.group), sleep), "Half the group is between 6h 30m and 7h 36m, with the middle at 7h 06m.")
        XCTAssertEqual(PeerWords.write(8412, try metric("steps|apple", in: data)), Fmt.number(8412))
        // The pair's own digits, a decimal for blood oxygen.
        XCTAssertEqual(PeerWords.write(96.8, try metric("spo2|apple", in: data)), Fmt.number(96.8, 1))
        XCTAssertEqual(PeerWords.notEnoughDays(try metric("recovery|whoop", in: data)), "3 of 7 days so far. Your result shows after 7.")
        // The demo sample uses its metric's first pair; one the app doesn't know shows its id and no unit.
        XCTAssertEqual(PeerWords.write(14.8, PeerMetric(metric: "resp_rate", source: "demo", you: 14.8, yourDays: 30, status: "ready")), Fmt.number(14.8, 1))
        let unknown = PeerMetric(metric: "made_up", source: "apple", you: 41.6, yourDays: 9, status: "gathering")
        XCTAssertEqual([PeerWords.name(unknown), PeerWords.write(41.6, unknown), PeerWords.unit(unknown)], ["made_up", "42", ""])
    }

    // MARK: Reading, and what a failed read says

    /// A refused or failed read through the client's own answer checks (APIClient.checked, unreachable).
    private func refusal(_ status: Int, _ body: String) -> Error {
        let client = APIClient(base: URL(string: "http://localhost:8805")!)
        let response = HTTPURLResponse(url: URL(string: "http://localhost:8805/api/peers")!, statusCode: status, httpVersion: nil, headerFields: nil)!
        do {
            _ = try client.checked(Data(body.utf8), response, path: "/peers", sent: nil)
            XCTFail("a \(status) went through")
            return APIError.server(status, "")
        } catch {
            return error
        }
    }

    func testAFailedReadSaysWhatTheWebSays() async throws {
        let lib = try web("src/lib.ts")
        // server/peers.ts's error handler: 500 {error: 'Something went wrong'}. The web shows body.error as it is.
        XCTAssertTrue(try web("server/peers.ts").contains("res.status(500).json({ error: 'Something went wrong' });"))
        XCTAssertTrue(lib.contains("throw new Error(body?.error ?? 'Something went wrong. Try again in a moment.');"))
        let reader = PeerReader()
        let failed = refusal(500, #"{"error":"Something went wrong"}"#)
        await reader.read { throw failed }
        XCTAssertEqual(reader.error, "Something went wrong", "no \"Server answered 500\"")
        XCTAssertFalse(reader.missing, "a failure isn't an older server: the card stays")
        // A proxy's page with no words of ours: the web's plain fallback.
        let bare = refusal(502, "<html>Bad Gateway</html>")
        await reader.read { throw bare }
        XCTAssertEqual(reader.error, "Something went wrong. Try again in a moment.")
        // Offline: the web's request() words, not the phone's own.
        XCTAssertTrue(lib.contains("\"Couldn't reach healthOS. Check your connection and try again.\""))
        let offline = APIClient(base: URL(string: "http://localhost:8805")!).unreachable(URLError(.notConnectedToInternet))
        await reader.read { throw offline }
        XCTAssertEqual(reader.error, "Couldn't reach healthOS. Check your connection and try again.")
        // A read cut short (the card closed) says nothing.
        let quiet = PeerReader()
        await quiet.read { throw URLError(.cancelled) }
        XCTAssertNil(quiet.error)
        // The next answer clears the failure and shows.
        await reader.read { PeerData(participating: false, reason: "off") }
        XCTAssertNil(reader.error)
        XCTAssertEqual(reader.data, PeerData(participating: false, reason: "off"))
    }

    func testTheCatchAllHidesTheCardAndNothingElseDoes() async throws {
        // An older server's catch-all answers 404 {error: "Not found"}: the client reads that as no such route, so
        // optional("/peers") gives nil, and the card hides.
        let catchAll = try XCTUnwrap(refusal(404, #"{"error":"Not found"}"#) as? APIError)
        XCTAssertTrue(catchAll.routeMissing)
        let reader = PeerReader(data: PeerData(participating: false, reason: "off"))
        await reader.read { nil }
        XCTAssertTrue(reader.missing)
        // A 500, or no connection, never hides it.
        let other = PeerReader()
        let failed = refusal(500, #"{"error":"Something went wrong"}"#)
        await other.read { throw failed }
        XCTAssertFalse(other.missing)
        XCTAssertFalse((failed as? APIError)?.routeMissing ?? true)
        let offline = APIClient(base: URL(string: "http://localhost:8805")!).unreachable(URLError(.cannotConnectToHost))
        await other.read { throw offline }
        XCTAssertFalse(other.missing)
    }

    func testAnOlderAnswerNeverReplacesANewerOne() async throws {
        final class Gate { var release: CheckedContinuation<Void, Never>? }
        let reader = PeerReader()
        let gate = Gate()
        let first = Task { @MainActor in
            await reader.read {
                await withCheckedContinuation { gate.release = $0 }
                return PeerData(participating: false, reason: "off")
            }
        }
        while gate.release == nil { await Task.yield() }
        await reader.read { PeerData(participating: false, reason: "no_age") }
        gate.release?.resume()
        await first.value
        XCTAssertEqual(reader.data?.reason, "no_age", "the later read's answer stays")
    }

    func testItReadsAgainWhenTakingPartOrTheAgeChanges() {
        // These are saved before the load that follows (no new generation yet): it reads again.
        let now = AgeGroupPanel.readKey(generation: 4, peerComparison: false, age: nil)
        XCTAssertNotEqual(AgeGroupPanel.readKey(generation: 4, peerComparison: true, age: nil), now, "turned on")
        XCTAssertNotEqual(AgeGroupPanel.readKey(generation: 4, peerComparison: false, age: 35), now, "an age given")
        XCTAssertNotEqual(AgeGroupPanel.readKey(generation: 4, peerComparison: true, age: 35),
                          AgeGroupPanel.readKey(generation: 4, peerComparison: true, age: 36), "a birthday")
        XCTAssertNotEqual(AgeGroupPanel.readKey(generation: 5, peerComparison: false, age: nil), now, "after a load")
        XCTAssertEqual(AgeGroupPanel.readKey(generation: 4, peerComparison: false, age: nil), now, "nothing changed: no read")
    }

    // MARK: Where it shows

    func testOnlySignedInOnAServerThatNamesTheSwitch() throws {
        let withSwitch = try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"settings":{"peerComparison":false,"perspective":"portrait"}}"#.utf8))
        let older = try JSONDecoder().decode(ServerStatus.self, from: fixture("status"))
        XCTAssertNil(older.settings?.peerComparison, "the fixture is from a server before comparisons")
        XCTAssertTrue(AgeGroupPanel.shown(phase: .ready, status: withSwitch))
        XCTAssertFalse(AgeGroupPanel.shown(phase: .ready, status: older), "an older server: nothing")
        XCTAssertFalse(AgeGroupPanel.shown(phase: .signIn, status: withSwitch), "never behind the sign-in screen")
        XCTAssertFalse(AgeGroupPanel.shown(phase: .ready, status: nil))
    }

    // MARK: Look

    /// Each state draws, light and dark, at the default and the largest text size. With HOS_SNAPSHOTS set (xcodebuild's
    /// TEST_RUNNER_HOS_SNAPSHOTS), each is saved there as a PNG to look at; nothing is written otherwise.
    func testEachStateDraws() async throws {
        let ready = try JSONDecoder().decode(PeerData.self, from: fixture("peers-ready"))
        let demo = try JSONDecoder().decode(PeerData.self, from: fixture("peers-demo"))
        let states: [(String, Int?, PeerData?)] = [
            ("loading", 34, nil),
            ("no-age", nil, PeerData(participating: false, reason: "no_age")),
            ("under-age", 15, PeerData(participating: false, reason: "under_age")),
            ("no-accounts", 34, PeerData(participating: false, reason: "no_accounts")),
            ("no-readings", 34, PeerData(participating: true, ageBand: "30–39", window: ready.window)),
            ("gathering", 34, PeerData(participating: true, ageBand: "30–39", window: ready.window, metrics: ready.metrics.filter { $0.status != "ready" })),
            ("ready", 34, ready),
            ("demo", 34, demo),
        ]
        for (name, age, data) in states {
            let d = Dashboard(), draft = ProfileDraft()
            d.phase = .ready
            d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"settings":{"peerComparison":true,"age":\#(age.map(String.init) ?? "null")}}"#.utf8)))
            if let data { await draft.peers.read { data } }
            let settings = try XCTUnwrap(d.status?.settings)
            for scheme in [ColorScheme.light, .dark] {
                for size in [DynamicTypeSize.large, .accessibility5] {
                    let view = AgeGroupPanel(settings: settings, draft: draft) {}
                        .environment(d)
                        .padding(16)
                        .frame(width: 375)
                        .background(Palette.page)
                        .environment(\.colorScheme, scheme)
                        .dynamicTypeSize(size)
                    let image = try XCTUnwrap(Snapshot.render(view, scale: size == .large ? 3 : 1.5), name)
                    XCTAssertGreaterThan(image.size.height, 60, name)
                    Snapshot.save(image, "peers-\(name)-\(scheme == .dark ? "dark" : "light")\(size == .large ? "" : "-ax5")")
                }
            }
        }
    }
}

/// Drawing a view to look at it: ImageRenderer at the screen's scale, saved only where HOS_SNAPSHOTS names a folder.
@MainActor
enum Snapshot {
    static func render<V: View>(_ view: V, scale: CGFloat = 3) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.uiImage
    }

    static func save(_ image: UIImage, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["HOS_SNAPSHOTS"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
