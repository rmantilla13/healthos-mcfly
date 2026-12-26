import SwiftUI
import XCTest
@testable import HealthOSSync

/// The year as a calendar (Charts/YearChart.swift, the web's src/charts/Year.tsx).
@MainActor
final class YearChartTests: XCTestCase {
    private let bpm: (Double) -> String = { "\(Fmt.number($0)) bpm" }

    func testDaysThatReadTheSameHaveTheSameShadeAndTheKeyNamesItsEnds() throws {
        let values = [50.4, 49.6, 52, 54, 56, 58, 59.6, 60.4]
        let shades = YearShades(values.enumerated().map { Point(date: Day.add("2026-01-01", $0), value: $1) }, format: bpm)
        XCTAssertEqual(shades.steps.map(\.written), ["50 bpm", "52 bpm", "54 bpm", "56 bpm", "58 bpm", "60 bpm"], "49.6 and 50.4 read the same")
        XCTAssertEqual(shades.steps.map(\.shade), [0, 1, 2, 2, 3, 4])
        let key = try XCTUnwrap(shades.key)
        XCTAssertEqual([key.low, key.high], ["50 bpm", "60 bpm"])
        XCTAssertNil(YearShades([Point(date: "2026-01-01", value: 50)], format: bpm).key, "one shade needs no key")
        XCTAssertNil(YearShades([], format: bpm).key)
    }

    func testOneOddDayDoesntFlattenTheRestAndTheUsualCounts() {
        // 100 days between 50 and 59, and one of 200.
        let days = (0..<100).map { Point(date: Day.add("2026-01-01", $0), value: Double(50 + $0 % 10)) } + [Point(date: "2026-04-11", value: 200)]
        XCTAssertEqual(Set(YearShades(days, format: bpm).steps.map(\.shade)).count, 5)
        // A steady reading inside a wide usual stays in the middle shades.
        let steady = (0..<30).map { Point(date: Day.add("2026-01-01", $0), value: Double(54 + $0 % 2), low: 45, high: 65) }
        XCTAssertEqual(Set(YearShades(steady, format: bpm).steps.map(\.shade)), [2])
    }

    func testItDraws() throws {
        // A made-up year with a gap and a few days outside the usual.
        let points = (0..<365).filter { !(200...215).contains($0) }.map { i in
            Point(date: Day.add("2025-10-27", i), value: 54 + 4 * sin(Double(i) / 20) + Double(i * 7 % 5) - 2 + (i % 71 == 0 ? 12 : 0), low: 49, high: 60)
        }
        for scheme in [ColorScheme.light, .dark] {
            let page = YearChart(points: points, from: "2025-10-27", to: "2026-10-26", format: bpm, label: "Resting heart rate, year")
                .padding(16).frame(width: 370).background(Palette.surface).environment(\.colorScheme, scheme)
            try attach(page, "year-chart-\(scheme)")
        }
    }

    /// Hosted, because a renderer leaves out what's in a scroll view.
    private func attach(_ view: some View, _ name: String) throws {
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 370, height: 260))
        window.overrideUserInterfaceStyle = name.hasSuffix("dark") ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let shot = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) })
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
