import SwiftUI
import XCTest
@testable import HealthOSSync

/// A made-up server for the drawn tests, answering inside the app: readings from a formula, everything else from
/// Fixtures/ (the demo server's made-up day), and a 404 for the rest, as a server without that route gives. It logs what
/// it was asked for. Nothing leaves the test.
final class MadeUp: URLProtocol {
    nonisolated(unsafe) static var asked: [String] = []
    /// Answers by path ("/api/journal"), over the ones below.
    nonisolated(unsafe) static var answers: [String: Data] = [:]
    /// Metrics this person has never measured.
    nonisolated(unsafe) static var without: Set<String> = []

    static let today = "2026-10-16"

    /// The middle of each metric's usual range. Heart rate variability is a little below it on the last day.
    static let usual: [String: Double] = [
        "resting_hr": 52, "hrv_rmssd": 70, "spo2": 97, "sleep_hours": 7.5, "recovery": 65, "strain": 11, "resp_rate": 14.4, "steps": 9000,
        "active_energy": 520, "resting_energy": 1690, "exercise_min": 35, "hr_recovery": 26, "wrist_temp": 36, "weight": 80, "vo2max": 46, "body_fat": 18, "lean_mass": 65, "glucose": 5.4, "bp_sys": 118, "bp_dia": 76,
    ]

    static func trends(_ query: [String: String]) -> Data {
        let days = Int(query["days"] ?? "") ?? 30, last = query["date"] ?? today
        var out: [String: [[String: Any]]] = [:]
        for metric in (query["metrics"] ?? "").split(separator: ",").map(String.init) {
            guard let mid = usual[metric], !without.contains(metric) else { out[metric] = []; continue }
            out[metric] = (0..<days).map { i in
                var point: [String: Any] = ["date": Day.add(last, i - days + 1), "value": mid * (i == days - 1 && metric == "hrv_rmssd" ? 0.93 : 1 + 0.02 * sin(Double(i) * 1.7))]
                if query["usual"] == "1" { (point["low"], point["high"]) = (mid * 0.95, mid * 1.05) }
                return point
            }
        }
        return (try? JSONSerialization.data(withJSONObject: out)) ?? Data()
    }

