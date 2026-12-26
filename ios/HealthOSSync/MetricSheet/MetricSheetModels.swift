import Foundation

// A metric's detail sheet as GET /api/metric/:key answers it (MetricSheet in shared/metrics.ts), and the rules the web's
// sheet follows with it: when an empty window moves to a longer range, what it says then, and where it's from. Ported
// from shared/metrics.ts and src/components/MetricSheet.tsx, case for case (MetricSheetTests).

/// One figure on the sheet: a value with its unit, and what it is (its date, or a note such as "so far today").
struct MetricFigure: Codable, Equatable {
    var label: String
    var value: Double?
    var unit: String
    var date: String?
    var note: String?

    init(label: String, value: Double?, unit: String, date: String? = nil, note: String? = nil) {
        self.label = label
        self.value = value
        self.unit = unit
        self.date = date
        self.note = note
    }

    private enum CodingKeys: String, CodingKey { case label, value, unit, date, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        value = (try? c.decodeIfPresent(Double.self, forKey: .value)).flatMap { $0 }
        unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? ""
        date = (try? c.decodeIfPresent(String.self, forKey: .date)).flatMap { $0 }.flatMap(SheetDate.valid)
        note = (try? c.decodeIfPresent(String.self, forKey: .note)).flatMap { $0 }
    }
}

/// The window before, to hold this one's average against.
struct MetricChange: Codable, Equatable {
    let previous: Double
    /// "the 30 days before".
    let against: String
}

/// A sheet's window, as the server sends it. Only the metric, its range and the headline are needed: an older server
/// leaves later fields out (everMeasured missing means measured), and a field that can't be read is left empty rather
/// than failing the sheet.
struct MetricSheetData: Decodable {
    /// What one chart point is: an hour (Day), a day (Week, Month), or a week's average of its days (Year).
    enum Resolution: String {
        case hour, day, week
    }

    let key: MetricKey
    /// The stored metric behind the sheet (HRV: hrv_rmssd or hrv_sdnn); nil for heart rate by the hour.
    var metric: String?
    var label: String
    /// In the person's units (lb for a mass on imperial).
    var unit: String
    var digits: Int
    var range: MetricRange
    /// The ranges this person has: Day only once their phone has sent hours.
    var ranges: [MetricRange]
    /// The window shown, first and last day (the same day for a Day range).
    var from: String
    var to: String
    var today: String
    var resolution: Resolution
    /// Daily values for Week and Month; weekly averages (each dated its Monday) for Year; empty for Day.
    var points: [Point]
    /// The Day range's hours, as GET /api/day gives them for this one metric.
    var day: DayData?
    /// Which devices the values in the window came from ("apple", "whoop", "manual", "demo").
    var sources: [String]
    /// Days with a value in the window.
    var days: Int
    /// A daily total whose today isn't over: drawn, but left out of the figures.
    var partialToday: Bool
    /// The big number: the window's average, or a day's total so far.
    var headline: MetricFigure
    /// Lowest, highest and latest (or a Day's own three).
    var tiles: [MetricFigure]
    var change: MetricChange?
    /// The latest reading as the card shows it (it may be older than the window).
    var latest: Point?
    /// Steps: the daily goal, for the chart's goal line.
    var goal: Double?
    /// false: never measured at all, "No measurement yet". nil (an older server) counts as measured.
    var everMeasured: Bool?

    init(key: MetricKey, metric: String? = nil, unit: String? = nil, digits: Int? = nil, range: MetricRange, ranges: [MetricRange]? = nil,
         from: String = "", to: String = "", today: String = "", resolution: Resolution? = nil, points: [Point] = [], day: DayData? = nil,
         sources: [String] = [], days: Int = 0, partialToday: Bool = false, headline: MetricFigure, tiles: [MetricFigure] = [],
         change: MetricChange? = nil, latest: Point? = nil, goal: Double? = nil, everMeasured: Bool? = nil) {
        let info = key.info
        self.key = key
        self.metric = metric
        label = info.label
        self.unit = unit ?? info.unit
        self.digits = digits ?? info.digits
        self.range = range
        self.ranges = ranges ?? info.ranges
        self.from = from
        self.to = to
        self.today = today
        self.resolution = resolution ?? Self.resolution(of: range)
        self.points = points
        self.day = day
        self.sources = sources
        self.days = days
        self.partialToday = partialToday
        self.headline = headline
        self.tiles = tiles
        self.change = change
        self.latest = latest
        self.goal = goal
        self.everMeasured = everMeasured
    }

