import SwiftUI
import XCTest
@testable import HealthOSSync

/// Sleep's two tabs at the iPhone Duo's sizes, from the demo's made-up nights: opened out sideways the tabs, the day or
/// range and the smaller figures sit still on the leading side, and the night (or the nights) scrolls on the trailing side.
@MainActor
final class SleepDuoTests: MadeUpCase {
    override func setUp() async throws {
        try await super.setUp()
        MadeUp.answers = ["/api/sleep/night": try Self.moved("sleep-night"), "/api/sleep": try Self.moved("sleep-timing"), "/api/patterns": try MadeUp.fixture("patterns"), "/api/trends": Self.trends]
    }

    /// The demo's nights, ten days earlier: the last one is `MadeUp.today`'s.
    private static func moved(_ name: String) throws -> Data {
        var text = String(decoding: try MadeUp.fixture(name), as: UTF8.self).replacingOccurrences(of: #""today": ?"2026-10-27""#, with: #""today":"2026-10-16""#, options: .regularExpression)
        for back in stride(from: 70, through: 0, by: -1) {
            let day = Day.add("2026-10-26", -back)
            text = text.replacingOccurrences(of: day, with: Day.add(day, -10))
        }
        return Data(text.utf8)
    }

    /// A month of each of Sleep's metrics, with its usual; the last night was short of deep sleep.
    private static let trends: Data = {
        let middle = ["sleep_hours": 7.2, "sleep_in_bed": 7.8, "sleep_performance": 86, "sleep_efficiency": 93, "sleep_consistency": 80, "sleep_awake": 0.55, "sleep_rem": 1.5, "sleep_light": 4.2, "sleep_deep": 1.8]
        let out = middle.mapValues { mid in
            (0..<30).map { i in ["date": Day.add(MadeUp.today, i - 29), "value": mid * (1 + 0.05 * sin(Double(i) * 1.7)), "low": mid * 0.93, "high": mid * 1.07] as [String: Any] }
        }
        return try! JSONSerialization.data(withJSONObject: out)
    }()

    private func page(_ tab: String? = nil, _ settings: [String: Any] = [:]) throws -> some View {
        let d = try dashboard(settings)
        d.open(AppRoute(.sleep, query: tab.map { ["tab": $0] } ?? [:]))
        return onPage(SleepScreen(), d)
    }

    func testANightDraws() async throws { try await draw("sleep-night") { try self.page() } }
    func testOverTimeDraws() async throws { try await draw("sleep-time") { try self.page("trends") } }

    func testNothingTappableIsOnTheFold() async throws {
        for tab in [nil, "trends"] { try await keepsOffTheFold { try self.page(tab) } }
    }

    func testAFoldReadsNothingAgain() async throws {
        for tab in [nil, "trends"] { try await readsNothingOnAFold(try page(tab)) }
    }

    /// No night ever, a night that hasn't come yet, everything hidden, and an answer that failed.
    func testWhatIsntThereIsSaid() async throws {
        func labels(_ name: String, _ tab: String? = nil, _ settings: [String: Any] = [:]) async throws -> [String] {
            let host = try await host(try page(tab, settings), as: .outer)
            defer { host.close() }
            DuoSnapshot.write(host.image(), name: name, state: .outer)
            return try await host.elements().compactMap(\.accessibilityLabel)
        }
        let none = Data(#"{"date":"2026-10-16","today":"2026-10-16","lastNight":null,"segments":[],"insights":[]}"#.utf8)
        MadeUp.answers["/api/sleep/night"] = none
        var said = try await labels("sleep-none")
        XCTAssertTrue(said.contains("No nights yet"), "\(said)")
        MadeUp.answers["/api/sleep/night"] = Data(#"{"date":"2026-10-16","today":"2026-10-16","lastNight":"2026-10-15","segments":[],"insights":[]}"#.utf8)
        said = try await labels("sleep-late")
        XCTAssertTrue(said.contains("Show the night to Oct 15"), "\(said)")
        MadeUp.answers["/api/sleep/night"] = try Self.moved("sleep-night")
        said = try await labels("sleep-hidden", nil, ["hiddenCards": Cards.all.filter { $0.page == .sleep }.map(\.id)])
        XCTAssertTrue(said.contains("Choose what Sleep shows"), "\(said)")
        MadeUp.answers["/api/sleep/night"] = nil
        said = try await labels("sleep-failed")
        XCTAssertTrue(said.contains { $0.hasPrefix("Couldn't load this night.") }, "\(said)")
        MadeUp.answers["/api/sleep/night"] = none
        MadeUp.answers["/api/sleep"] = Data(#"{"nights":[],"stats":null}"#.utf8)
        MadeUp.answers["/api/trends"] = Data("{}".utf8)
        said = try await labels("sleep-time-none", "trends")
        XCTAssertTrue(said.contains("No nights yet"), "\(said)")
    }
}