    static func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: MadeUp.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try Data(contentsOf: url)
    }

    /// One of a fixture's fields, whole.
    static func part(_ key: String, of name: String) throws -> Data {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture(name)) as? [String: Any])
        return try JSONSerialization.data(withJSONObject: XCTUnwrap(json[key]))
    }

    /// A fixture with some of its fields changed.
    static func edited(_ name: String, _ change: (inout [String: Any]) -> Void) throws -> Data {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture(name)) as? [String: Any])
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    private static func answer(_ url: URL) -> Data? {
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        if let own = answers[url.path] { return own }
        switch url.path {
        case "/api/trends": return trends(query)
        case "/api/summary": return try? edited("summary") { if let date = query["date"] { $0["date"] = date } }
        case "/api/day": return try? fixture("day")
        case "/api/workouts": return try? fixture("workouts")
        case "/api/labs": return try? part("labs", of: "body")
        case "/api/body/entries": return Data(#"{"entries":[{"id":"e1","metric":"weight","value":80.4,"date":"2026-10-14","time":"07:30","method":"scale","note":"after a run"},{"id":"e2","metric":"body_fat","value":18.2,"date":"2026-10-02","method":"scan"}]}"#.utf8)
        case "/api/journal": return Data(#"{"today":"2026-10-16","entries":[]}"#.utf8)
        default: return nil
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.asked.append(url.path + (url.query.map { "?\($0)" } ?? ""))
        let found = Self.answer(url)
        guard let response = HTTPURLResponse(url: url, statusCode: found == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: found ?? Data(#"{"error":"Not found"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A test against `MadeUp`: the app's requests go to it, and what was there before comes back after.
@MainActor
class MadeUpCase: XCTestCase {
    private var savedServer: String?

    override func setUp() async throws {
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        Config.serverText = "https://health.example.test"
        (MadeUp.asked, MadeUp.answers, MadeUp.without) = ([], [:], [])
        APIClient.answering(with: [MadeUp.self])
    }

    override func tearDown() async throws {
        APIClient.answering(with: [])
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    /// Sam, signed in, on the fixtures' day, with these settings over the fixture's.
    func dashboard(_ settings: [String: Any] = [:], date: String? = nil) throws -> Dashboard {
        let d = Dashboard()
        d.authMode = "required"
        d.signedIn()
        let status = try MadeUp.edited("status") { json in
            json["settings"] = (json["settings"] as? [String: Any] ?? [:]).merging(["hiddenCards": [String](), "shownCards": [String]()]) { $1 }.merging(settings) { $1 }
        }
        d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: status))
        d.summary = try JSONDecoder().decode(Summary.self, from: MadeUp.edited("summary") { if let date { $0["date"] = date } })
        d.date = date
        return d
    }

    /// A page as the shell shows it, for DuoSnapshot and DuoHost.
    func onPage(_ view: some View, _ d: Dashboard) -> some View {
        view.frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.page).environment(d).environment(AppModel())
    }

    /// The page once it has had its answers and drawn them.
    func host(_ view: some View, as state: DuoState, dark: Bool = false, typeSize: DynamicTypeSize = .large) async throws -> DuoHost {
        let host = try await DuoHost(view, as: state, dark: dark, typeSize: typeSize)
        var asked = -1
        while asked != MadeUp.asked.count {
            asked = MadeUp.asked.count
            try await host.settle()
        }
        return host
    }

    /// Every Duo state, light and dark, at the default text size and AX3; pictures go to TEST_RUNNER_DUO_SHOTS. Opened
    /// out sideways only the trailing side scrolls, short of the accessibility sizes. `still`: whether the page has two sides.
    func draw(_ name: String, sizes: [DynamicTypeSize] = [.large, .accessibility3], still: Bool = true, _ view: () throws -> some View) async throws {
        for size in sizes { for state in DuoState.all + [.innerLandscape(foldActive: true)] { for dark in [false, true] {
            let host = try await host(try view(), as: state, dark: dark, typeSize: size)
            DuoSnapshot.write(host.image(), name: name, state: state, dark: dark, typeSize: size)
            if still, !size.isAccessibilitySize, case .innerLandscape = state {
                let leading = DuoScrollTests.verticalScrollViews(in: host.window).filter { $0.convert($0.bounds, to: nil).midX < host.window.bounds.midX }
                XCTAssertEqual(leading.count, 0, "\(name) \(state): the leading side fits, still")
            }
            host.close()
        } } }
    }

    /// Nothing tappable meets the fold, flat or active, at the default text size and AX3.
    func keepsOffTheFold(_ view: () throws -> some View) async throws {
        for state in DuoState.folded { for size: DynamicTypeSize in [.large, .accessibility3] {
            let host = try await host(try view(), as: state, typeSize: size)
            try await DuoFoldAssertions.assertNothingTappableOnTheFold(in: host)
            host.close()
        } }
    }

    /// A fold and back reads nothing again (P4, P14).
    func readsNothingOnAFold(_ view: some View) async throws {
        let host = try await host(view, as: .outer)
        defer { host.close() }
        let asked = MadeUp.asked.count
        XCTAssertGreaterThan(asked, 0)
        for state: DuoState in [.innerLandscape(), .innerPortrait(), .innerLandscape(bar: .leading), .outer] {
            try await host.set(state)
            XCTAssertEqual(MadeUp.asked.count, asked, "\(state): \(MadeUp.asked.suffix(3))")
        }
    }

    static func identifier(_ e: NSObject) -> String? {
        let get = NSSelectorFromString("accessibilityIdentifier")
        guard e.responds(to: get) else { return nil }
        return e.perform(get)?.takeUnretainedValue() as? String
    }
}

/// A file of the web app, next to the iPhone app in the repository.
func webFile(_ path: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
}
