import SwiftUI
import UIKit
import XCTest
@testable import HealthOSSync

/// The Cycle page and Blood records drawn at the iPhone Duo's sizes, light and dark, at the text's own size and AX3: with
/// nothing tappable on the fold, and nothing chosen or read again lost to one. With TEST_RUNNER_DUO_SHOTS set, each
/// drawing is written as a PNG. Everything shown is made up.
@MainActor
final class RecordsDuoTests: MadeUpCase {
    override func setUp() async throws {
        try await super.setUp()
        MadeUp.answers = [
            "/api/cycle": try MadeUp.fixture("cycle-v2"),
            "/api/labs": try MadeUp.fixture("labs"),
            "/api/labs/documents": Data(#"{"documents":[{"id":"d1","name":"Made-up results.pdf","mime":"application/pdf","size":1258291,"uploadedAt":1796000000000,"readAt":null}]}"#.utf8),
            "/api/labs/reader": Data(#"{"source":"shared","reason":null,"limit":20,"usedToday":3}"#.utf8),
        ]
    }

    private func cycle() throws -> some View { onPage(CycleScreen(), try dashboard(["cycleTracking": true])) }
    private func labs() throws -> some View { onPage(LabsScreen(), try dashboard()) }

    func testTheyDraw() async throws {
        try await draw("cycle", still: false) { try self.cycle() }
        try await draw("labs", still: false) { try self.labs() }
    }

    func testNothingTappableIsOnTheFold() async throws {
        try await keepsOffTheFold { try self.cycle() }
        try await keepsOffTheFold { try self.labs() }
    }

    func testAFoldReadsNothingAgain() async throws {
        try await readsNothingOnAFold(try cycle())
        try await readsNothingOnAFold(try labs())
    }

    /// The chart or table switch is at its panel's trailing edge, on a panel as wide as the open Duo too.
    func testTheChartSwitchIsAtItsPanelsEdge() async throws {
        let host = try await host(try cycle(), as: .innerLandscape())
        defer { host.close() }
        let elements = try await host.elements()
        let table = try XCTUnwrap(elements.first { $0.accessibilityLabel == "Table" })
// The calendar's panel, under it, ends at the same edge.
        let next = try XCTUnwrap(elements.first { $0.accessibilityLabel == "The month after" })
        XCTAssertEqual(table.accessibilityFrame.maxX, next.accessibilityFrame.maxX, accuracy: 20)
    }

    /// On the open Duo a press on a marker shows it beside the list, and it's still the one shown after folding and
    /// unfolding.
    func testTheChosenMarkerSurvivesAFold() async throws {
        let host = try await host(try labs(), as: .innerLandscape())
        defer { host.close() }
        let band = try XCTUnwrap(DuoFoldAssertions.band(.innerLandscape()))
        func beside() async throws -> [String] { try await host.elements().filter { $0.accessibilityFrame.minX > band.upperBound }.compactMap(\.accessibilityLabel) }
        let pressed = try await DuoAccessibility.whileOn { () async throws -> Bool in
            for _ in 0..<40 {
                var all: [NSObject] = []
                DuoAccessibility.walk(host.controller.view, into: &all)
                if let row = all.first(where: { $0.accessibilityLabel?.hasPrefix("LDL cholesterol, 118") == true && $0.accessibilityTraits.contains(.button) }) { return row.accessibilityActivate() }
                try await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
        XCTAssertTrue(pressed, "the row is there to press")
        try await host.settle()
        let first = try await beside()
        XCTAssertTrue(first.contains("LDL cholesterol"), "\(first)")
        for state: DuoState in [.outer, .innerLandscape()] { try await host.set(state) }
        let after = try await beside()
        XCTAssertTrue(after.contains("LDL cholesterol"), "\(after)")
    }
}
