import Charts
import SwiftUI

// The app's charts (the web's src/charts/Charts.tsx). A line for a level (heart rate, weight), bars for an amount
// (steps, hours), stacked bars for its parts. Each says a day's value under a tap or a sideways drag, and ChartPanel
// gives it a table of every value.

/// Writes a tick: the value, and the step between ticks for labels that need its decimals (ChartMath.stepDigits).
typealias TickFormat = (Double, Double) -> String

/// The axes as plain values with a builder: AxisContent itself can't be conformed to.
@MainActor struct DayAxis {
    let from: String
    let span: Int
    let width: CGFloat
    var step = 1
    /// Bars stand half a slot in from each end; a line runs from edge to edge.
    var bars = false

    @AxisContentBuilder var marks: some AxisContent {
        let room = max(1, min(6, Int((width - 50) / 84)))
        let days = ChartMath.dayTicks(from: from, span: span, room: room, step: step).map { Day.add(from, $0) }
        // Only `aligned` puts a label's middle under its day: the usual preset starts it there, whatever the anchor.
        AxisMarks(preset: .aligned, values: days.map { Fmt.chartDate($0) }) { value in
            AxisValueLabel(anchor: anchor(value.index, of: days.count)) { Text(label(value.index, days)).font(.axis).foregroundStyle(Palette.muted) }
        }
    }

    /// The last label stays inside the chart: under its bar when that's far enough in, or else up to the edge.
    private func anchor(_ i: Int, of count: Int) -> UnitPoint {
        if count < 2 || bars && (width - 50) / CGFloat(span / step + 1) / 2 >= 20 { return .top }
        return i == count - 1 && span <= ChartMath.long ? .topTrailing : .top
    }

    private func label(_ i: Int, _ days: [String]) -> String {
        let day = days[min(i, days.count - 1)]
        if span <= ChartMath.long { return Fmt.day(day, "MMMd") }
        let newYear = i == 0 || day.prefix(4) != days[max(0, i - 1)].prefix(4)
        return Fmt.day(day, newYear ? "MMMyyyy" : "MMM")
    }
}

@MainActor struct ValueAxis {
    let ticks: [Double]
    let format: TickFormat

    @AxisContentBuilder var marks: some AxisContent {
        let step = ticks.count > 1 ? ticks[1] - ticks[0] : 0
        AxisMarks(position: .leading, values: ticks) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
            AxisValueLabel { Text(format(value.as(Double.self) ?? 0, step)).font(.axis).monospacedDigit().foregroundStyle(Palette.muted) }
        }
    }
}

/// What's pointed at, beside it.
struct ChartTip<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) { content }
            .font(.app(.small))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .panelSurface(Radius.control)
    }
}

/// One line of a tip: the value, what it is, and its series' colour when there's more than one.
struct TipRow: View {
    var color: Color?
    let value: String
    var label: String?

    var body: some View {
        HStack(spacing: 6) {
            if let color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
            Text(value).font(.app(.small, weight: .semibold))
            if let label { Text(label).foregroundStyle(Palette.muted) }
        }
        .fixedSize()
    }
}

/// A dot on a line: the accent, or the watch colour outside the usual, with the panel showing round it.
private struct DataDot: ChartContent {
    let date: Date
    let value: Double
    var tone: Tone?
    var size: CGFloat = 5

    var body: some ChartContent {
        PointMark(x: .value("Day", date), y: .value("Value", value))
            .symbol { Circle().fill(tone == .watch ? Palette.watch : Palette.accent).padding(1).background(Circle().fill(Palette.surface).padding(-1)).frame(width: size * 2, height: size * 2) }
            .accessibilityHidden(true)
    }
}

/// Where a chart's pointed-at day lives: its own, or one shared by charts of the same days.
private struct Pointed: DynamicProperty {
    @State var own: String?
    var shared: Binding<String?>?
    var day: String? { shared?.wrappedValue ?? own }

    /// The day nearest the one a finger is on.
    func date(among dates: [String]) -> Binding<Date?> {
        Binding(get: { nil }, set: { at in
            guard let at else { return }
            let near = dates.min { abs(Fmt.chartDate($0).timeIntervalSince(at)) < abs(Fmt.chartDate($1).timeIntervalSince(at)) }
            if let shared { shared.wrappedValue = near } else { own = near }
        })
    }
}

