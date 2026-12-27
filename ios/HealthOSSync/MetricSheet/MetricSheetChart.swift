import SwiftUI

/// The numbers that matter: where it is now and what's usual, then the range's average, lowest and highest (Figures in
/// MetricSheet.tsx).
struct SheetFigures: View {
    let sheet: MetricSheetData
    let writing: Writing
    /// The latest day's reading and its usual; none for an unfinished total, or what's never held against one.
    let last: Point?

    var body: some View { Stats(items: items) }

    var items: [Stats.Item] {
        let tiles = sheet.tiles
        if sheet.range == .day { return ([sheet.headline] + tiles).compactMap(noted) }
        guard let latest = tiles.last else { return [figure(sheet.headline, average)].compactMap { $0 } }
        // A single reading, or several that read the same, is said once.
        let one = Set(([sheet.headline] + tiles).map { $0.value.map(writing.format) }).count == 1
        let when = latest.date == sheet.today ? (latest.note == nil ? "Today" : "So far today") : on(latest)
        let usual = last.map { $0.low == nil ? Usual.none : "\($0.normal == true ? "Normal " : "Usually ")\(Usual.text($0, format: writing.number))\(BigValue.suffix(writing.unit))" }
        var first = figure(latest, [when, usual] + (one ? averageNotes(one: true) : []))
        first?.at = last.flatMap { Against($0, format: writing.format) }
        return [first].compactMap { $0 } + (one ? [] : [figure(sheet.headline, average)] + tiles.dropLast().map { figure($0, [on($0)]) }).compactMap { $0 }
    }

    private var average: [String?] { averageNotes(one: false) }

    private func averageNotes(one: Bool) -> [String?] {
        [sheet.key == .glucose ? sheet.headline.value.map { "\(Fmt.number(Glucose.mmol(fromMgDl: $0), 1)) mmol/L" } : nil,
         sheet.change.map { "\(writing.format($0.previous))\(one ? " on average" : "") in \($0.against)" }]
    }

    private func on(_ f: MetricFigure) -> String? { f.date.map { Fmt.day($0, sheet.range == .year ? "MMMdyyyy" : "MMMd") } }

    /// The hours with activity are a plain count: the label says what of.
    private func figure(_ f: MetricFigure, _ notes: [String?]) -> Stats.Item? {
        guard let v = f.value else { return nil }
        let own = f.unit == sheet.unit
        let note = notes.compactMap { $0 }.joined(separator: "\n")
        return .init(name: f.label, value: own ? writing.number(v) : Fmt.number(v), unit: own ? writing.unit : "", note: note.isEmpty ? nil : note)
    }

    /// A day's figures in the server's words, but someone's own normal is called their usual.
    private func noted(_ f: MetricFigure) -> Stats.Item? {
        var f = f
        f.label = f.label.replacingOccurrences(of: "Typical", with: "Usual")
        let note = f.note?.replacingOccurrences(of: "median of", with: "over")
        return figure(f, [note.map { $0.prefix(1).uppercased() + $0.dropFirst() }])
    }
}

/// The days themselves (Days): a line or bars over a week or month, a square for each day of a year.
struct SheetDays: View {
    let sheet: MetricSheetData
    let writing: Writing
    /// The window's days with the usual around each; nil for what's read now and then.
    let daily: [Point]?

    var body: some View {
        let format = writing.format
        ChartPanel(title: title, legend: legend, table: table, bare: true) {
            if calendar, !whole.isEmpty {
                YearChart(points: whole, from: sheet.from, to: partial.map { Day.add($0, -1) } ?? sheet.to, format: format, label: "\(name), a square for each day")
            } else if sheet.key.info.chart == .bars, !weekly {
                StackedBars(points: points, format: format, tick: writing.ticks, label: name, from: sheet.from, to: sheet.to, goal: sheet.goal, partial: partial)
            } else {
                // A week's average is dated its Monday, which can be before the year's first day.
                TrendChart(points: points, format: format, tick: writing.ticks, label: name, from: weekly ? nil : sheet.from, to: weekly ? nil : sheet.to,
                           periodLabel: weekly ? ChartMath.weekLabel : Fmt.longDate, dots: seldom && points.count <= 40, gapDays: seldom ? 90 : weekly ? 14 : 3)
            }
        }
    }