    private static func resolution(of range: MetricRange) -> Resolution {
        switch range {
        case .day: .hour
        case .year: .week
        case .week, .month: .day
        }
    }

    private enum CodingKeys: String, CodingKey {
        case key, metric, label, unit, digits, range, ranges, from, to, today, resolution, points, day, sources, days, partialToday
        case headline, tiles, change, latest, goal, everMeasured
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = MetricKey(rawValue: try c.decode(String.self, forKey: .key)) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "Unknown metric")
        }
        guard let range = MetricRange(rawValue: try c.decode(String.self, forKey: .range)) else {
            throw DecodingError.dataCorruptedError(forKey: .range, in: c, debugDescription: "Unknown range")
        }
        let info = key.info
        self.key = key
        self.range = range
        headline = try c.decode(MetricFigure.self, forKey: .headline)
        func text(_ k: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: k)).flatMap { $0 } }
        metric = text(.metric)
        label = text(.label) ?? info.label
        unit = text(.unit) ?? info.unit
        digits = (try? c.decodeIfPresent(Int.self, forKey: .digits)).flatMap { $0 } ?? info.digits
        let offered = ((try? c.decodeIfPresent([String].self, forKey: .ranges)).flatMap { $0 } ?? []).compactMap(MetricRange.init(rawValue:))
        ranges = offered.isEmpty ? info.ranges : offered
        from = text(.from).flatMap(SheetDate.valid) ?? ""
        to = text(.to).flatMap(SheetDate.valid) ?? ""
        today = text(.today).flatMap(SheetDate.valid) ?? ""
        resolution = text(.resolution).flatMap(Resolution.init(rawValue:)) ?? Self.resolution(of: range)
        points = try c.decode(LossyArray<Point>.self, forKey: .points).wrappedValue.filter { SheetDate.valid($0.date) != nil }
        day = try c.decode(Lossy<DayData>.self, forKey: .day).wrappedValue
        sources = ((try? c.decodeIfPresent([Lossy<String>].self, forKey: .sources)).flatMap { $0 } ?? []).compactMap(\.wrappedValue)
        days = (try? c.decodeIfPresent(Int.self, forKey: .days)).flatMap { $0 } ?? 0
        partialToday = (try? c.decodeIfPresent(Bool.self, forKey: .partialToday)).flatMap { $0 } ?? false
        tiles = try c.decode(LossyArray<MetricFigure>.self, forKey: .tiles).wrappedValue
        latest = try c.decode(Lossy<Point>.self, forKey: .latest).wrappedValue.flatMap { SheetDate.valid($0.date) == nil ? nil : $0 }
        change = try c.decode(Lossy<MetricChange>.self, forKey: .change).wrappedValue
        goal = (try? c.decodeIfPresent(Double.self, forKey: .goal)).flatMap { $0 }
        everMeasured = (try? c.decodeIfPresent(Bool.self, forKey: .everMeasured)).flatMap { $0 }
    }
}

/// "YYYY-MM-DD" days, checked before they're formatted (a malformed one is dropped, never a crash).
enum SheetDate {
    static func valid(_ day: String) -> String? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard day.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let month = Int(parts[1]), let date = Int(parts[2]), (1...12).contains(month), (1...31).contains(date) else { return nil }
        return day
    }
}

// MARK: - The web's rules (shared/metrics.ts)

extension MetricSheetData {
    /// The range a sheet moves to when the one it opened on has nothing in it: its longest (widerRange). nil to stay: a
    /// Day (which says why it's empty), a window with data, one that's already the longest, or a metric never measured.
    /// A point without a headline is today's unfinished total, drawn but not counted: not an empty window.
    var widerRange: MetricRange? {
        if everMeasured == false || range == .day || headline.value != nil || !points.isEmpty { return nil }
        guard let longest = ranges.last, longest != range else { return nil }
        return longest
    }

    /// What an empty window says when a longer range may have something (emptyWindowText): "Nothing in the last 30 days.
    /// Year shows the last 12 months." nil for a Day or the longest range.
    var emptyWindowText: String? {
        guard range != .day, points.isEmpty, let longest = ranges.last, longest != .day, longest != range,
              let now = range.window, let longer = longest.window else { return nil }
        return "Nothing in \(now). \(longest.label) shows \(longer)."
    }

    /// The note a sheet shows when it moved to a longer range by itself (widenedNote): "Nothing in the last 30 days, so
    /// this shows the last 12 months."
    static func widenedNote(from: MetricRange, to: MetricRange) -> String? {
        guard from != .day, to != .day, from != to, let a = from.window, let b = to.window else { return nil }
        return "Nothing in \(a), so this shows \(b)."
    }

