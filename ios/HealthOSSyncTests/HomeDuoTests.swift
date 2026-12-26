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

    func testNothingTappableIsOnTheFold() async throws { try await keepsOffTheFold { try self.page() } }

    func testAFoldReadsNothingAgain() async throws { try await readsNothingOnAFold(try page()) }
}
