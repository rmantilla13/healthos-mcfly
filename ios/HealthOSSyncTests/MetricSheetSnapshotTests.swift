import SwiftUI
import XCTest
@testable import HealthOSSync

/// Pictures of the metric sheet's states, drawn from the local demo server's answers (Fixtures/metric-*.json), for
/// comparing with the web's sheet by eye: each is attached to the test's result.
@MainActor
final class MetricSheetSnapshotTests: XCTestCase {
    private func fixture(_ name: String) throws -> MetricSheetData {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(MetricSheetData.self, from: try Data(contentsOf: url))
    }

    /// The sheet as the shell shows it, as tall as its content, light and dark at the usual text size and light at the
    /// largest.
    private func draw(_ key: MetricKey, _ sheet: MetricSheetData?, trends: Trends? = nil, range: MetricRange? = nil, note: String? = nil, error: String? = nil, _ name: String) async throws {
        let content = MetricSheetContent(key: key, range: range ?? sheet?.range ?? key.info.initial, day: .constant(nil), sheet: sheet, shown: sheet, trends: trends, note: note, error: error)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for (dark, size) in [(false, DynamicTypeSize.large), (true, .large), (false, .accessibility5)] {
            let measured = UIHostingController(rootView: VStack(alignment: .leading, spacing: 20) { content }.frame(width: 370).environment(\.dynamicTypeSize, size))
                .sizeThatFits(in: CGSize(width: 370, height: 20_000))
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 402, height: min(measured.height + (size == .large ? 140 : 320), 5000))
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            window.rootViewController = UIHostingController(rootView: SheetScaffold(title: key.name, onClose: {}) { content }.background(Palette.surface).environment(\.dynamicTypeSize, size))
            window.makeKeyAndVisible()
            // Fonts, charts and the first layout pass.
            try await Task.sleep(for: .milliseconds(900))
            let shot = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) })
            window.isHidden = true
            shot.name = "\(name)-\(dark ? "dark" : "light")\(size == .large ? "" : "-AX5")"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// The month's days with a made-up usual around each, the last one outside it.
    func testAMonth() async throws {
        let s = try fixture("metric-hrv-month")
        try await draw(.hrv, s, trends: ["hrv_rmssd": s.points.map { Point(date: $0.date, value: $0.value, low: 60, high: 72) }], "month")
    }

    func testAWeekOfBars() async throws { try await draw(.steps, try fixture("metric-steps-week"), "week") }

    func testAYear() async throws {
        let s = try fixture("metric-sleep-year")
        try await draw(.sleepHours, s, "year-of-weeks")
        let days = (0..<365).map { Point(date: Day.add(s.from, $0), value: 7.2 + sin(Double($0) / 15) * 0.7, low: 6.6, high: 7.9) }
        try await draw(.sleepHours, s, trends: ["sleep_hours": days], "year")
    }

    func testADay() async throws { try await draw(.heartRate, try fixture("metric-heart-rate-day"), "day") }

    func testNothingToShow() async throws {
        try await draw(.leanMass, MetricSheetData(key: .leanMass, range: .month, headline: MetricFigure(label: "Average", value: nil, unit: "kg"), everMeasured: false), "never")
        try await draw(.restingHr, nil, error: "Can't reach localhost.", "failed")
        try await draw(.vo2max, MetricSheetFallback.windowSheet(.vo2max, range: .month, metric: "vo2max", points: [], to: "2026-10-26", today: "2026-10-26", units: .metric, goal: nil), "empty")
    }

    /// One made-up reading 50 days back: it moved to the year, and says so.
    func testAnEmptyMonthMovedToTheYear() async throws {
        let year = MetricSheetFallback.windowSheet(.vo2max, range: .year, metric: "vo2max", points: [Point(date: "2026-09-06", value: 42.5)],
                                                   to: "2026-10-26", today: "2026-10-26", units: .metric, goal: nil)
        try await draw(.vo2max, year, note: MetricSheetData.widenedNote(from: .month, to: .year), "widened")
    }
}
