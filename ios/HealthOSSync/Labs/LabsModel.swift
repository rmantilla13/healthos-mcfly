import SwiftUI

// Blood results (shared/labs.ts, GET /api/labs), their words (src/components/LabRange.tsx) and their calls, for the Blood
// records page and Body's blood tests. Nothing here judges a result: a status only says where a number sits on a range.

/// Where a result sits against its range. Never a verdict: "below the range", not "low" or "bad".
enum LabStatus: String, Codable {
    case below, within, above
}

/// The range a result is read against (LabRange): the lab's own printed one, or, only when the report printed none, a
/// typical adult range from the catalogue, always labelled as such.
struct LabRange: Codable, Equatable {
    let low: Double?
    let high: Double?
    let text: String
    /// "lab" | "typical"
    let kind: String
    let note: String?
    /// Only for a printed range with more than one band ("Male: 13.0-17.0 Female: 12.0-15.0"): nil when there's one
    /// band, `.some(nil)` when none could be picked, else "female" or "male", picked by the sex in the profile.
    let band: String??

    var typical: Bool { kind == "typical" }

    private enum CodingKeys: String, CodingKey { case low, high, text, kind, note, band }

    init(low: Double?, high: Double?, text: String, kind: String = "lab", note: String? = nil, band: String?? = nil) {
        self.low = low
        self.high = high
        self.text = text
        self.kind = kind
        self.note = note
        self.band = band
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        low = try? c.decodeIfPresent(Double.self, forKey: .low)
        high = try? c.decodeIfPresent(Double.self, forKey: .high)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "lab"
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        band = c.contains(.band) ? .some(try? c.decode(String.self, forKey: .band)) : nil
    }
}

/// One stored result, as printed, with where it sits against its own range (LabResult).
struct LabResult: Codable, Identifiable, Equatable {
    let id: String
    /// The day the sample was collected (YYYY-MM-DD).
    let collected: String
    /// A catalogue key, or "other:<slug>".
    let biomarker: String
    /// The marker's name as printed.
    let name: String
    /// The result as printed: "5.4", "<0.5", "Negative".
    let valueText: String
    let value: Double?
    /// "<" or ">": the true value is somewhere below or above `value`.
    let qualifier: String?
    let unit: String
    @Lossy var range: LabRange?
    @Lossy var status: LabStatus?
    let lab: String
    let panel: String
    /// "manual", "report" or "demo".
    let source: String

    private enum CodingKeys: String, CodingKey {
        case id, collected, biomarker, name, valueText, value, qualifier, unit, range, status, lab, panel, source
    }

    init(id: String = "r", collected: String = "", biomarker: String = "", name: String = "", valueText: String, value: Double?,
         qualifier: String? = nil, unit: String = "", range: LabRange?, status: LabStatus?, lab: String = "", panel: String = "",
         source: String = "manual") {
        self.id = id
        self.collected = collected
        self.biomarker = biomarker
        self.name = name
        self.valueText = valueText
        self.value = value
        self.qualifier = qualifier
        self.unit = unit
        _range = Lossy(wrappedValue: range)
        _status = Lossy(wrappedValue: status)
        self.lab = lab
        self.panel = panel
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        collected = try c.decode(String.self, forKey: .collected)
        biomarker = (try? c.decode(String.self, forKey: .biomarker)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        valueText = (try? c.decode(String.self, forKey: .valueText)) ?? ""
        value = try? c.decodeIfPresent(Double.self, forKey: .value)
        qualifier = try? c.decodeIfPresent(String.self, forKey: .qualifier)
        unit = (try? c.decode(String.self, forKey: .unit)) ?? ""
        _range = (try? c.decode(Lossy<LabRange>.self, forKey: .range)) ?? Lossy(wrappedValue: nil)
        _status = (try? c.decode(Lossy<LabStatus>.self, forKey: .status)) ?? Lossy(wrappedValue: nil)
        lab = (try? c.decode(String.self, forKey: .lab)) ?? ""
        panel = (try? c.decode(String.self, forKey: .panel)) ?? ""
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
    }
}

/// One biomarker: its latest result, every result oldest first, and the exact values that can be drawn together
/// (LabMarker).
struct LabMarker: Codable, Identifiable, Equatable {
    struct Point: Codable, Equatable {
        let id: String
        let date: String
        let value: Double
    }

