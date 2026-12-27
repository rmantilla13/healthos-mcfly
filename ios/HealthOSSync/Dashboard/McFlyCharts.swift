import SwiftUI

// McFly's charts: the pictures in an answer (the SSE `visual` event from server/mcfly.ts, McflyVisual in
// shared/types.ts, drawn on the web by src/components/McflyVisual.tsx). The server read every number from the
// person's own data, in their units; this only draws them, with the app's own charts and a table for each.

enum McFlyVisual: Equatable {
    case series(Series)
    case compare(Compare)
    case stats(Stats)
    case stages(Stages)
    case sports(Sports)

    /// kind "trend" (a line) or "bars": one value per day, or weekly averages over a long range.
    struct Series: Equatable {
        enum Style: String { case trend, bars }
        var style: Style
        var title: String
        var unit: String
        /// "day" or "week"; anything but "day" is drawn week by week, like the web.
        var resolution: String
        var points: [Point]
        /// The average of the daily values (weekly charts too), over `days` days.
        var mean: Double?
        var days: Int?
        /// A daily total whose today isn't over: left out of the average, drawn lighter.
        var partialToday: Bool
        var goal: Double?

        var weekly: Bool { resolution != "day" }
    }

    struct Compare: Equatable {
        struct Period: Equatable {
            var label: String
            var from: String
            var to: String
            var mean: Double?
            var days: Int
            var partialToday: Bool
        }
        var title: String
        var unit: String
        var periods: [Period]
    }

    struct Stats: Equatable {
        struct Item: Equatable {
            var label: String
            var value: Double?
            var unit: String
            /// "average of 7 days", "No data", or the day of the latest reading (YYYY-MM-DD).
            var note: String
            var from: String?
            var to: String?
        }
        var title: String
        var items: [Item]
    }

    /// Hours of each sleep stage per night, keyed sleep_deep, sleep_light, sleep_rem, sleep_awake.
    struct Stages: Equatable {
        struct Night: Equatable {
            var date: String
            var values: [String: Double]
        }
        var title: String
        var rows: [Night]
    }

    struct Sports: Equatable {
        struct Item: Equatable {
            var sport: String
            var count: Int
            var minutes: Double
        }
        var title: String
        var items: [Item]
    }

    var title: String {
        switch self {
        case .series(let v): v.title
        case .compare(let v): v.title
        case .stats(let v): v.title
        case .stages(let v): v.title
        case .sports(let v): v.title
        }
    }

    /// The one line a chart leaves in the conversation McFly reads back next time (visualNote on the web).
    var note: String { "[Showed a chart: \(title)]" }

    /// It needs a row's width to itself: a chart along the days, or more tiles than two. On the open iPhone Duo, where
    /// what McFly showed sits beside the conversation in two columns, these take both columns and the rest (a
    /// comparison, a list of sports, one or two tiles) go two to a row.
    var wide: Bool {
        switch self {
        case .series, .stages: true
        case .stats(let v): v.items.count > 2
        case .compare, .sports: false
        }
    }

    /// The order and colours the stage charts use everywhere (STAGES in src/pages/Detail.tsx).
    static let stageKeys: [(key: String, label: String, color: Color)] = [
        ("sleep_deep", "Deep", Palette.stageDeep),
        ("sleep_light", "Light", Palette.stageLight),
        ("sleep_rem", "REM", Palette.stageRem),
        ("sleep_awake", "Awake", Palette.stageAwake),
    ]

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// A real "YYYY-MM-DD" day. The date helpers the charts use trap on anything else, so a newer or odd server
    /// can't crash the app: what doesn't pass is left out.
    static func isDay(_ s: String) -> Bool {
        s.utf8.count == 10 && s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil && dayParser.date(from: s) != nil
    }
}

// MARK: - Decoding

/// Decodes leniently: a kind this app doesn't know, or a known kind with nothing drawable, throws (the caller
/// drops the visual and the stream carries on); a single bad point, row or tile is left out on its own.
extension McFlyVisual: Decodable {
    private enum Keys: String, CodingKey {
        case kind, title, unit, resolution, points, mean, days, partialToday, goal, periods, items, rows
    }