/// A level over time. When the points carry the person's usual range (usual=1), it's the shaded band, and on up to
/// three months of days the ones outside it are marked. `low` and `high` are a fixed range instead (a lab's own).
struct TrendChart: View {
    let points: [Point]
    let format: (Double) -> String
    var tick: TickFormat?
    let label: String
    var height: CGFloat = 200
    /// The first and last day of the axis; the data's own otherwise.
    var from: String?
    var to: String?
    /// The day pointed at, shared with other charts of the same days.
    var cursor: Binding<String?>?
    var periodLabel: (String) -> String = Fmt.longDate
    var low: Double?
    var high: Double?
    /// A dot on every reading, for the few that a lab or a scale gives.
    var dots = false
    var gapDays = 3
    var xLabels = true
    @State private var own: String?
    @State private var width: CGFloat = 340

    private func x(_ day: String) -> PlottableValue<Date> { .value("Day", Fmt.chartDate(day)) }

    var body: some View {
        if points.isEmpty { NoChartData(height: height) } else { chart }
    }

    private var chart: some View {
        let ticks = ChartMath.ticks(points, low: low, high: high, count: height < 130 ? 2 : 4)
        let floor = ticks.first ?? 0, top = ticks.last ?? 1
        let start = from ?? points[0].date, end = to ?? points[points.count - 1].date
        let span = max(0, Fmt.daysBetween(start, end))
        let runs = Array(ChartMath.runs(points, gap: gapDays).enumerated())
        let picked = Pointed(own: own, shared: cursor).day.flatMap { day in points.first { $0.date == day } }
        let on = picked ?? points[points.count - 1]
        // One day alone sits in the middle.
        let domain = Fmt.chartDate(span == 0 ? Day.add(start, -1) : start)...Fmt.chartDate(span == 0 ? Day.add(end, 1) : end)
        return Chart {
            if low != nil || high != nil {
                RectangleMark(yStart: .value("Low", low ?? floor), yEnd: .value("High", high ?? top)).foregroundStyle(Palette.usual).accessibilityHidden(true)
            }
            ForEach(runs, id: \.offset) { i, run in
                let usual = run.filter { $0.low != nil && $0.high != nil }
                if usual.count > 1 {
                    ForEach(usual) { p in
                        AreaMark(x: x(p.date), yStart: .value("Usual from", p.low!), yEnd: .value("Usual to", p.high!), series: .value("Run", "band\(i)"))
                    }
                    .foregroundStyle(Palette.usual)
                    .interpolationMethod(.monotone)
                    .accessibilityHidden(true)
                    ForEach([true, false], id: \.self) { lower in
                        ForEach(usual) { p in
                            LineMark(x: x(p.date), y: .value("Usual", lower ? p.low! : p.high!), series: .value("Run", "\(lower)\(i)"))
                        }
                    }
                    .foregroundStyle(Palette.mark)
                    .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [2, 4]))
                    .interpolationMethod(.monotone)
                    .accessibilityHidden(true)
                }
            }
            ForEach(runs, id: \.offset) { i, run in
                ForEach(run) { p in
                    LineMark(x: x(p.date), y: .value(label, p.value), series: .value("Run", "line\(i)"))
                        .accessibilityLabel(periodLabel(p.date))
                        .accessibilityValue([format(p.value), Against(p, format: format)?.words].compactMap { $0 }.joined(separator: ", "))
                }
                .foregroundStyle(Palette.accent)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
                if run.count == 1 { DataDot(date: Fmt.chartDate(run[0].date), value: run[0].value, size: 3) }
            }
            ForEach(Array(points.enumerated()), id: \.element.date) { i, p in
                let tone = Against(p, format: format)?.tone
                if dots || (tone != nil && ChartMath.marks(points, i)) { DataDot(date: Fmt.chartDate(p.date), value: p.value, tone: tone, size: dots ? 4.5 : 3.5) }
            }
            if let picked {
                RuleMark(x: x(picked.date)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1)).accessibilityHidden(true)
            }
            DataDot(date: Fmt.chartDate(on.date), value: on.value, tone: Against(on, format: format)?.tone)
                .annotation(position: Fmt.daysBetween(start, on.date) * 2 > span ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                    if let own, own == picked?.date {
                        ChartTip {
                            TipRow(value: format(on.value), label: periodLabel(on.date))
                            if let at = Against(on, format: format) { Text(at.words) }
                        }
                    }
                }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: floor...top)
        .chartXScale(domain: domain)
        .chartYAxis { ValueAxis(ticks: ticks, format: tick ?? { v, _ in format(v) }).marks }
        .chartXAxis { if xLabels { DayAxis(from: start, span: span, width: width).marks } }
        .chartScrub(Binding(get: { nil }, set: { (at: Date?) in
            guard let at else { return }
            own = points.min { abs(Fmt.chartDate($0.date).timeIntervalSince(at)) < abs(Fmt.chartDate($1.date).timeIntervalSince(at)) }?.date
            cursor?.wrappedValue = own
        }))
        // Pointing at another chart of the same days puts this one's words away.
        .onChange(of: cursor?.wrappedValue) { _, day in if day != own { own = nil } }
        .onChange(of: points) { own = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .duoChartHeight(height)
        .accessibilityLabel(label)
    }
}

