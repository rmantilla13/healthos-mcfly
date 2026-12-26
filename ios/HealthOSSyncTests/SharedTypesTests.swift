import SwiftUI
import XCTest
@testable import HealthOSSync

/// The pieces more than one page builds with can be made from another file: if one goes back to private, this file
/// stops compiling. Plus the one change that came with opening them up, the workout sources' names.
@MainActor
final class SharedTypesTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try XCTUnwrap(try? Data(contentsOf: url), "missing fixture \(name).json")
    }

    func testWorkoutSourcesInTheWebsWords() {
        XCTAssertEqual(WorkoutListRow.sourceName("apple"), "Apple Health")
        XCTAssertEqual(WorkoutListRow.sourceName("whoop"), "WHOOP")
        XCTAssertEqual(WorkoutListRow.sourceName("apple+whoop"), "Apple Health and WHOOP")
        XCTAssertEqual(WorkoutListRow.sourceName("fitbit"), "Fitbit", "not the id")
        XCTAssertEqual(WorkoutListRow.sourceName("garmin"), "garmin", "one this app doesn't know shows as sent")
    }
}