    /// Whether the window the sheet opened on is still empty as this longer range shows it (stillEmpty): no latest
    /// reading, or one from before that window's first day. A reading synced since the move makes the note untrue.
    func stillEmpty(from opened: MetricRange) -> Bool {
        guard let latest else { return true }
        guard SheetDate.valid(to) != nil else { return true }
        return latest.date < Day.add(to, -((opened.days ?? 1) - 1))
    }

    /// Nothing to show for its window (nothingToShow): no average, and no unfinished total for today either.
    var nothingToShow: Bool { headline.value == nil && !partialToday }

    /// Whether this sheet is shown while `asked` is the range asked for (showSheet). Not one about to move to a longer
    /// range by itself, nor, while the range asked for loads, another range's empty one: either would flash "Nothing in
    /// the last 30 days" on the way to a range that has something.
    func shows(asked: MetricRange, picked: Bool) -> Bool {
        range == asked ? picked || widerRange == nil : !nothingToShow
    }

    /// Never measured at all: "No measurement yet", with no ranges to try. An older server doesn't say, and counts as
    /// measured.
    var neverMeasured: Bool { everMeasured == false }

    /// Where the values came from, how HRV was measured, what one day's value is, and how many days have one (sourceText).
    /// "From Apple Health and WHOOP. 28 of 30 days with data."
    var sourceText: String {
        // Devices are "From …"; what the person typed in is said apart: "From Apple Health, and added by you."
        let devices = sources.filter { $0 != "manual" }.map { SheetWords.sources[$0] ?? $0 }
        let from = !devices.isEmpty ? "From \(devices.joined(separator: " and "))\(sources.contains("manual") ? ", and added by you" : "")" : sources.isEmpty ? nil : "Added by you"
        let method = metric == "hrv_sdnn" ? "Measured as SDNN, by Apple Watch" : metric == "hrv_rmssd" ? "Measured as RMSSD, during sleep" : nil
        // A day's own note stands beside its number instead.
        let days = range == .day ? [] : [SheetWords.dayNotes[key], headline.note?.replacingOccurrences(of: "; t", with: ". T")]
        return ([from, method] + days).compactMap { $0.map { "\($0)." } }.joined(separator: " ")
    }

    /// The line where the figures would be, for a window with nothing to show.
    var emptyMessage: String {
        if range == .day, day?.metrics[key.rawValue] == nil { return SheetWords.noHours }
        return emptyWindowText ?? SheetWords.empty[key] ?? (to == today ? "Nothing recorded yet today." : "Nothing recorded on this day.")
    }
}

/// Which range the sheet shows, and why (the web sheet's range, picked and widened, with its two effects).
struct SheetRanges: Equatable {
    let key: MetricKey
    private(set) var range: MetricRange
    /// Set once the person presses a range: from then on the sheet shows the one they chose, empty or not.
    private(set) var picked = false
    /// The range it opened on, when it moved to a longer one by itself because that one had nothing in it.
    private(set) var widened: MetricRange?

    /// Opens on the range asked for when the metric has it, else its own default.
    init(key: MetricKey, asked: MetricRange?) {
        self.key = key
        let info = key.info
        range = asked.flatMap { info.ranges.contains($0) ? $0 : nil } ?? info.initial
    }

    mutating func pick(_ range: MetricRange) {
        picked = true
        self.range = range
    }

    /// A sheet arrived. Only one that's current and for the range on screen moves anything: a range this person doesn't
    /// have (Day, before the phone has sent hours) falls back to the first one they do, and an empty one, until the
    /// person picks a range themselves, moves to the longest. The card may show a reading older than the window (a
    /// weigh-in two months ago), which the sheet shouldn't deny. An older copy kept from before a sync may be empty
    /// where the window now isn't, so it never moves the range.
    mutating func heard(_ sheet: MetricSheetData, current: Bool) {
        guard sheet.key == key, sheet.range == range, current else { return }
        if !sheet.ranges.contains(range) {
            if let first = sheet.ranges.first { range = first }
            return
        }
        if !picked, let wider = sheet.widerRange {
            widened = range
            range = wider
        }
    }

    /// Why a range the person didn't press is the pressed one, said only while the range shown bears it out.
    func note(shown: MetricSheetData?) -> String? {
        guard let widened, !picked, let shown, shown.range == range, shown.stillEmpty(from: widened) else { return nil }
        return MetricSheetData.widenedNote(from: widened, to: range)
    }
}
