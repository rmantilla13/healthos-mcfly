import SwiftUI
import XCTest
@testable import HealthOSSync

/// Vitals at the iPhone Duo's sizes, from made-up readings: opened out sideways the range and what else is recorded sit
/// still on the leading side, and the charts scroll on the trailing side.
@MainActor
final class VitalsDuoTests: MadeUpCase {
    private func page() throws -> some View { onPage(VitalsScreen(), try dashboard()) }

    func testVitalsDraws() async throws { try await draw("vitals") { try self.page() } }
    func testNothingTappableIsOnTheFold() async throws { try await keepsOffTheFold { try self.page() } }
    func testAFoldReadsNothingAgain() async throws { try await readsNothingOnAFold(try page()) }
}
