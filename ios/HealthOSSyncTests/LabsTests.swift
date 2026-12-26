import PDFKit
import SwiftUI
import XCTest
@testable import HealthOSSync

/// Blood records: how a result is compared with the one before, the page's lists, what's typed and read before it's
/// saved, and a report made ready to keep. Every result here is the demo's or made up.
@MainActor
final class LabsTests: XCTestCase {
    static func data() throws -> LabsData {
        try JSONDecoder().decode(LabsData.self, from: Data(contentsOf: CycleTests.root.appendingPathComponent("ios/HealthOSSyncTests/Fixtures/labs.json")))
    }

    private func web(_ path: String) throws -> String { try String(contentsOf: CycleTests.root.appendingPathComponent(path), encoding: .utf8) }

    private func result(_ id: String, _ day: String, _ text: String, _ value: Double?, _ unit: String = "g/dL", qualifier: String? = nil, range: LabRange? = nil, status: LabStatus? = nil, panel: String = "") -> LabResult {
        LabResult(id: id, collected: day, biomarker: "x", name: "Made up", valueText: text, value: value, qualifier: qualifier, unit: unit, range: range, status: status, panel: panel)
    }

    private func marker(_ results: [LabResult], points: [Double]) -> LabMarker {
        let exact = results.filter { $0.value != nil && $0.qualifier == nil }
        return LabMarker(key: "x", name: "Made up", group: "Other", latest: results.last!, history: results,
                         points: zip(exact, points).map { .init(id: $0.id, date: $0.collected, value: $1) }, otherUnits: 0)
    }

    // MARK: Since the last test

    func testSinceTheLastTest() {
        func since(_ results: [LabResult], _ points: [Double]) -> String { LabWords.sinceLast(marker(results, points: points), today: "2026-12-26") }
        XCTAssertEqual(since([result("a", "2026-12-05", "5", 5)], [5]), "First test")
        XCTAssertEqual(since([result("a", "2026-06-05", "5.1", 5.1), result("b", "2026-12-05", "5.4", 5.4)], [5.1, 5.4]), "Up \(0.3.formatted()) since \(Fmt.day("2026-06-05", "MMMM"))", "no noise from subtracting")
        XCTAssertEqual(since([result("a", "2026-12-01", "14.0", 14), result("b", "2026-12-05", "13.5", 13.5)], [14, 13.5]), "Down \(0.5.formatted()) since \(Fmt.day("2026-12-01", "MMMd"))")
        XCTAssertEqual(since([result("a", "2025-06-05", "5", 5), result("b", "2026-12-05", "5.0", 5)], [5, 5]), "No change since \(Fmt.day("2025-06-05", "MMMMyyyy"))")
        // The same unit written another way is compared as it is, to all its decimals.
        XCTAssertEqual(since([result("a", "2026-06-05", "14.25", 14.25, "g/dl"), result("b", "2026-12-05", "14.5", 14.5, "g/dL")], [14.25, 14.5]), "Up \(0.25.formatted()) since \(Fmt.day("2026-06-05", "MMMM"))")
        // One converted from another unit has decimals no lab printed: as many as the latest has.
        XCTAssertEqual(since([result("a", "2026-06-05", "5.13", 5.13, "mmol/L"), result("b", "2026-12-05", "196", 196, "mg/dL")], [198.4, 196]), "Down 2 since \(Fmt.day("2026-06-05", "MMMM"))")
        // A limit or a word is never subtracted.
        XCTAssertEqual(since([result("a", "2026-06-05", "0.8", 0.8, "mg/L"), result("b", "2026-12-05", "<0.3", 0.3, "mg/L", qualifier: "<")], [0.8]), "Was 0.8 mg/L in \(Fmt.day("2026-06-05", "MMMM"))")
        XCTAssertEqual(since([result("a", "2026-12-02", "Negative", nil, ""), result("b", "2026-12-05", "Positive", nil, "")], []), "Was Negative on \(Fmt.day("2026-12-02", "MMMd"))")
    }

    /// The cases of the web's own test (test/labs.test.ts).
    func testDecimalsAsPrinted() {
        for (text, value, decimals) in [("5.0 H", 5.0, 1), ("<0.5", 0.5, 1), ("1,250", 1250, 0), ("5,4", 5.4, 1), ("250,000.25", 250_000.25, 2), (".5", 0.5, 1), ("-2.0", -2, 1), ("42", 42, 0), ("2,350", 2.35, 3)] {
            XCTAssertEqual(LabWords.decimals(text, value), decimals, text)
        }
    }