    let key: String
    let name: String
    let group: String
    let latest: LabResult
    @LossyArray var history: [LabResult]
    /// Exact values in the latest result's unit, oldest first.
    @LossyArray var points: [Point]
    /// Results in a unit that can't be put on the same scale as the latest one.
    @Lossy var otherUnits: Int?

    var id: String { key }
}

/// One collection: the results from one day, one lab and one panel (LabPanel).
struct LabPanel: Codable, Equatable {
    let collected: String
    let lab: String
    let panel: String
    @LossyArray var results: [LabResult]
}

/// GET /api/labs (LabsData): every marker and every collection, newest first. A marker or panel that can't be read is
/// left out, not the whole answer.
struct LabsData: Codable, Equatable {
    let today: String
    /// The demo results are showing (a local demo database, before any results of your own).
    @Lossy var demo: Bool?
    @Lossy var count: Int?
    @LossyArray var markers: [LabMarker]
    @LossyArray var panels: [LabPanel]
}

/// An original lab report, kept in the person's account (LabDocument): what it is, not what's in it.
struct LabDocument: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let mime: String
    let size: Int
    let uploadedAt: Double
    /// When its results were read, if ever.
    var readAt: Double?

    var icon: String { mime == "application/pdf" ? "doc.text" : "photo" }