    private struct Unreadable: Error {}

    /// One element of an array that may not decode, so one bad element doesn't sink the rest.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    private struct RawPoint: Decodable { let date: String; let value: Double }
    private struct RawPeriod: Decodable { let label: String?; let from: String; let to: String; let mean: Double?; let days: Double?; let partialToday: Bool? }
    private struct RawStat: Decodable { let label: String; let value: Double?; let unit: String?; let note: String?; let from: String?; let to: String? }
    private struct RawNight: Decodable { let date: String; let values: [String: Lossy<Double>]? }
    private struct RawSport: Decodable { let sport: String; let count: Double?; let minutes: Double? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        let title = try c.decode(String.self, forKey: .title)
        func list<T: Decodable>(_ key: Keys, _ type: T.Type) -> [T] {
            ((try? c.decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
        }
        let unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? nil

        switch kind {
        case "trend", "bars":
            let points = list(.points, RawPoint.self).filter { Self.isDay($0.date) }.map { Point(date: $0.date, value: $0.value) }
            guard !points.isEmpty else { throw Unreadable() }
            let days = (try? c.decodeIfPresent(Double.self, forKey: .days)) ?? nil
            let goal = (try? c.decodeIfPresent(Double.self, forKey: .goal)) ?? nil
            self = .series(Series(
                style: kind == "bars" ? .bars : .trend,
                title: title,
                unit: unit ?? "",
                resolution: ((try? c.decodeIfPresent(String.self, forKey: .resolution)) ?? nil) ?? "day",
                points: points,
                mean: (try? c.decodeIfPresent(Double.self, forKey: .mean)) ?? nil,
                days: days.map { Int($0.rounded()) },
                partialToday: ((try? c.decodeIfPresent(Bool.self, forKey: .partialToday)) ?? nil) ?? false,
                goal: goal.flatMap { $0 > 0 ? $0 : nil }
            ))
        case "compare":
            let periods = list(.periods, RawPeriod.self).filter { Self.isDay($0.from) && Self.isDay($0.to) }.enumerated().map { i, p in
                Compare.Period(label: p.label ?? "Period \(i + 1)", from: p.from, to: p.to, mean: p.mean, days: Int((p.days ?? 0).rounded()), partialToday: p.partialToday ?? false)
            }
            guard !periods.isEmpty else { throw Unreadable() }
            self = .compare(Compare(title: title, unit: unit ?? "", periods: periods))
        case "stats":
            let items = list(.items, RawStat.self).map { s in
                Stats.Item(label: s.label, value: s.value, unit: s.unit ?? "", note: s.note ?? "",
                           from: s.from.flatMap { Self.isDay($0) ? $0 : nil }, to: s.to.flatMap { Self.isDay($0) ? $0 : nil })
            }
            guard !items.isEmpty else { throw Unreadable() }
            self = .stats(Stats(title: title, items: items))
        case "stages":
            let rows = list(.rows, RawNight.self).filter { Self.isDay($0.date) }.map { r in
                Stages.Night(date: r.date, values: (r.values ?? [:]).compactMapValues(\.value))
            }
            guard !rows.isEmpty else { throw Unreadable() }
            self = .stages(Stages(title: title, rows: rows))
        case "sports":
            let items = list(.items, RawSport.self).map { s in
                Sports.Item(sport: s.sport, count: Int((s.count ?? 0).rounded()), minutes: max(0, s.minutes ?? 0))
            }
            guard !items.isEmpty else { throw Unreadable() }
            self = .sports(Sports(title: title, items: items))
        default:
            // From a newer server: leave it out.
            throw Unreadable()
        }
    }
}

// MARK: - Formatting

/// How a unit's values read, as writer() and ticker() in src/components/McflyVisual.tsx: hours as "7h 24m", a fever of
/// 100.4 °F with its .4, anything else with a decimal if one of them has it.
struct McFlyFormat {
    let value: (Double) -> String
    let tick: TickFormat

