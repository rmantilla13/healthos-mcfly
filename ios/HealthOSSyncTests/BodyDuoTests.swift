import SwiftUI
import XCTest
@testable import HealthOSSync

/// Body's three tabs at the iPhone Duo's sizes, from made-up readings: opened out sideways the 3D body, the day by the
/// hour, or the button to add a measurement sits still on the leading side and the rest scrolls on the trailing side.
@MainActor
final class BodyDuoTests: MadeUpCase {
    private func page(_ query: [String: String] = [:], settings: [String: Any] = [:]) throws -> some View {
        let d = try dashboard(settings)
        d.open(AppRoute(.body, query: query))
        return onPage(BodyScreen(), d)
    }

    func testExploreDraws() async throws { try await draw("body-explore") { try self.page() } }
    func testAPointsExplanationDraws() async throws { try await draw("body-about") { try self.page(["about": "hrv"]) } }
    func testActivityDraws() async throws { try await draw("body-activity") { try self.page(["tab": "activity"]) } }
    func testMeasurementsDraws() async throws { try await draw("body-measurements") { try self.page(["tab": "metabolism"]) } }
    func testExploreWithoutTheBodyDraws() async throws { try await draw("body-list", sizes: [.large]) { try self.page(settings: ["perspective": "stats"]) } }

    func testNothingTappableIsOnTheFold() async throws {
        for query in [[:], ["about": "hrv"], ["tab": "activity"], ["tab": "metabolism"]] { try await keepsOffTheFold { try self.page(query) } }
    }

    func testAFoldReadsNothingAgain() async throws {
        for query in [[:], ["tab": "activity"], ["tab": "metabolism"]] {
            MadeUp.asked = []
            try await readsNothingOnAFold(try page(query))
        }
    }
}
