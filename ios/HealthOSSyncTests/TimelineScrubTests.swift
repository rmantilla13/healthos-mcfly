import SwiftUI
import XCTest
@testable import HealthOSSync

/// Scrubbing a day on Home's timeline (Dashboard/TimelineScrub.swift): the web's src/charts/scrub.ts, and the words of
/// src/components/home/Timeline.tsx.
@MainActor
final class TimelineScrubTests: XCTestCase {
    private typealias S = TimelineScrub

    /// Readings to 9 AM: 100 steps an hour from 6 AM, a heart rate every hour but 7 AM.
    private func day(_ date: String = MadeUp.today, asOf: Int? = 9, total: DaySeries.Total? = nil) -> DayData {
        let steps = (0..<24).map { h in h >= 6 && h <= (asOf ?? -1) ? 100.0 : nil } as [Double?]
        let heart = (0..<24).map { h in h <= (asOf ?? -1) && h != 7 ? Double(50 + h) : nil } as [Double?]
        return DayData(date: date, today: MadeUp.today, asOf: asOf, metrics: [
            "steps": DaySeries(hours: steps, typical: (0..<24).map { Double($0 * 100) }, total: total),
            "heart_rate": DaySeries(hours: heart, typical: Array(repeating: 55, count: 24)),
        ])
    }

    private func event(_ kind: String, _ start: String, _ end: String, _ title: String = "Yoga") -> TimelineEvent {
        TimelineEvent(id: "\(kind)\(start)", kind: kind, title: title, start: start, end: end, detail: nil)
    }

    func testHowFarTheMarkerGoes() throws {
        XCTAssertEqual(S.scrubMax(isToday: false, nowMinute: 600, asOf: 9), 1440)
        XCTAssertEqual(S.scrubMax(isToday: true, nowMinute: 600, asOf: 9), 600)
        XCTAssertEqual(S.scrubMax(isToday: true, nowMinute: 300, asOf: 9), 540, "never short of the last hour with readings")
        let noon = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 16, hour: 12, minute: 5)))
        XCTAssertEqual(S.nowMinute(noon, day: "2026-10-16"), 725)
        XCTAssertEqual(S.nowMinute(noon, day: "2026-10-15"), 1440, "the phone's date has moved on")
    }

    func testAnEventsMinutes() {
        let night = event("sleep", "2026-10-15T23:10:00-05:00", "2026-10-16T06:28:00-05:00"), brief = event("mindful", "2026-10-16T12:00:00-05:00", "2026-10-16T12:05:00-05:00")
        XCTAssertEqual([S.span(night, date: MadeUp.today).from, S.span(night, date: MadeUp.today).to], [0, 388])
        XCTAssertEqual(S.span(night, date: "2026-10-15").to, 1440)
        XCTAssertEqual([S.span(brief, date: MadeUp.today).to, S.span(brief, date: MadeUp.today).drawnTo], [725, 732])
        XCTAssertEqual(S.events(at: 387, in: [night, brief], date: MadeUp.today).map(\.kind), ["sleep"])
        XCTAssertEqual(S.events(at: 388, in: [night, brief], date: MadeUp.today).map(\.kind), [])
        XCTAssertEqual(S.events(at: 726, in: [night, brief], date: MadeUp.today).map(\.kind), [], "over, though it's still drawn there")
    }

    func testTheHeartRateOfTheHourPicked() {
        XCTAssertEqual(S.heart(day(), minute: 600, live: true), .reading(hour: 9, average: 59, partial: true), "now is the latest reading")
        XCTAssertEqual(S.heart(day(), minute: 510, live: false), .reading(hour: 8, average: 58, partial: false))
        XCTAssertEqual(S.heart(day(), minute: 450, live: false), .missing(hour: 7))
        XCTAssertEqual(S.heart(day(), minute: 600, live: false), .pending)
        XCTAssertEqual(S.heart(day(asOf: nil), minute: 600, live: false), .empty)
        XCTAssertNil(S.heart(DayData(date: MadeUp.today, today: MadeUp.today, asOf: 9, metrics: [:]), minute: 0, live: true))
        XCTAssertEqual(S.Heart.reading(hour: 9, average: 59, partial: true).words(isToday: true), "average since \(DayMath.hourLabel(9))")
        XCTAssertEqual(S.Heart.reading(hour: 8, average: 58, partial: false).words(isToday: true), "average, \(DayMath.hourLabel(8)) to \(DayMath.hourLabel(9))")
    }

    func testTheTotalsByThen() {
        let today = day(), past = day("2026-10-15", asOf: 23)
        XCTAssertEqual(S.total(today.steps, today, minute: 600, live: true), .soFar(400))
        XCTAssertEqual(S.total(today.steps, today, minute: 545, live: false), .by(at: 9, value: 300, typical: 800), "whole hours, against the typical by then")
        XCTAssertEqual(S.total(today.steps, today, minute: 600, live: false), .soFar(400), "9 AM's hour may still be filling up")
        XCTAssertEqual(S.total(today.steps, today, minute: 30, live: false), .by(at: 0, value: 0, typical: nil))
        XCTAssertEqual(S.total(past.steps, past, minute: 1440, live: true), .by(at: 24, value: 1800, typical: 2300))
        XCTAssertEqual(S.total(DaySeries(hours: [], typical: []), today, minute: 600, live: true), .empty)
        XCTAssertNil(S.total(nil, today, minute: 600, live: true))
        XCTAssertEqual(S.Total.by(at: 24, value: 1800, typical: 2300).words(isToday: false), "in the whole day, usually \(Fmt.number(2300))")
        XCTAssertEqual(S.Total.by(at: 9, value: 300, typical: nil).words(isToday: true), "by \(DayMath.hourLabel(9))")
    }

    func testWhenTheHoursDontAddUp() {
        XCTAssertNil(S.stepNote(day(total: .init(value: 404, source: "apple"))), "rounding")
        XCTAssertEqual(S.stepNote(day(total: .init(value: 5200, source: "whoop"))), "Steps by the hour are from your iPhone or Apple Watch. WHOOP counted \(Fmt.number(5200)) for the day.")
        XCTAssertEqual(S.stepNote(day(total: .init(value: 5200, source: "apple"))), "The hours here add up to 400 steps. The day's count is \(Fmt.number(5200)).")
    }

    func testTheWordsAreTheWebs() throws {
        let web = try webFile("src/components/home/Timeline.tsx"), app = try webFile("ios/HealthOSSync/Dashboard/TimelineScrub.swift")
        for words in ["Timeline", "Back to now", "Back to the end", "Now", "End of the day", "Asleep", "Napping", "Nothing logged", "Heart rate", "Steps", "Active energy", "None", "Time of day",
                      "average since ", "average, ", "synced yet for this hour", "from ", "yet today", "that day", "so far today", "in the whole day", "by ", ", usually ",
                      "Steps by the hour are from your iPhone or Apple Watch. WHOOP counted ", "The hours here add up to ", " steps. The day's count is "] {
            XCTAssertTrue(web.contains(words), words)
            XCTAssertTrue(app.contains(words), words)
        }
    }
}