    static let oneDecimal: Set<String> = ["°C", "°F", "kg", "lb", "km", "mi", "mph", "km/h", "breaths/min", "mL/kg/min"]
    static let whole: Set<String> = ["steps", "kcal", "bpm", "min", "mL", "ms", "mg", "flights", "hours", "mmHg", "mg/dL"]

    init(unit: String, values: [Double]) {
        tick = { v, step in "\(step >= 1000 ? Fmt.compact(v) : Fmt.number(v, ChartMath.stepDigits(step)))\(unit == "h" ? "h" : "")" }
        if unit == "h" {
            value = Self.hoursMinutes
            return
        }
        let digits = Self.oneDecimal.contains(unit) || (!Self.whole.contains(unit) && values.contains { $0.rounded() != $0 }) ? 1 : 0
        value = { "\(Fmt.number($0, digits))\(unit.isEmpty || unit == "%" ? "" : " ")\(unit)" }
    }

    /// "7h 24m", rounded to the minute first so 6.9999 h reads "7h 00m", not "6h 60m".
    static func hoursMinutes(_ hours: Double) -> String { Fmt.duration(minutes: max(0, (hours * 60).rounded())) }
    static func count(_ n: Int, _ one: String) -> String { "\(Fmt.number(Double(n))) \(one)\(n == 1 ? "" : "s")" }
    static func between(_ from: String, _ to: String) -> String { from == to ? Fmt.day(from) : "\(Fmt.day(from)) to \(Fmt.day(to))" }
    static let notOver = "Today isn't over, so it isn't counted."
}

extension McFlyVisual.Series {
    /// The line under the title: the average is of the daily values, on weekly charts too.
    var note: String? {
        guard let mean else { return nil }
        let average = McFlyFormat(unit: unit, values: points.map(\.value)).value(mean)
        return "\(average) on average over \(McFlyFormat.count(days ?? points.count, "day"))\(weekly ? ", shown week by week" : "").\(partialToday ? " \(McFlyFormat.notOver)" : "")"
    }
}

extension McFlyVisual.Compare {
    /// The first period against the second; nil when either has no data.
    var note: String? {
        guard periods.count > 1, let a = periods[0].mean, let b = periods[1].mean, b != 0 else { return nil }
        let change = Int(((a - b) / abs(b) * 100).rounded())
        return change == 0 ? "About the same" : "\(change > 0 ? "Up" : "Down") \(abs(change))%"
    }
}

extension McFlyVisual.Compare.Period {
    var note: String {
        "\(days > 0 && from != to ? "Average of \(McFlyFormat.count(days, "day")), " : "")\(McFlyFormat.between(from, to))\(partialToday ? ". \(McFlyFormat.notOver)" : "")"
    }
}

extension McFlyVisual.Stats.Item {
    /// The day it's from, or "Average of 7 days" and which ones.
    var caption: String {
        if McFlyVisual.isDay(note) { return Fmt.day(note, "EEEMMMd") }
        let words = note.prefix(1).uppercased() + note.dropFirst()
        if let from, let to, value != nil { return "\(words), \(McFlyFormat.between(from, to))" }
        return words
    }
}

// MARK: - Views

private struct McFlyChartTouchedKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Called while a finger is on one of McFly's charts, so the thread stops scrolling it away to follow new text.
    var mcflyChartTouched: () -> Void {
        get { self[McFlyChartTouchedKey.self] }
        set { self[McFlyChartTouchedKey.self] = newValue }
    }
}

/// One of McFly's charts or lists of numbers, in the app's own panel between the answer's paragraphs.
struct McFlyVisualView: View {
    let visual: McFlyVisual
    @Environment(\.mcflyChartTouched) private var touched
    @State private var day: String?