/// A day's parts, or its one amount.
struct BarRow: Identifiable, Equatable {
    let date: String
    let values: [String: Double]
    var id: String { date }
}

struct BarSeries: Identifiable {
    let key: String
    let label: String
    let color: Color
    var id: String { key }
}

/// An amount per day, and its parts when it has any (`series`, from the bottom up). Days without a reading are gaps,
/// never zeros. `partial` is a day that isn't over, drawn lighter. `goal` is a dashed line, which the legend names.
struct StackedBars: View {
    let rows: [BarRow]
    let series: [BarSeries]
    let format: (Double) -> String
    var tick: TickFormat?
    let label: String
    var height: CGFloat = 200
    var from: String?
    var to: String?
    var cursor: Binding<String?>?
    var periodLabel: (String) -> String = Fmt.longDate
    var goal: Double?
    var partial: String?
    /// Days from one bar to the next: 7 for a bar a week.
    var stepDays = 1
    @State private var own: String?
    @State private var width: CGFloat = 340

    private func total(_ r: BarRow) -> Double { series.reduce(0) { $0 + (r.values[$1.key] ?? 0) } }

    var body: some View {
        if rows.isEmpty { NoChartData(height: height) } else { chart }
    }

    private struct Part: Identifiable {
        let series: BarSeries
        let from: Double
        let to: Double
        let last: Bool
        var id: String { series.key }
    }

    private func parts(_ row: BarRow, gap: Double) -> [Part] {
        let shown = series.filter { (row.values[$0.key] ?? 0) > 0 }
        var sum = 0.0
        return shown.enumerated().map { i, s in
            let start = sum
            sum += row.values[s.key] ?? 0
            return Part(series: s, from: min(sum, start + (i > 0 ? gap : 0)), to: sum, last: i == shown.count - 1)
        }
    }

    private var chart: some View {
        let ticks = ChartMath.niceTicks(0, max(rows.map(total).max() ?? 0, goal ?? 0).nonZero ?? 1)
        let top = ticks.last ?? 1
        let start = from ?? rows[0].date, end = to ?? rows[rows.count - 1].date
        let span = max(0, Fmt.daysBetween(start, end))
        let slot = (width - 50) / CGFloat(span / stepDays + 1)
        let bar = max(1, min(24, slot > 5 ? slot - 2 : slot * 0.8))
        // Two points of the panel show between parts, where a bar is wide enough to see them.
        let gap = bar >= 4 && series.count > 1 ? top * 2 / Double(max(1, height - 38)) : 0
        let half = TimeInterval(stepDays) * 43_200
        let picked = Pointed(own: own, shared: cursor).day
        return Chart {
            ForEach(rows) { row in
                ForEach(parts(row, gap: gap)) { part in
                    BarMark(x: .value("Day", Fmt.chartDate(row.date)), yStart: .value(part.series.label, part.from), yEnd: .value(part.series.label, part.to), width: .fixed(bar))
                        .foregroundStyle(part.series.color)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: part.last ? min(4, bar / 2) : 0, topTrailingRadius: part.last ? min(4, bar / 2) : 0))
                        .opacity((picked != nil && picked != row.date ? 0.55 : 1) * (row.date == partial ? 0.5 : 1))
                        .accessibilityLabel([periodLabel(row.date), series.count > 1 ? part.series.label : nil].compactMap { $0 }.joined(separator: ", "))
                        .accessibilityValue(format(row.values[part.series.key] ?? 0) + (row.date == partial ? ", so far today" : ""))
                }
            }
            if let goal { RuleMark(y: .value("Goal", goal)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4])).accessibilityLabel("Goal").accessibilityValue(format(goal)) }
            if let own, let row = rows.first(where: { $0.date == own }) {
                RuleMark(x: .value("Day", Fmt.chartDate(row.date)))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                    .annotation(position: .overlay, alignment: Fmt.daysBetween(start, row.date) * 2 > span ? .trailing : .leading, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip {
                            TipRow(value: format(total(row)), label: periodLabel(row.date))
                            if series.count > 1 { ForEach(series.reversed()) { TipRow(color: $0.color, value: format(row.values[$0.key] ?? 0), label: $0.label) } }
                            if row.date == partial { Text("So far today") }
                        }
                        .padding(.horizontal, bar / 2 + 8)
                    }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0...top)
        .chartXScale(domain: Fmt.chartDate(start).addingTimeInterval(-half)...Fmt.chartDate(end).addingTimeInterval(half))
        .chartYAxis { ValueAxis(ticks: ticks, format: tick ?? { v, _ in format(v) }).marks }
        .chartXAxis { DayAxis(from: start, span: span, width: width, step: stepDays, bars: true).marks }
        .chartScrub(Binding(get: { nil }, set: { (at: Date?) in
            guard let at else { return }
            own = rows.min { abs(Fmt.chartDate($0.date).timeIntervalSince(at)) < abs(Fmt.chartDate($1.date).timeIntervalSince(at)) }?.date
            cursor?.wrappedValue = own
        }))
        .onChange(of: cursor?.wrappedValue) { _, day in if day != own { own = nil } }
        .onChange(of: rows) { own = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .duoChartHeight(height)
        .accessibilityLabel(label)
    }
}