/// The timeline drawn on the iPhone Duo's two displays.
@MainActor
final class TimelineDuoTests: MadeUpCase {
    /// Now, and a past day shown because the one asked for has nothing.
    func testItDraws() async throws {
        let d = try dashboard()
        let timeline = Summary.Timeline(date: MadeUp.today, events: [
            TimelineEvent(id: "a", kind: "sleep", title: "Sleep", start: "2026-10-15T23:10:00-05:00", end: "2026-10-16T06:28:00-05:00", detail: "6h 50m"),
            TimelineEvent(id: "b", kind: "workout", title: "Morning run", start: "2026-10-16T07:05:00-05:00", end: "2026-10-16T07:50:00-05:00", detail: nil),
        ])
        for state in [DuoState.outer, .innerPortrait()] {
            for (dark, size) in [(false, DynamicTypeSize.large), (true, .large), (false, .accessibility5)] {
                try await DuoSnapshot.draw(onPage(ScrollView { TimelinePanel(timeline: timeline, day: MadeUp.today, today: MadeUp.today) { _ in }.padding(16) }, d), as: state, dark: dark, typeSize: size, name: "timeline")
            }
        }
        let host = try await host(onPage(ScrollView { TimelinePanel(timeline: timeline, day: "2026-10-17", today: "2026-10-17") { _ in }.padding(16) }, d), as: .outer)
        defer { host.close() }
        let labels = try await host.elements().compactMap(\.accessibilityLabel)
        XCTAssertTrue(labels.contains(Fmt.day(MadeUp.today, "EEEEMMMMd")), "\(labels)")
        XCTAssertTrue(labels.contains { $0.contains("End of the day") }, "\(labels)")
        XCTAssertFalse(labels.contains("Back to the end"), "nothing to go back from")
    }
}