    var body: some View {
        switch visual {
        case .series(let v): series(v)
        case .compare(let v):
            let f = McFlyFormat(unit: v.unit, values: v.periods.compactMap(\.mean))
            Amounts(title: v.title, note: v.note, items: v.periods.map { .init(name: $0.label, note: $0.note, value: $0.mean.map(f.value) ?? "No data", size: abs($0.mean ?? 0)) })
        case .stats(let v):
            Panel(v.title) {
                Stats(items: v.items.map { it in
                    .init(name: it.label, value: it.value.map { McFlyFormat(unit: it.unit, values: [$0]).value($0) } ?? "—", note: it.caption)
                })
            }
        case .stages(let v): stages(v)
        case .sports(let v):
            Amounts(title: v.title, items: v.items.map { .init(name: $0.sport, note: McFlyFormat.count($0.count, "workout"), value: McFlyFormat.hoursMinutes($0.minutes / 60), size: $0.minutes) })
        }
    }

    /// The day under a finger. Touching a chart keeps the thread where it is.
    private var cursor: Binding<String?> {
        Binding(get: { day }, set: { day = $0; if $0 != nil { touched() } })
    }

    @ViewBuilder
    private func series(_ v: McFlyVisual.Series) -> some View {
        let f = McFlyFormat(unit: v.unit, values: v.points.map(\.value))
        let today = v.partialToday && !v.weekly ? v.points.last?.date : nil
        let period = v.weekly ? ChartMath.weekLabel : Fmt.longDate
        ChartPanel(title: v.title, note: v.note,
                   legend: v.style == .bars ? v.goal.map { ChartLegend([.init(label: "Your goal, \(f.value($0))", color: Palette.mark, kind: .dash)]) } : nil,
                   table: ChartTable(columns: [v.weekly ? "Week of" : "Day", v.title],
                                     rows: v.points.map { [Fmt.tableDate($0.date, long: true), "\(f.value($0.value))\($0.date == today ? " so far" : "")"] })) {
            if v.style == .bars {
                StackedBars(points: v.points, format: f.value, tick: f.tick, label: v.title, height: 180, cursor: cursor, periodLabel: period,
                            goal: v.goal, partial: today, stepDays: v.weekly ? 7 : 1)
            } else {
                // A line down to a day that isn't over would look like a drop.
                TrendChart(points: v.points.count > 1 ? v.points.filter { $0.date != today } : v.points, format: f.value, tick: f.tick, label: v.title,
                           height: 180, cursor: cursor, periodLabel: period, gapDays: v.weekly ? 10 : 3)
            }
        }
    }

    private func stages(_ v: McFlyVisual.Stages) -> some View {
        let keys = McFlyVisual.stageKeys
        return ChartPanel(title: v.title, legend: ChartLegend(keys.map { .init(label: $0.label, color: $0.color) }),
                          table: ChartTable(columns: ["Night"] + keys.map(\.label),
                                            rows: v.rows.map { r in [Fmt.tableDate(r.date, long: true)] + keys.map { McFlyFormat.hoursMinutes(r.values[$0.key] ?? 0) } })) {
            StackedBars(rows: v.rows.map { BarRow(date: $0.date, values: $0.values) }, series: keys.map { BarSeries(key: $0.key, label: $0.label, color: $0.color) },
                        format: McFlyFormat.hoursMinutes, tick: McFlyFormat(unit: "h", values: []).tick, label: v.title, height: 190, cursor: cursor)
        }
    }
}

/// A few amounts under each other, each with a bar as long as its share of the largest.
private struct Amounts: View {
    struct Item {
        let name: String
        let note: String
        let value: String
        let size: Double
    }

    let title: String
    var note: String?
    let items: [Item]

    var body: some View {
        let most = items.map(\.size).max() ?? 0
        Panel(title, note: note) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    if i > 0 { Hairline() }
                    VStack(spacing: 0) {
                        PanelRow(item.name, note: item.note) { Text(item.value).font(.app(.text, weight: .semibold)).monospacedDigit() }
                        if item.size > 0 { Bar(share: item.size / most).padding(.bottom, 12) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
