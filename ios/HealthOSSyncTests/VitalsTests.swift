import SwiftUI
import XCTest
@testable import HealthOSSync

/// Vitals' choices and words against the web's src/pages/Vitals.tsx, from made-up readings.
@MainActor
final class VitalsTests: MadeUpCase {
    func testTheReadingsAreTheWebs() throws {
        XCTAssertEqual(VitalsLane.daily.map(\.name), ["Sleep", "Resting heart rate", "Heart rate variability", "Breathing rate", "Blood oxygen"] + Signal.temperatures.map(\.name) + ["Recovery"])
        XCTAssertTrue(VitalsLane.daily.allSatisfy { !$0.total })
        let vitals = try webFile("src/pages/Vitals.tsx")
        for id in ["vo2max", "glucose", "body_composition"] {
            XCTAssertTrue(vitals.contains("'\(id)'"))
            XCTAssertTrue(VitalsLane.others.contains { $0.id == id })
        }
        for (signal, card) in VitalsLane.cards { XCTAssertTrue(vitals.contains("\(signal): '\(card)'"), card) }
        XCTAssertEqual(VitalsLane.cards.count, vitals.components(separatedBy: ": 'body.").count - 1)
    }

    func testTheWordsAreTheWebs() throws {
        let vitals = try webFile("src/pages/Vitals.tsx")
        let screen = try webFile("ios/HealthOSSync/Vitals/VitalsScreen.swift")
        for words in ["No readings in this range", "Sleep, heart and breathing readings from a watch or a strap show here, day by day. If yours are older, choose a longer range.",
                      "Connect a device", "Also recorded", "So far today", "Nothing yet today", "all of this range", "your vitals", "your other readings", "Pick a day to see it in every chart", "Day by day"] {
            XCTAssertTrue(vitals.contains(words), words)
            XCTAssertTrue(screen.contains(words), words)
        }
    }

    /// A temperature is charted in the units it's read in, its usual range with it.
    func testALaneIsInThePersonsUnits() throws {
        let point = Point(date: MadeUp.today, value: 36, low: 35, high: 37)
        let reading = try XCTUnwrap(Reading.from(["wrist_temp": [point]], signals: VitalsLane.daily, day: MadeUp.today, today: MadeUp.today, units: .imperial).first)
        let lane = VitalsLane(reading, units: .imperial, from: "2026-10-01")
        XCTAssertEqual(lane.points.first?.value ?? 0, 96.8, accuracy: 0.001)
        XCTAssertEqual(lane.points.first?.low ?? 0, 95, accuracy: 0.001)
        XCTAssertTrue(VitalsLane(reading, units: .metric, from: "2026-10-17").points.isEmpty, "outside the range")
    }

    /// A reading hidden on Body isn't on Vitals either, and the page says a part is hidden.
    func testAReadingHiddenOnBodyIsHiddenHere() async throws {
        for hidden in [[], ["body.hrv"]] {
            let d = try dashboard(["hiddenCards": hidden])
            let host = try await host(onPage(VitalsScreen(), d), as: .outer)
            let words = try await host.elements().compactMap(\.accessibilityLabel)
            XCTAssertEqual(words.contains { $0.hasPrefix("Heart rate variability") }, hidden.isEmpty, "\(words.prefix(20))")
            host.close()
        }
    }
}
