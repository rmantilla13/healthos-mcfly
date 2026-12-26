import SwiftUI
import UIKit
import XCTest
@testable import HealthOSSync

/// The Cycle page and Blood records drawn at the iPhone Duo's sizes, light and dark, at the text's own size and AX3: with
/// nothing tappable on the fold, and nothing chosen or read again lost to one. With TEST_RUNNER_DUO_SHOTS set, each
/// drawing is written as a PNG. Everything shown is made up.
@MainActor
final class RecordsDuoTests: XCTestCase {
    private static let states: [DuoState] = [.outer, .innerPortrait(), .innerLandscape(), .innerLandscape(foldActive: true), .innerSplit(bar: .trailing)]

    private func dashboard() throws -> Dashboard {
        let d = Dashboard()
        d.authMode = "required"
        d.signedIn()
        d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"hosted":false,"settings":{"cycleTracking":true},"user":{"id":"made-up","role":"member"}}"#.utf8)))
        d.phase = .ready
        return d
    }

    private func cycle(_ data: CycleData) throws -> some View {
        CycleScreen().environment(try dashboard()).environment(\.cycleCalls, .init(read: { data }, write: { _, _ in }, whose: { { true } }, saved: {}))
    }

    private final class Count { var labs = 0 }

    private func labs(_ count: Count = Count(), reader: String = #"{"source":"shared","reason":null,"limit":20,"usedToday":3}"#) throws -> some View {
        let data = try LabsTests.data(), answer = try JSONDecoder().decode(LabReader.self, from: Data(reader.utf8))
        let report = LabDocument(id: "d1", name: "Made-up results.pdf", mime: "application/pdf", size: 1_258_291, uploadedAt: 1_796_000_000_000, readAt: nil)
        return LabsScreen().environment(try dashboard()).environment(\.labsReads, LabsReads(labs: { _ in count.labs += 1; return data }, documents: { _ in [report] }, reader: { _ in answer }))
    }

    func testCycleDrawsInEveryState() async throws {
        let data = try CycleTests.fixture()
        for state in Self.states {
            for dark in [false, true] { try await DuoSnapshot.draw(try cycle(data), as: state, dark: dark, name: "cycle") }
            try await DuoSnapshot.draw(try cycle(data), as: state, typeSize: .accessibility3, name: "cycle")
        }
        for state in DuoState.folded {
            for size: DynamicTypeSize in [.large, .accessibility3] { try await DuoFoldAssertions.assertNothingTappableOnTheFold(try cycle(data), state: state, typeSize: size) }
        }
    }

    func testBloodRecordsDrawInEveryState() async throws {
        for state in Self.states {
            for dark in [false, true] { try await DuoSnapshot.draw(try labs(), as: state, dark: dark, name: "labs") }
            try await DuoSnapshot.draw(try labs(), as: state, typeSize: .accessibility3, name: "labs")
        }
        for state in DuoState.folded {
            for size: DynamicTypeSize in [.large, .accessibility3] { try await DuoFoldAssertions.assertNothingTappableOnTheFold(try labs(), state: state, typeSize: size) }
        }
    }

    /// On the open Duo a press on a marker shows it beside the list, and it's still the one shown after folding and
    /// unfolding, with nothing read again.
    func testTheChosenMarkerSurvivesAFold() async throws {
        let count = Count()
        let host = try await DuoHost(try labs(count), as: .innerLandscape())
        defer { host.close() }
        try await until(host) { count.labs == 1 }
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
        XCTAssertEqual(count.labs, 1)
    }

    private func until(_ host: DuoHost, _ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done())
        try await host.settle()
    }
}