    /// "PDF, 1.2 MB, added Dec 3, 2026, results read Dec 4, 2026"
    var about: String {
        let type = ["application/pdf": "PDF", "image/jpeg": "JPEG", "image/png": "PNG", "image/webp": "WebP"][mime]
        let kb = Double(size) / 1024
        let weight = kb < 1024 ? "\(max(1, Int(kb.rounded()))) KB" : "\(Fmt.number(kb / 1024, 1)) MB"
        func day(_ ms: Double) -> String { LabWords.date(Day.of(Date(timeIntervalSince1970: ms / 1000))) }
        return [type, weight, "added \(day(uploadedAt))", readAt.map { "results read \(day($0))" }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A row Claude read from a report: a draft to check (LabDraft). No `collected` when the report showed no date, or, with
/// `dateDropped`, when the one read couldn't be used.
struct LabDraft: Codable, Equatable {
    var collected: String?
    let name: String
    let valueText: String
    var unit: String?
    var refText: String?
    var lab: String?
    var panel: String?
    var dateDropped: Bool?
}

struct LabExtract: Decodable, Equatable {
    @LossyArray var rows: [LabDraft]
    var note: String?
}

extension APIClient {
    private struct Documents: Decodable { @LossyArray var documents: [LabDocument] }
    private struct Saved: Decodable { let document: LabDocument }
    private struct Added: Decodable { let added: Int }

    /// GET /api/labs. It's older than this branch, so every server with accounts has it.
    func labs() async throws -> LabsData { try await get("/labs") }

    func labDocuments() async throws -> [LabDocument] { (try await get("/labs/documents") as Documents).documents }

    /// A kept report itself, held in memory only.
    func labDocument(_ id: String) async throws -> Data { try await request("/labs/documents/\(id)", timeout: 120) }

    /// Keeps a report, as its own bytes. Reading it is a separate request, made only when the person asks.
    func keepReport(_ file: LabFile) async throws -> LabDocument {
        // Headers carry Latin-1 only: the name goes URI-encoded, and the server decodes it.
        let name = file.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "Lab%20report"
        let data = try await request("/labs/documents", method: "POST", body: file.data, contentType: file.mime, headers: ["X-Filename": name], timeout: 180)
        return try JSONDecoder().decode(Saved.self, from: data).document
    }

    func deleteReport(_ id: String) async throws { _ = try await request("/labs/documents/\(id)", method: "DELETE", body: Data("{}".utf8)) }

    /// Claude reads a kept report: a draft for the person to check, nothing saved.
    func readReport(_ id: String) async throws -> LabExtract {
        let data = try await request("/labs/extract", query: [URLQueryItem(name: "document", value: id)], method: "POST", body: Data("{}".utf8), timeout: 180)
        return try JSONDecoder().decode(LabExtract.self, from: data)
    }

    func addLabs(_ rows: [[String: String]], source: String) async throws -> Int {
        (try await sendJSON("POST", "/labs", ["results": rows, "source": source]) as Added).added
    }

    func changeLab(_ id: String, _ row: [String: String]) async throws {
        _ = try await request("/labs/\(id)", method: "PATCH", body: try JSONSerialization.data(withJSONObject: row))
    }

    func deleteLab(_ id: String) async throws { _ = try await request("/labs/\(id)", method: "DELETE", body: Data("{}".utf8)) }
}

extension Dashboard {
    /// Every blood result (Blood records, Body's blood tests).
    func labs() async throws -> LabsData { try await fetch { try await $0.labs() } }
}

/// The web's words for a result against its range (shared/labs.ts). The words carry the meaning; colour and the bar
/// only repeat it.
enum LabWords {
    static let statusWords: [LabStatus: String] = [.below: "Below range", .within: "Within range", .above: "Above range"]

    /// The status in words. A typical range says so, so it's never mistaken for the lab's own (statusLabel).
    static func statusLabel(_ r: LabResult) -> String {
        if let status = r.status {
            let where_ = [LabStatus.below: "Below", .within: "Within", .above: "Above"][status] ?? ""
            return "\(where_) \(r.range?.typical == true ? "typical range" : "range")"
        }
        guard let range = r.range else { return "No range printed" }
        if r.value == nil { return "Compare with range" }
        // A printed range with no numbers in it ("See note"), not several bands.
        if range.low == nil, range.high == nil, range.band == nil { return "Compare with range" }
        return "Can’t be placed"
    }

    /// Why there's no status, or which range a status is against when it isn't simply the printed one (statusHint).
    static func statusHint(_ r: LabResult) -> String? {
        let range = r.range
        if r.status != nil, let range, range.typical {
            return "The report printed no range, so this uses a typical adult range\(range.note.map { " (\($0))" } ?? "")."
        }
        if r.status != nil, let band = range?.band ?? nil {
            return "The report printed more than one range. This uses the one for \(band == "female" ? "women" : "men"), from the sex in your profile."
        }
        if r.status != nil { return nil }
        guard let range else { return "The report printed no range, and there's no typical range to use for this marker." }
        if r.value == nil { return "The result is a word, not a number: compare it with the printed range." }
        if case .some(.none) = range.band {
            return "The printed range has more than one band (by sex, age or category), so this result isn't placed against any one of them. If your profile has no sex chosen and the bands are for women and men, choosing one may place it."
        }
        if range.low == nil, range.high == nil { return "The printed range has no numbers to place this against: compare the result with the range as printed." }
        return "Printed as \(r.valueText), which could fall on either side of the range."
    }

    /// The range text as printed, with a note when it's the typical one or one band of several (rangeLabel).
    static func rangeLabel(_ r: LabResult) -> String {
        guard let range = r.range else { return "—" }
        if range.typical { return "\(range.text) (typical adult\(range.note.map { ", \($0)" } ?? ""))" }
        if let band = range.band ?? nil { return "\(range.text) (\(band) range used)" }
        return range.text
    }

    /// A range written out: "3.5–5.0", "≤ 199", "≥ 40" (rangeText).
    static func rangeText(_ low: Double?, _ high: Double?) -> String {
        switch (low, high) {
        case let (low?, high?): "\(plain(low))–\(plain(high))"
        case let (nil, high?): "≤ \(plain(high))"
        case let (low?, nil): "≥ \(plain(low))"
        default: ""
        }
    }

    /// A number as JavaScript writes it in a template: 5, 4.5.
    private static func plain(_ v: Double) -> String {
        v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
    }

    // MARK: Written for the page (LabRange.tsx)

    static func isOut(_ r: LabResult) -> Bool { r.status == .below || r.status == .above }

    /// The server rounds a marker's values to four figures: this writes them whole, without the noise subtracting adds.
    static func number(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...4))) }