    func testUnitsThatMeanTheSame() throws {
        for (a, b) in [("g/dl", "g/dL"), ("µg/dL", "mcg/dl"), ("K/uL", "x10E3/uL"), ("10^9/L", "10*3/uL"), ("10(3)/uL", "Thou/uL"), ("uIU/mL", "mIU/L"), ("ng/L", "pg/mL"), ("IU/L", "U/L"), ("mL/min/1.73m²", "mL/min/1.73 m^2"), ("mL/min/1.73", "mL/min/1.73m2")] {
            XCTAssertEqual(LabWords.unitKey(a), LabWords.unitKey(b), "\(a) and \(b)")
        }
        XCTAssertNotEqual(LabWords.unitKey("mg/dL"), LabWords.unitKey("mmol/L"))
        XCTAssertNotEqual(LabWords.unitKey("mEq/L"), LabWords.unitKey("mmol/L"), "that depends on the marker")
    }

    // MARK: The page's lists

    func testTheDemoPage() throws {
        let data = try Self.data()
        XCTAssertEqual(data.finding, "1 of 11 markers is outside its range")
        XCTAssertEqual(data.oneTest, "\(LabWords.date("2026-12-05")) at Demo Lab")
        XCTAssertEqual(data.groups(data.markers).map(\.latest.panel), ["Inflammation", "Lipid panel", "Metabolic", "Thyroid", "Vitamins and iron"])
        XCTAssertEqual(data.tests.map(\.results), [11, 11])
        XCTAssertEqual(data.out.map(\.key), ["ldl"])
        let crp = try XCTUnwrap(data.markers.first { $0.key == "hs_crp" })
        XCTAssertEqual(crp.latest.qualifier, "<", "a result that is itself a limit")
        XCTAssertEqual(LabWords.undrawn(crp), ["One result is printed with < or >, so it has no exact value to draw."])
        let ldl = try XCTUnwrap(data.markers.first { $0.key == "ldl" })
        XCTAssertTrue(LabMarkerRow.said(ldl, today: data.today).hasPrefix("LDL cholesterol, 118 mg/dL, Above range, range 0-99, "), LabMarkerRow.said(ldl, today: data.today))
    }

    // MARK: Rows

    func testWhatsSentAndWhatsMissing() throws {
        let today = "2026-12-26"
        var one = LabCollection.blank(today: today)
        XCTAssertThrowsError(try LabCollection.toSend(one, today: today)) { XCTAssertEqual($0.localizedDescription, "Add at least one result.") }
        one[0].rows[1].name = "LDL"
        XCTAssertThrowsError(try LabCollection.toSend(one, today: today)) { XCTAssertEqual($0.localizedDescription, "Add both a marker and a result in row 2.") }
        one[0].rows[1].valueText = "101"
        one[0].lab = "Made-up Lab"
        XCTAssertEqual(try LabCollection.toSend(one, today: today).map(\.body), [["name": "LDL", "valueText": "101", "unit": "", "refText": "", "panel": "", "collected": today, "lab": "Made-up Lab"]])
        XCTAssertEqual(LabCollection.filled(one), 1)
        one[0].collected = "2026-12-27"
        XCTAssertThrowsError(try LabCollection.toSend(one, today: today)) { XCTAssertEqual($0.localizedDescription, "The collection date can't be in the future.") }

        // Read from a report: a group for each date and lab, a missing date left to fill in.
        func draft(_ day: String?, _ name: String, _ lab: String?, dropped: Bool? = nil) -> LabDraft { LabDraft(collected: day, name: name, valueText: "1", lab: lab, dateDropped: dropped) }
        var read = LabCollection.toCheck([draft("2026-12-01", "A", "One"), draft("2026-12-01", "B", nil), draft(nil, "C", nil), draft(nil, "D", nil, dropped: true), draft("2026-11-01", "E", "One"), draft("2026-11-01", "F", "Two")])
        XCTAssertEqual(read.map { "\($0.collected)|\($0.lab)|\($0.dateDropped == true)|\($0.rows.map(\.name).joined())" },
                       ["2026-12-01|One|false|AB", "||false|C", "||true|D", "2026-11-01|One|false|E", "2026-11-01|Two|false|F"])
        XCTAssertThrowsError(try LabCollection.toSend(read, today: today)) { XCTAssertEqual($0.localizedDescription, "Add the date the sample was collected for the undated results.") }
        read[1].collected = "2026-10-01"
        read[2].collected = "2026-10-02"
        read[4].rows[0].unit = String(repeating: "x", count: 31)
        let sent = try LabCollection.toSend(read, today: today)
        XCTAssertEqual(LabCollection.said(APIError.server(400, "results[5].unit: at most 30 characters"), sent), "Check the unit in row 1 for \(LabWords.date("2026-11-01")) from Two: at most 30 characters.")
        XCTAssertEqual(LabCollection.said(APIError.server(400, "Something else"), sent), "Something else")
    }

