import SwiftUI
import XCTest
@testable import HealthOSSync

/// The day by the hour (Charts/DayChart.swift): the web's src/charts/day.ts, and the chart drawn from the demo's day.
@MainActor
final class DayChartTests: XCTestCase {
    private let hours: [Double?] = [nil, 10, nil, 20, 5] + Array(repeating: nil, count: 19)

    func testTheHoursMaths() {
        XCTAssertEqual(DayMath.through(date: "2026-10-26", today: "2026-10-27", asOf: 9), 23, "a past day is whole")
        XCTAssertEqual(DayMath.through(date: "2026-10-27", today: "2026-10-27", asOf: 9), 9)
        XCTAssertNil(DayMath.through(date: "2026-10-27", today: "2026-10-27", asOf: nil))
        XCTAssertEqual(DayMath.cumulative(Array(hours.prefix(6)), through: 4), [0, 10, 10, 30, 35, nil])
        XCTAssertEqual(DayMath.cumulative([1, 2], through: nil), [nil, nil])
        XCTAssertEqual(DayMath.lastReading(hours, through: 23), 4)
        XCTAssertEqual(DayMath.lastReading(hours, through: 2), 1)
        XCTAssertNil(DayMath.lastReading(hours, through: 0))
        XCTAssertNil(DayMath.lastReading(hours, through: nil))
        XCTAssertEqual(DayMath.extent(hours, nil, [3]), 3...20)
        XCTAssertNil(DayMath.extent([nil], nil))
        XCTAssertEqual(DayMath.runs(Array(hours.prefix(6))), [[1], [3, 4]], "a gap isn't drawn through")
        XCTAssertEqual(DayMath.hourLabel(24), DayMath.hourLabel(0), "24 is the midnight that ends the day")
        XCTAssertEqual(DayMath.hourSpan(14), "\(DayMath.hourLabel(14))–\(DayMath.hourLabel(15))")
    }

    func testItDraws() throws {
        let day = try sleepDecode(DayData.self, "day")
        let steps = try XCTUnwrap(day.steps), heart = try XCTUnwrap(day.heartRate)
        let through = DayMath.through(date: day.date, today: day.today, asOf: day.asOf)
        for scheme in [ColorScheme.light, .dark] {
            let page = VStack(spacing: 24) {
                DayChart(kind: .running, series: steps, through: through, format: { "\(Fmt.number($0)) steps" }, tick: { v, _ in Fmt.compact(v) }, goal: (10_000, "Goal 10K"), label: "Steps")
                DayChart(kind: .hourly, series: heart, through: through, format: { "\(Fmt.number($0)) bpm" }, tick: { v, _ in Fmt.number(v) }, label: "Heart rate")
                DayChart(kind: .hourly, series: DaySeries(hours: [], typical: []), through: nil, format: { "\($0)" }, height: 60, label: "Nothing")
            }
            .padding(16).frame(width: 370).background(Palette.surface).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: page)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            let shot = XCTAttachment(image: image)
            shot.name = "day-chart-\(scheme)"
            shot.lifetime = .keepAlways
            add(shot)
            if let folder = ProcessInfo.processInfo.environment["DUO_SHOTS"] {
                try? image.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("day-chart-\(scheme).png"))
            }
        }
    }
}