    private var seldom: Bool { SheetWords.nowAndThen.contains(sheet.key) }
    private var partial: String? { sheet.partialToday ? sheet.to : nil }
    /// Without days of its own (weight; sleep efficiency, which isn't stored), a year is a line of weekly averages.
    private var points: [Point] { daily.flatMap { $0.isEmpty ? nil : $0 } ?? sheet.points }
    private var weekly: Bool { (daily ?? []).isEmpty && sheet.resolution == .week }
    private var calendar: Bool { sheet.range == .year && !weekly }
    private var whole: [Point] { calendar ? ChartMath.finished(points, today: partial ?? "") : points }
    private var name: String { "\(sheet.key.name), \(sheet.range.label.lowercased())" }

    var title: String {
        weekly ? "The average of each week" : calendar ? "Every day of the year" : seldom ? "Each reading" : sheet.key.rawValue.hasPrefix("sleep") ? "Each night" : "Each day"
    }

    private var legend: ChartLegend? {
        if calendar { return nil }
        if sheet.key.info.chart == .trend { return whole.contains { $0.low != nil } ? .usual([(whole, writing.format)]) : nil }
        return weekly ? nil : sheet.goal.map { ChartLegend([.init(label: "Your goal, \(writing.format($0))", color: Palette.mark, kind: .dash)]) }
    }

    var table: ChartTable {
        let usual = whole.contains { $0.low != nil }
        return ChartTable(columns: [weekly ? "Week of" : "Day", sheet.key.name] + (usual ? [Usual.bandName(whole)] : []), rows: whole.map { p in
            let at = p.date == partial ? nil : Against(p, format: writing.format)
            // "8h 06m, above": of what is in the next column.
            let said = p.date == partial ? " so far today" : at?.tone == nil ? "" : ", \(at!.rawValue.replacingOccurrences(of: "_", with: " "))"
            let range = p.low == nil || p.date == partial ? "" : Usual.text(p, format: writing.number) + BigValue.suffix(writing.unit)
            return [Fmt.tableDate(p.date, long: sheet.range == .year), writing.format(p.value) + said] + (usual ? [range] : [])
        })
    }
}

/// One day by the hour, against the person's usual day (Hours).
struct SheetHours: View {
    let sheet: MetricSheetData
    let day: DayData
    let series: DaySeries
    let writing: Writing

    private var running: Bool { sheet.key != .heartRate }
    private var through: Int? { DayMath.through(date: day.date, today: day.today, asOf: day.asOf) }

    var body: some View {
        ChartPanel(title: running ? "By the hour, added up" : "By the hour",
                   legend: ChartLegend((running ? [] : [.init(label: "Lowest to highest in the hour", color: Palette.usual)]) + [.init(label: "Your usual day", color: Palette.mark, kind: .dash)]),
                   table: table, bare: true) {
            DayChart(kind: running ? .running : .hourly, series: series, through: through, format: writing.format, tick: writing.ticks,
                     goal: sheet.goal.map { ($0, "Goal \(Fmt.compact($0))") }, label: "\(sheet.key.name) by the hour, \(Fmt.longDate(day.date))")
        }
    }

    var table: ChartTable {
        let sum = DayMath.cumulative(series.hours, through: through), hours = through.map { Array(0...$0) } ?? []
        let cell = { (v: Double?, write: (Double) -> String) in v.map(write) ?? "" }
        if running {
            return ChartTable(columns: ["Hour", "This hour", "So far", "Usual by then"],
                              rows: hours.map { [DayMath.hourSpan($0), writing.format(series.hours[$0] ?? 0), cell(sum[$0], writing.format), cell(series.typical[$0], writing.format)] })
        }
        return ChartTable(columns: ["Hour", "Average bpm", "Lowest bpm", "Highest bpm", "Usual bpm"],
                          rows: hours.map { h in [DayMath.hourSpan(h)] + [series.hours, series.min, series.max, series.typical].map { cell($0?[h], writing.number) } })
    }
}

extension MetricKey {
    private var signal: Signal? { Signal.all.first { $0.sheet == self } }
    /// As every page names it.
    var name: String { signal?.name ?? info.label }

    /// As every other page writes it (writingOf). The server sends weights in the person's own unit already.
    func writing(_ sheet: MetricSheetData) -> Writing {
        if let signal { return Writing(metric: rawValue, unit: self == .weight ? sheet.unit : signal.unit) { signal.write($0, .metric) } }
        return Writing(metric: rawValue, unit: sheet.unit) { info.duration ? Fmt.hoursMinutes($0) : Fmt.number($0, sheet.digits) }
    }
}