    func testCorrectingASavedResult() throws {
        let typical = result("a", "2026-12-05", "5.4", 5.4, range: LabRange(low: 4, high: 6, text: "4–6", kind: "typical"), status: .within)
        XCTAssertEqual(LabCollection(typical).rows[0].refText, "", "a typical range isn't on their report")
        let printed = result("a", "2026-12-05", "5.4", 5.4, range: LabRange(low: 4, high: 6, text: "4.0-6.0"), status: .within)
        XCTAssertEqual(LabCollection(printed).rows[0].refText, "4.0-6.0")
        var cleared = LabCollection(printed)
        cleared.rows[0].valueText = " "
        XCTAssertThrowsError(try LabCollection.toSend([cleared], today: "2026-12-26", correcting: true)) { XCTAssertEqual($0.localizedDescription, "Add both a marker and a result.") }
    }

    func testAMarkersNameAsItsTyped() throws {
        XCTAssertNil(LabCatalogue.hint(" ", panel: ""))
        XCTAssertEqual(LabCatalogue.hint("Ferritin", panel: ""), "A marker healthOS knows")
        XCTAssertEqual(LabCatalogue.hint("Vitamin D, 25-Hydroxy", panel: ""), "Read as Vitamin D (25-OH)")
        XCTAssertEqual(LabCatalogue.hint("Glucose, Serum", panel: ""), "Read as Glucose")
        XCTAssertEqual(LabCatalogue.hint("Glucose", panel: "Urinalysis"), "Kept as printed, as a urine result")
        XCTAssertEqual(LabCatalogue.hint("Free testosterone", panel: ""), "Kept as printed", "never a partial match")
        // The whole list is the web's.
        let labs = try web("shared/labs.ts").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        XCTAssertEqual(labs.matches(of: /key: '\w+', name: '/).count, LabCatalogue.all.count)
        for m in LabCatalogue.all {
            XCTAssertTrue(labs.contains("key: '\(m.key)', name: '\(m.name)'") , m.name)
            for s in m.synonyms { XCTAssertTrue(labs.contains("'\(s)'"), s) }
        }
    }

    // MARK: Reports

    func testAReportMadeReady() throws {
        let pdf = Data("%PDF-1.7 made up".utf8)
        XCTAssertEqual(try LabFile.prepare(pdf, name: "Made up.pdf"), LabFile(data: pdf, mime: "application/pdf", name: "Made up.pdf"))
        XCTAssertThrowsError(try LabFile.prepare(pdf + Data(count: LabFile.most), name: "Big.pdf")) { XCTAssertEqual($0.localizedDescription, LabFile.pdfTooLarge) }
        XCTAssertThrowsError(try LabFile.prepare(Data("hello".utf8), name: "a.txt")) { XCTAssertEqual($0.localizedDescription, LabFile.notAReport) }
        XCTAssertThrowsError(try LabFile.prepare(Data("hello".utf8), name: "a.heic")) { XCTAssertEqual($0.localizedDescription, LabFile.cantOpen) }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 60), format: format).image { UIColor.white.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 60)) }
        let png = try XCTUnwrap(small.pngData())
        XCTAssertEqual(try LabFile.prepare(png, name: "Screenshot.png"), LabFile(data: png, mime: "image/png", name: "Screenshot.png"), "a small picture isn't encoded again")
        XCTAssertEqual(try LabFile.prepare(small).mime, "image/jpeg")
        XCTAssertEqual(LabFile.jpegName("Page 1.HEIC"), "Page 1.jpg")
        XCTAssertEqual(LabFile.jpegName("Page 1.jpeg"), "Page 1.jpeg")
        // A photo that says where it was taken is drawn again, without that.
        let located = NSMutableData()
        let out = try XCTUnwrap(CGImageDestinationCreateWithData(located, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(out, try XCTUnwrap(small.cgImage), [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(out))
        let kept = try LabFile.prepare(located as Data, name: "Photo.jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(kept.data as CFData, nil))
        XCTAssertNil((CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary])

        XCTAssertEqual(LabReportView.pages(png)?.pageCount, 1, "a photo opens as one page")
        XCTAssertNil(LabReportView.pages(Data("hello".utf8)))
        XCTAssertEqual(LabFile.said(APIError.server(413, "")), "That file is too large to send. Try a smaller photo or a screenshot.")
        XCTAssertEqual(LabFile.said(APIError.server(409, "You've already uploaded this report.")), "You've already uploaded this report.")
    }

    func testWhenReportsCantBeReadHere() throws {
        var reader = Loaded<LabReader?>()
        XCTAssertNil(LabReading.unavailable(reader), "not known yet")
        reader.data = .some(try JSONDecoder().decode(LabReader.self, from: Data(#"{"source":null,"reason":"off","limit":0,"usedToday":0}"#.utf8)))
        XCTAssertEqual(LabReading.unavailable(reader), LabReading.turnedOff)
        reader.data = .some(nil)
        XCTAssertEqual(LabReading.unavailable(reader), ServerWords.labReadingNotHere, "an older server")
        reader.data = .some(try JSONDecoder().decode(LabReader.self, from: Data(#"{"source":"shared","reason":null,"limit":20,"usedToday":3}"#.utf8)))
        XCTAssertNil(LabReading.unavailable(reader))
    }

    // MARK: Words and privacy

    func testTheWordsAreTheWebs() throws {
        let web = try ["src/pages/Labs.tsx", "src/components/labs/AddResults.tsx", "src/labsUpload.ts", "src/components/LabRange.tsx", "src/ui/ui.tsx"].map(web).joined()
        for line in [LabFile.pdfTooLarge, LabFile.notAReport, LabFile.cantOpen, LabFile.photoTooLarge, LabReading.turnedOff, ServerWords.labReadingNotHere,
                     "Type them in, or add the report. Each one shows on the range your lab printed, with how it changes from test to test.",
                     "The reports you add are kept here. Only you can open them.", "These are demo results. Add your own and they take their place.",
                     "Each result is compared with the range printed on its own report, or with a typical adult range when the report had none. The small lines on a range are earlier results.",
                     "The range shown is the latest one. Earlier reports printed others, listed below.", "One result so far. A chart shows here once there are two to compare.",
                     "Type each result as it's printed on your report, with the range printed beside it. Leave a row empty to skip it.",
                     "A PDF, or a photo or screenshot of the results. It's kept in your account, and only you can open it.", "Your report is kept in Lab reports.",
                     "only if you ask. The original stays here in Lab reports.", "It runs on your own Claude key, so it doesn't use the shared daily questions.",
                     "You check every row before anything is saved.", "It can't be undone. Results you saved from it stay.", "Claude is reading your report. This can take up to a minute.",
                     "They haven't been saved. The report stays in Lab reports, but reading it again counts as a new read.", "No results could be read from that file.",
                     "The date read from the report doesn't look right. Check it and add it.", "The report didn't show when these were collected. Add the date before saving."] {
            XCTAssertTrue(web.contains(line), line)
        }
    }

    /// No result or report is logged, kept on the phone, copied, or put in a notification or a widget.
    func testResultsAreNeverLoggedOrKept() throws {
        let folder = CycleTests.root.appendingPathComponent("ios/HealthOSSync/Labs")
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["print(", "NSLog", "Logger", "os_log", "UserDefaults", "AppStorage", "SceneStorage", "FileManager", ".write(to", "UNUserNotification", "UNMutable", "WidgetCenter", "UIPasteboard", "ShareLink", "NSUserActivity"] {
                XCTAssertFalse(text.contains(word), "\(word) in \(file.lastPathComponent)")
            }
        }
    }
}