    static func printed(_ r: LabResult) -> String { r.unit.isEmpty ? r.valueText : "\(r.valueText) \(r.unit)" }

    /// "Dec 3, 2026", always with its year: tests are often a year apart.
    static func date(_ day: String) -> String { Fmt.day(day, "MMMdyyyy") }

    /// "Dec 3, 2026 at Quest"
    static func from(_ collected: String, _ lab: String) -> String { date(collected) + (lab.isEmpty ? "" : " at \(lab)") }
    static func from(_ r: LabResult) -> String { from(r.collected, r.lab) }

    static func count(_ n: Int, _ word: String) -> String { "\(Fmt.number(Double(n))) \(word)\(n == 1 ? "" : "s")" }

    /// "Up 12 since March": the latest result next to the test before it. Only two exact numbers on one scale are
    /// subtracted; anything else ("<0.3", a word, a unit that can't be converted) says what the last one was instead.
    static func sinceLast(_ m: LabMarker, today: String) -> String {
        guard let last = m.history.last(where: { $0.collected < m.latest.collected }) else { return "First test" }
        let sameMonth = last.collected.prefix(7) == m.latest.collected.prefix(7), sameYear = last.collected.prefix(4) == today.prefix(4)
        let when = Fmt.day(last.collected, (sameMonth ? "MMMd" : "MMMM") + (sameYear ? "" : "yyyy"))
        func value(_ r: LabResult) -> Double? { m.points.first { $0.id == r.id }?.value }
        guard let before = value(last), let now = value(m.latest) else { return "Was \(printed(last)) \(sameMonth ? "on" : "in") \(when)" }
        // One converted from another unit has decimals no lab printed: as many as the latest result has.
        let places = unitKey(last.unit) == unitKey(m.latest.unit) ? 9 : decimals(m.latest.valueText, m.latest.value ?? 0)
        let scale = pow(10, Double(places)), change = ((now - before) * scale).rounded() / scale
        return change == 0 ? "No change since \(when)" : "\(change > 0 ? "Up" : "Down") \(number(abs(change))) since \(when)"
    }

    /// How many decimals a result was printed with: "5.0 H" has one, "1,250" none (decimalsOf). `value`: the number it was read as.
    static func decimals(_ text: String, _ value: Double) -> Int {
        guard let m = text.firstMatch(of: /(\d[\d.,]*)?[.,](\d+)/) else { return 0 }
        return Double("\((m.1 ?? "").filter(\.isNumber)).\(m.2)") == abs(value) ? m.2.count : 0
    }

    /// One spelling per unit: "µg/dL", "mcg/dL" and "ug/dl" are the same (unitKey).
    static func unitKey(_ unit: String) -> String {
        var k = unit.lowercased().filter { !$0.isWhitespace }
        for (from, to) in [("µ", "u"), ("μ", "u"), ("mcg", "ug"), ("²", "2"), ("^2", "2"), ("³", "3")] { k = k.replacingOccurrences(of: from, with: to) }
        if k.hasPrefix("x") { k.removeFirst() }
        k = k.replacing(/10[e*]/) { _ in "10^" }.replacing(/10\((\d+)\)/) { "10^\($0.1)" }
        return sameUnit[k] ?? k
    }

