import SwiftUI
import XCTest
@testable import HealthOSSync

/// Body's rules on their own: the entry form's numbers and what it sends, the measurements' words, the parts of the body
/// shown and in what order, links to its tabs, and workouts' sources, against the web's Body.tsx and Measurements.tsx.
@MainActor
final class BodyTests: MadeUpCase {
    private func point(_ date: String, _ value: Double) -> Point { Point(date: date, value: value) }

    // MARK: The entry form

    func testATypedValueTakesACommaAndRefusesWords() {
        XCTAssertEqual(BodyMath.value("72,4"), 72.4)
        XCTAssertEqual(BodyMath.value(" 81.0 "), 81)
        XCTAssertNil(BodyMath.value("abc"))
        XCTAssertNil(BodyMath.value("  "))
        XCTAssertNil(BodyMath.value("1,2,3"))
    }

    func testTheRangeAndHintFollowTheUnit() {
        XCTAssertEqual(BodyMetric.weight.range(unit: "kg").low, 20)
        XCTAssertEqual(BodyMetric.weight.range(unit: "lb").low, 45, "20 kg is 44.09 lb, up to whole pounds")
        XCTAssertEqual(BodyMetric.weight.range(unit: "lb").high, 881, "400 kg is 881.8 lb, down")
        XCTAssertEqual(BodyMetric.bodyFat.unit(.imperial), "%")
        XCTAssertEqual(BodyMetric.leanMass.unit(.imperial), "lb")
        XCTAssertEqual(BodyMetric.weight.unit(.metric), "kg")
    }