extension StackedBars {
    /// An amount per day.
    init(points: [Point], format: @escaping (Double) -> String, tick: TickFormat? = nil, label: String, height: CGFloat = 200, from: String? = nil, to: String? = nil,
         cursor: Binding<String?>? = nil, periodLabel: @escaping (String) -> String = Fmt.longDate, goal: Double? = nil, partial: String? = nil, stepDays: Int = 1) {
        self.init(rows: points.map { BarRow(date: $0.date, values: ["v": $0.value]) }, series: [BarSeries(key: "v", label: label, color: Palette.accent)], format: format, tick: tick,
                  label: label, height: height, from: from, to: to, cursor: cursor, periodLabel: periodLabel, goal: goal, partial: partial, stepDays: stepDays)
    }
}

private extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}

struct NoChartData: View {
    var height: CGFloat = 200
    static let words = "Nothing recorded in this range."

    var body: some View {
        Text(Self.words).font(.app(.text)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).frame(height: height)
    }
}

/// A trend small enough to sit in a row, beside the words and numbers that say what it shows.
struct Spark: View {
    let values: [Double]
    var height: CGFloat = 28

    var body: some View {
        if values.count > 1, let low = values.min(), let high = values.max() {
            GeometryReader { geo in
                let span = high == low ? 1 : high - low
                let at = { (i: Int) -> CGPoint in
                    let across = CGFloat(i) / CGFloat(values.count - 1), up = CGFloat((values[i] - low) / span)
                    return CGPoint(x: 5 + across * (geo.size.width - 10), y: 5 + (1 - up) * (geo.size.height - 10))
                }
                Path { p in p.addLines(values.indices.map(at)) }
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                Circle().fill(Palette.accent).frame(width: 8, height: 8).background(Circle().fill(Palette.surface).padding(-2)).position(at(values.count - 1))
            }
            .frame(height: height)
            .accessibilityHidden(true)
        }
    }
}

/// What the marks are: a square for bars and bands, a line, or a dashed line.
struct ChartLegend: View {
    enum Kind { case square, line, dash }
    struct Item: Identifiable {
        let label: String
        let color: Color
        var kind = Kind.square
        var id: String { label }
    }

    let items: [Item]
    init(_ items: [Item]) { self.items = items }

    var body: some View {
        WrapLayout(spacing: 16, lineSpacing: 4) {
            ForEach(items) { item in
                HStack(spacing: 6) {
                    switch item.kind {
                    case .square: RoundedRectangle(cornerRadius: 3).fill(item.color).frame(width: 10, height: 10)
                    case .line: Rectangle().fill(item.color).frame(width: 14, height: 2)
                    case .dash: HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(item.color).frame(width: 3, height: 2) } }
                    }
                    Text(item.label)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.app(.small))
        .foregroundStyle(Palette.muted)
    }