    private static let sameUnit = [
        "k/ul": "10^3/ul", "thou/ul": "10^3/ul", "10^3/mm3": "10^3/ul", "10^9/l": "10^3/ul", "m/ul": "10^6/ul", "mil/ul": "10^6/ul", "10^6/mm3": "10^6/ul",
        "10^12/l": "10^6/ul", "uiu/ml": "miu/l", "uu/ml": "miu/l", "mu/l": "miu/l", "ug/l": "ng/ml", "ng/l": "pg/ml", "iu/l": "u/l", "ml/min/1.73": "ml/min/1.73m2",
    ]

    /// Why some of a marker's results aren't on its chart, one sentence for each reason (undrawnReasons).
    static func undrawn(_ m: LabMarker) -> [String] {
        let rest = m.history.filter { h in !m.points.contains { $0.id == h.id } }
        let words = rest.filter { $0.value == nil }.count, bounded = rest.filter { $0.value != nil && $0.qualifier != nil }.count, units = rest.count - words - bounded
        func are(_ n: Int) -> String { n == 1 ? "One result is" : "\(n) results are" }
        func notDrawn(_ n: Int) -> String { n == 1 ? "it isn't drawn" : "they aren't drawn" }
        var out: [String] = []
        if bounded > 0 { out.append("\(are(bounded)) printed with < or >, so \(bounded == 1 ? "it has" : "they have") no exact value to draw.") }
        if words > 0 { out.append("\(are(words)) \(words == 1 ? "a word, not a number" : "words, not numbers"), so \(notDrawn(words)).") }
        if units > 0 { out.append("\(are(units)) in a unit that can't be put on the same scale as the latest result\(m.latest.unit.isEmpty ? "" : " (\(m.latest.unit))"), so \(notDrawn(units)).") }
        return out
    }
}

/// The page's lists, in its order (Labs.tsx).
extension LabsData {
    struct Group: Identifiable {
        let id: String
        let markers: [LabMarker]
        var latest: LabResult { markers[0].latest }
    }

    struct Test: Identifiable {
        let id: String
        let panels: [LabPanel]
        var results: Int { panels.reduce(0) { $0 + $1.results.count } }
    }

    var out: [LabMarker] { markers.filter { LabWords.isOut($0.latest) } }

    /// The markers under the test each came from, newest first, then by panel, with what was on none at the end.
    func groups(_ markers: [LabMarker]) -> [Group] {
        Self.grouped(markers) { "\(LabWords.from($0.latest))\n\($0.latest.panel)" }.map { Group(id: $0.id, markers: $0.items) }.enumerated().sorted { x, y in
            let a = x.element.latest, b = y.element.latest
            if a.collected != b.collected { return a.collected > b.collected }
            if a.panel.isEmpty != b.panel.isEmpty { return b.panel.isEmpty }
            let order = a.panel.localizedCompare(b.panel)
            return order == .orderedSame ? x.offset < y.offset : order == .orderedAscending
        }.map(\.element)
    }

    /// Every test, as one day at one lab.
    var tests: [Test] { Self.grouped(panels) { LabWords.from($0.collected, $0.lab) }.map { Test(id: $0.id, panels: $0.items) } }

    /// When one test is behind them all, it's named once.
    var oneTest: String? {
        guard let first = markers.first.map({ LabWords.from($0.latest) }), markers.allSatisfy({ LabWords.from($0.latest) == first }) else { return nil }
        return first
    }

    var finding: String {
        if !out.isEmpty { return "\(out.count) of \(LabWords.count(markers.count, "marker")) \(out.count == 1 ? "is outside its" : "are outside their") range" }
        return markers.contains { $0.latest.status != nil } ? "Nothing is outside its range" : "Latest results"
    }

    private static func grouped<T>(_ items: [T], by key: (T) -> String) -> [(id: String, items: [T])] {
        var order: [String] = [], groups: [String: [T]] = [:]
        for item in items {
            let k = key(item)
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(item)
        }
        return order.map { ($0, groups[$0]!) }
    }
}