    func testTheEntryBodySendsTheUnitTypedAndLeavesOutWhatIsEmpty() throws {
        let body = BodyMath.entryBody(metric: .weight, value: 176.4, unit: "lb", date: "2026-10-21", time: nil, method: nil, note: "  ")
        XCTAssertEqual(body["metric"] as? String, "weight")
        XCTAssertEqual(body["unit"] as? String, "lb", "imperial sends lb; the server stores kg")
        XCTAssertEqual(body["value"] as? Double, 176.4)
        XCTAssertTrue(body["time"] is NSNull)
        XCTAssertNil(body["method"])
        XCTAssertNil(body["note"])
        let full = BodyMath.entryBody(metric: .bodyFat, value: 18, unit: "%", date: "2026-10-21", time: "07:30", method: .scan, note: " after run ")
        XCTAssertEqual(full["time"] as? String, "07:30")
        XCTAssertEqual(full["method"] as? String, "scan")
        XCTAssertEqual(full["note"] as? String, "after run")
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: full))
    }

    // MARK: Measurements

    func testAMeasurementSaysWhatItIsNowAndHowItChanged() throws {
        let kg = { (v: Double) in "\(Fmt.number(v, 1)) kg" }
        let note = { (p: [Point], last: Point?) in BodyMeasurementsPage.note(p, last: last, format: kg) }
        let start = point("2026-09-21", 80), end = point("2026-10-21", 79.2)
        XCTAssertEqual(note([start, end], end), "79.2 kg on \(Fmt.day(end.date)), 0.8 lower than on \(Fmt.day(start.date))")
        XCTAssertEqual(note([end, point("2026-10-22", 80)], nil), "80.0 kg on \(Fmt.day("2026-10-22")), 0.8 higher than on \(Fmt.day(end.date))")
        XCTAssertEqual(note([start, point("2026-10-21", 80.02)], nil), "80.0 kg on \(Fmt.day(end.date)), about the same as on \(Fmt.day(start.date))")
        XCTAssertEqual(note([end], end), "79.2 kg on \(Fmt.day(end.date))")
        XCTAssertEqual(note([], start), "Last measured on \(Fmt.day(start.date)): 80.0 kg", "none in the range")
        XCTAssertNil(note([], nil))
    }

    func testEntriesDecodeEachOnTheirOwn() throws {
        let entries = try JSONDecoder().decode(BodyEntries.self, from: Data("""
        {"entries":[{"id":"a","metric":"weight","value":80.1,"date":"2026-10-21"},
                    {"id":"b","metric":"weight","value":"bad","date":"2026-10-20"},
                    {"id":"c","metric":"body_fat","value":18,"date":"2026-10-19","time":"07:30","method":"scan","note":"gym"}]}
        """.utf8)).entries
        XCTAssertEqual(entries.map(\.id), ["a", "c"], "one entry the app can't read leaves out only itself")
        XCTAssertEqual(entries[0].method, "other")
        XCTAssertEqual(BodyEntryList.note(entries[0]), Fmt.day("2026-10-21"))
        XCTAssertEqual(BodyEntryList.note(entries[1]), "\(Fmt.day("2026-10-19")), \(Fmt.clockTime("07:30")), from a scan. gym")
    }

    func testTheWordsAreTheWebs() throws {
        let web = try webFile("src/pages/Measurements.tsx"), app = try webFile("ios/HealthOSSync/Body/BodyMeasurements.swift")
        for words in ["Add a measurement", "Added by you", "Delete this measurement?", "Delete measurement", "about the same as", "Last measured on", "a scale", "a scan", "your records"] {
            XCTAssertTrue(web.contains(words), words)
            XCTAssertTrue(app.contains(words), words)
        }
    }

    // MARK: The parts of the body

    /// The web's places in its order, each hidden by the same choice.
    func testThePlacesAreTheWebs() throws {
        let body = try webFile("src/pages/Body.tsx")
        let rows = body[(body.range(of: "= [\n  { id: 'sleep_hours'")!.lowerBound)...].prefix(1200).components(separatedBy: "\n").filter { $0.hasPrefix("  { id: '") }
        XCTAssertEqual(rows.count, BodyPart.places.count)
        for (row, place) in zip(rows, BodyPart.places) {
            XCTAssertTrue(row.contains("id: '\(place.id)'"), row)
            XCTAssertEqual(row.contains("card: "), place.card != nil, row)
            if let card = place.card { XCTAssertTrue(row.contains("card: '\(card)'"), row) }
        }
    }

    func testAPartSaysItsReadingOrWhyThereIsNone() throws {
        let trends = try JSONDecoder().decode(Trends.self, from: MadeUp.trends(["metrics": Reading.metrics(Signal.all).joined(separator: ","), "days": "90", "usual": "1"]))
        let parts = { (labs: Loaded<LabsData>, hidden: String?) in BodyPart.all(trends, labs: labs, shown: { $0 != hidden }, today: MadeUp.today, units: .metric) }
        let none = parts(Loaded(), nil)
        XCTAssertEqual(none.map(\.id), BodyPart.places.map(\.id))
        XCTAssertEqual(none.first { $0.id == "blood_tests" }?.value, "Loading…")
        XCTAssertEqual(none.filter { !$0.outside.isEmpty }.map(\.id), ["hrv"], "marked only outside the usual")
        XCTAssertFalse(parts(Loaded(), "body.hrv").contains { $0.id == "hrv" })
    }

    // MARK: Tabs

    func testLinksToItsTabs() {
        XCTAssertEqual(BodyTab.of([:]), .explore)
        XCTAssertEqual(BodyTab.of(["tab": "nope"]), .explore)
        XCTAssertEqual(BodyTab.of(["tab": "metabolism"]), .metabolism)
        XCTAssertEqual(BodyTab.of(["tab": "strain"]), .activity)
        for moved in ["recovery", "cardiovascular", "temperature"] { XCTAssertNil(BodyTab.of(["tab": moved]), "on Vitals now") }
    }

    func testTheTabsAreTheWebs() throws {
        let body = try webFile("src/pages/Body.tsx")
        for tab in BodyTab.allCases { XCTAssertTrue(body.contains("{ id: '\(tab.rawValue)', label: '\(tab.label)' }"), tab.label) }
    }

    /// Past a week the bars are whole weeks, so the first isn't cut short.
    func testTheBarsStartOnAWholeWeek() {
        XCTAssertEqual(BodyActivity.since(7, today: "2026-10-16"), "2026-10-10")
        XCTAssertEqual(BodyActivity.since(30, today: "2026-10-16"), "2026-09-14", "a Monday")
    }

    // MARK: Workouts

    /// Each source in WorkoutCard.tsx's words.
    func testWorkoutsNameTheirSource() throws {
        XCTAssertEqual(BodyWorkoutMath.from("noop"), "From NOOP")
        XCTAssertEqual(BodyWorkoutMath.from("apple+noop"), "From Apple Health and NOOP")
        XCTAssertEqual(BodyWorkoutMath.from("fitbit"), "From Fitbit")
        let card = try webFile("src/components/body/WorkoutCard.tsx")
        XCTAssertTrue(card.contains("noop: 'NOOP'"))
        XCTAssertTrue(card.contains("'apple+noop': 'Apple Health and NOOP'"))
    }

    /// Health's effort score, after strain; none for a workout without one.
    func testAWorkoutListsItsEffort() throws {
        let json = #"""
        [{"id":"hk-1","source":"apple","sport":"Running","start":"2026-10-30T07:00:00-04:00","end":"2026-10-30T07:35:00-04:00",
          "date":"2026-10-30","duration_min":35,"energy_kcal":380,"distance_m":6100,"avg_hr":151,"max_hr":172,"strain":9.4,"effort":7},
         {"id":"hk-2","source":"apple","sport":"Yoga","start":"2026-10-28T18:00:00-04:00","end":"2026-10-28T18:40:00-04:00",
          "date":"2026-10-28","duration_min":40,"energy_kcal":120,"distance_m":null,"avg_hr":98,"max_hr":115,"strain":null}]
        """#
        let list = try JSONDecoder().decode([Workout].self, from: Data(json.utf8))
        let run = BodyWorkoutSheet.stats(list[0], units: .metric)
        XCTAssertEqual(run.suffix(2).map(\.name), ["Strain", "Effort"])
        XCTAssertEqual(run.last?.value, "7")
        XCTAssertEqual(run.last?.unit, "of 10")
        XCTAssertFalse(BodyWorkoutSheet.stats(list[1], units: .metric).contains { $0.name == "Effort" }, "a server before effort, or none rated")
    }

    /// The Activity tab reads the same metrics as the web's.
    func testActivityReadsWhatTheWebDoes() throws {
        let web = try webFile("src/pages/Activity.tsx"), app = try webFile("ios/HealthOSSync/Body/BodyActivity.swift")
        let metrics = ["steps", "active_energy", "resting_energy", "exercise_min", "strain", "hr_recovery"]
        XCTAssertTrue(web.contains("/trends?metrics=\(metrics.joined(separator: ","))&days="))
        XCTAssertTrue(app.contains(".trends(\(metrics), days: reach"))
        for words in ["Resting energy", "Heart rate recovery", "How far it drops in the minute after a workout"] {
            XCTAssertTrue(web.contains(words), words)
            XCTAssertTrue(app.contains(words), words)
        }
    }
}
