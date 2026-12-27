import XCTest
@testable import HealthOSSync

/// The one rule for "outside your usual" and its words (shared/usual.ts), and what's measured (src/signals.ts).
final class UsualTests: XCTestCase {
    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path)
        return try XCTUnwrap(try? String(contentsOf: url, encoding: .utf8), "\(path) isn't next to the app")
    }

    private func point(_ value: Double, _ low: Double? = 50, _ high: Double? = 60, date: String = "2026-03-10") -> Point {
        var p = Point(date: date, value: value)
        (p.low, p.high) = (low, high)
        return p
    }

    func testWhereAReadingSits() {
        XCTAssertNil(Against(point(55, nil, nil)))
        XCTAssertEqual(Against(point(55)), .within)
        XCTAssertEqual(Against(point(60)), .within)
        XCTAssertEqual(Against(point(61)), .above)
        XCTAssertEqual(Against(point(49)), .below)
        XCTAssertEqual(Against(point(66)), .wellAbove)
        XCTAssertEqual(Against(point(44)), .wellBelow)
        // Written the same as the edge of the range, it counts as inside.
        XCTAssertEqual(Against(point(60.4)) { Fmt.number($0) }, .within)
        XCTAssertEqual(Against(point(60.6)) { Fmt.number($0) }, .above)
    }

    func testTheWordsAreTheWebs() throws {
        let source = try web("shared/usual.ts")
        for a in Against.allCases { XCTAssertTrue(source.contains("\(a.rawValue): '\(a.words)'"), a.rawValue) }
        XCTAssertTrue(source.contains("'\(Usual.none)'"))
    }

    func testTheRange() {
        let whole: (Double) -> String = { Fmt.number($0) }
        XCTAssertEqual(Usual.text(point(55), format: whole), "50 to 60")
        XCTAssertEqual(Usual.text(point(55, 50.1, 50.2), format: whole), "50")
        XCTAssertEqual(Usual.text(point(55, nil, nil), format: whole), "")
    }

    func testTypedAmounts() {
        for (text, value) in [("1.5", 1.5), ("1,5", 1.5), ("1,200", 1200), ("1,200.5", 1200.5), ("12,50", 12.5), (" 7 ", 7), ("", 0)] { XCTAssertEqual(Fmt.typed(text), value, text) }
        for text in ["two", "1,2,3", "0x10", "inf", "1.200,5"] { XCTAssertNil(Fmt.typed(text), text) }
    }

    func testSignalsAreTheWebsListInItsOrder() throws {
        let source = try web("src/signals.ts")
        let list = try XCTUnwrap(source.range(of: "export const SIGNALS: Signal[] = [\n"))
        let lines = source[list.upperBound...].prefix(upTo: try XCTUnwrap(source.range(of: "\n];", range: list.upperBound..<source.endIndex)).lowerBound).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, Signal.all.count)
        for (line, s) in zip(lines, Signal.all) {
            func has(_ part: String) { XCTAssertTrue(line.contains(part), "\(s.id): \(part) in \(line)") }
            has("id: '\(s.id)'")
            has("name: '\(s.name)'")
            has("inline: '\(s.inline)'")
            has("metrics: [\(s.metrics.map { "'\($0)'" }.joined(separator: ", "))]")
            XCTAssertEqual(line.contains(" spot: '\(s.spot?.rawValue ?? "")'"), s.spot != nil, s.id)
            XCTAssertEqual(line.contains("from: [\(s.from.map { "'\($0.rawValue)'" }.joined(separator: ", "))]"), !s.from.isEmpty, s.id)
            has("unit: '\(s.unit)'")
            XCTAssertEqual(line.contains("total: true"), s.total, s.id)
            XCTAssertEqual(line.contains("plain: true"), s.plain, s.id)
            XCTAssertEqual(line.contains("card: '\(s.card ?? "")'"), s.card != nil, s.id)
            if let sheet = s.sheet { has("sheet: '\(sheet.rawValue)'") }
        }
    }

    func testAReadingIsTheNewestOfItsMetrics() throws {
        let trends: Trends = ["hrv_rmssd": [point(70, date: "2026-03-08")], "hrv_sdnn": [point(40, date: "2026-03-09")], "steps": [point(900, date: "2026-03-10")], "weight": [point(80, date: "2026-03-10")]]
        let all = Reading.from(trends, day: "2026-03-10", today: "2026-03-10", units: .metric)
        let hrv = try XCTUnwrap(all.first { $0.signal.id == "hrv" })
        XCTAssertEqual(hrv.metric, "hrv_sdnn")
        XCTAssertEqual(hrv.age, 1)
        XCTAssertEqual(hrv.tone, .quiet, "one from an earlier day isn't marked")
        let steps = try XCTUnwrap(all.first { $0.signal.id == "steps" })
        XCTAssertTrue(steps.soFar)
        XCTAssertNil(steps.at, "a day that isn't over is never compared")
        XCTAssertNil(try XCTUnwrap(all.first { $0.signal.id == "body_composition" }).at, "weight is never held against a usual")
    }
}
