import SwiftUI
import XCTest
@testable import HealthOSSync

/// One night on a clock, and many (Charts/NightChart.swift and BedToWakeChart.swift, the web's src/charts/Night.tsx).
@MainActor
final class NightChartTests: XCTestCase {
    private func heart(_ date: String, _ bpm: @escaping (Int) -> Double?) -> DayData {
        DayData(date: date, today: "2026-11-01", asOf: nil, metrics: ["heart_rate": DaySeries(hours: (0..<24).map(bpm), typical: Array(repeating: 55, count: 24))])
    }

    /// Two calendar days, and the night the clocks go back: 1 AM comes twice.
    func testTheHoursAreTheWearersOwn() {
        let days = [heart("2026-11-01") { Double(50 + $0) }, heart("2026-10-31") { _ in 60 }]
        let hours = NightHour.of(["2026-10-31T23:20:00-04:00", "2026-11-01T01:30:00-04:00", "2026-11-01T01:20:00-05:00", "2026-11-01T03:10:00-05:00"], days: days)
        XCTAssertEqual(hours.map(\.hour), [23, 0, 1, 1, 2, 3])
        XCTAssertEqual(hours.map(\.bpm), [60, 50, 51, 51, 52, 53])
        XCTAssertEqual(Set(zip(hours, hours.dropFirst()).map { $1.at - $0.at }), [3600])
        // Half an hour off the others' clocks, and still whole hours on the wearer's.
        XCTAssertEqual(NightHour.of(["2026-10-31T23:20:00+05:30", "2026-11-01T00:10:00+05:30"], days: []).map(\.hour), [23, 0])
        XCTAssertEqual(NightHour.of([], days: days), [])
    }

    func testTheEveningIsAtTheTop() throws {
        XCTAssertEqual(NightSpan.clock(330), Fmt.clockTime("23:30"))
        XCTAssertEqual(NightSpan.clock(430), Fmt.clockTime("01:10"))
        let nights = try sleepDecode(SleepTiming.self, "sleep-timing").nights
        let all = NightSpan.of(nights, slept: [Point(date: nights[0].date, value: 7.123)], days: 60)
        XCTAssertEqual(all.count, nights.count)
        XCTAssertEqual(all[0].bed, nights[0].bedMin)
        XCTAssertEqual(all[0].wake, nights[0].wakeMin + 360)
        XCTAssertEqual(all.prefix(2).map(\.hours), [7.123, nil], "the trend's hours, not the night's rounded ones")
        let weeks = NightSpan.of(nights, slept: [], days: 365)
        XCTAssertLessThan(weeks.count, 11)
        XCTAssertEqual(weeks.map(\.date), weeks.map { Point.weekStart($0.date) })
    }

    func testTheyDraw() throws {
        let night = try sleepDecode(SleepNightDetail.self, "sleep-night")
        let days = [heart("2026-10-26") { 48 + Double($0) }, heart("2026-10-25") { _ in 58 }]
        let plain = SleepNightDetail(date: night.date, today: night.today, segments: [.init(start: "2026-10-25T23:00:00-04:00", end: "2026-10-26T06:00:00-04:00", stage: "asleep")])
        let strap = SleepNightDetail(date: night.date, today: night.today, fellAsleep: "2026-10-25T22:40:00-04:00", wokeUp: "2026-10-26T06:20:00-04:00")
        let nights = NightSpan.of(try sleepDecode(SleepTiming.self, "sleep-timing").nights, slept: [], days: 60)
        for scheme in [ColorScheme.light, .dark] {
            let page = VStack(spacing: 32) {
                NightPanel(night: night, days: days, note: "Deeper sleep reaches lower")
                NightPanel(night: plain, days: [])
                NightPanel(night: strap, days: days)
                NightPanel(night: strap, days: [])
                BedToWakeChart(nights: nights, usual: (320, 750))
            }
            .padding(16).frame(width: 370).background(Palette.surface).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: page)
            renderer.scale = 2
            let shot = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
            shot.name = "night-chart-\(scheme)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