    /// What the band on a TrendChart means, and its marked days when there are any.
    static func usual(_ charts: [(points: [Point], format: (Double) -> String)]) -> ChartLegend {
        let out = charts.contains { c in c.points.indices.contains { ChartMath.marks(c.points, $0) && Against(c.points[$0], format: c.format)?.tone != nil } }
        let points = charts.flatMap(\.points), mixed = Set(charts.map { Usual.bandName($0.points) }).count > 1
        return ChartLegend([Item(label: mixed ? "Your usual, or normal for blood oxygen" : Usual.bandName(points), color: Palette.usual)]
            + (out ? [Item(label: mixed ? "Outside it" : Usual.outsideName(points), color: Palette.watch)] : []))
    }
}

/// `rows` go oldest first; the table shows the newest first.
struct ChartTable {
    let columns: [String]
    let rows: [[String]]
}

struct DataTable: View {
    let table: ChartTable
    @Environment(\.duoTableWindow) private var window
    /// Room for "Recovery" or "10,400" on one line. More columns than fit scroll sideways, as the web's do.
    @ScaledMetric private var column = 70.0

    init(_ table: ChartTable) { self.table = table }

    var body: some View {
        ScrollView(.horizontal) {
            VStack(spacing: 0) {
                line(table.columns, head: true)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(table.rows.reversed().enumerated()), id: \.offset) { _, row in line(row, head: false) }
                    }
                }
                .frame(maxHeight: window)
                .fixedSize(horizontal: false, vertical: table.rows.count < 8)
            }
            .containerRelativeFrame(.horizontal) { width, _ in max(width, (column + 12) * CGFloat(table.columns.count) - 12) }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .monospacedDigit()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(table.columns.joined(separator: ", "))
    }

    private func line(_ cells: [String], head: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in Text(cell).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .font(head ? .app(.small, weight: .medium) : .app(.text))
            .foregroundStyle(head ? Palette.muted : Palette.ink)
            .padding(.vertical, 10)
            Hairline()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(head ? .isHeader : [])
    }
}

/// A chart with its title and the same values as a table, so nothing depends on pointing.
/// `onOpen`: the title opens more about it, such as a metric's own sheet.
struct ChartPanel<Content: View>: View {
    let title: String
    var note: String?
    var legend: ChartLegend?
    let table: ChartTable
    var onOpen: (() -> Void)?
    var bare = false
    @ViewBuilder var content: Content
    @State private var asTable = false

    var body: some View {
        Panel(title, note: note, onOpen: onOpen, bare: bare) {
            if asTable {
                DataTable(table)
            } else {
                if let legend { legend }
                content
            }
        } action: {
            ChartOrTable(title: title, asTable: $asTable)
        }
    }
}

struct ChartOrTable: View {
    let title: String
    @Binding var asTable: Bool

    var body: some View {
        Segmented("\(title): chart or table", value: $asTable, options: [.init(value: false, label: "Chart", icon: "chart.xyaxis.line"), .init(value: true, label: "Table", icon: "tablecells")])
    }
}

/// A level over a range: its latest value and average in words, the line over the person's usual, and the same as a table.
struct TrendPanel: View {
    let title: String
    let points: [Point]
    let format: (Double) -> String
    var note: String?
    var tick: TickFormat?
    var dots = false
    var from: String?
    var to: String?
    var cursor: Binding<String?>?
    var onOpen: (() -> Void)?

    var body: some View {
        let long = points.first.map { Fmt.daysBetween($0.date, points[points.count - 1].date) > 90 } ?? false
        let usual = points.contains { $0.low != nil }
        ChartPanel(title: title, note: words, legend: usual ? .usual([(points, format)]) : nil,
                   table: ChartTable(columns: ["Day", title] + (usual ? [Usual.bandName(points)] : []),
                                     rows: points.map { [Fmt.tableDate($0.date, long: long), format($0.value)] + (usual ? [Usual.text($0, format: format)] : []) }),
                   onOpen: onOpen) {
            TrendChart(points: points, format: format, tick: tick, label: "\(title) over time", from: from, to: to, cursor: cursor, dots: dots)
        }
    }

    private var words: String? {
        guard let last = points.last, let mean = points.average else { return note }
        return "\(format(last.value)) on \(Fmt.day(last.date)), \(format(mean)) on average" + (note.map { ". \($0)" } ?? "")
    }
}
