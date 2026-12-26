import SwiftUI
import XCTest
@testable import HealthOSSync

/// Home at the iPhone Duo's sizes, from made-up readings: on the open Duo sideways the day, its sentence and the body sit
/// still on the leading side of the fold and the rest scrolls on the trailing side; elsewhere it's one column.
@MainActor
final class HomeDuoTests: MadeUpCase {
    private static let everything: [String: Any] = ["shownCards": ["home.load", "home.activity", "home.timeline", "home.week", "home.insights"]]

    private func page(_ settings: [String: Any] = everything, _ d: Dashboard? = nil) throws -> some View {
        let d = try d ?? dashboard(settings)
        return onPage(TodayContent(summary: try XCTUnwrap(d.summary)), d)
    }

    func testHomeDrawsInEveryState() async throws { try await draw("home") { try self.page() } }

    func testJustTheStatisticsDraws() async throws {
        try await draw("home-stats", sizes: [.large]) { try self.page(Self.everything.merging(["perspective": "stats"]) { $1 }) }
    }

    func testNothingTappableIsOnTheFold() async throws {
        for state in DuoState.folded {
            for size: DynamicTypeSize in [.large, .accessibility3] {
                try await DuoFoldAssertions.assertNothingTappableOnTheFold(try page(), state: state, typeSize: size)
            }
        }
    }

    /// At ordinary text sizes the leading side fits, so it never scrolls.
    func testTheLeadingSideSitsStill() async throws {
        for bar: HorizontalEdge in [.trailing, .leading] {
            DuoStillPaneLog.scrolled = 0
            let host = try await DuoHost(try page(), as: .innerLandscape(bar: bar))
            try await host.settle()
            host.close()
            XCTAssertEqual(DuoStillPaneLog.scrolled, 0, "bar \(bar)")
        }
    }

    /// A fold reads nothing again, and what's open stays open (P4, P14).
    func testAFoldKeepsThePageAsItWas() async throws {
        let host = try await DuoHost(try page(), as: .outer)
        defer { host.close() }
        try await host.settle()
        let asked = MadeUp.asked.count
        XCTAssertGreaterThan(asked, 0)
        for state: DuoState in [.innerLandscape(), .innerPortrait(), .innerLandscape(bar: .leading), .outer] {
            try await host.set(state)
            try await host.settle()
            XCTAssertEqual(MadeUp.asked.count, asked, "\(state): \(MadeUp.asked.suffix(3))")
        }
    }
}
