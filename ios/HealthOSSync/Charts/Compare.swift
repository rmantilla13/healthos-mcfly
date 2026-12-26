import Charts
import SwiftUI

/// Two signals side by side (the web's src/charts/compare.ts): the days that have both, whether one tends to be higher
/// when the other is, and the sentence that says so. It never says why: two things can move together because of a third.
enum Comparing {
    struct Pair: Identifiable, Equatable {
        let date: String
        let x: Double
        let y: Double
        var id: String { date }
    }

    enum Pattern { case few, none, higher, lower }

    static let minDays = 14

    /// The days both were measured, oldest first. `later` takes the second one's reading from the day after.
    static func pairs(_ a: [Point], _ b: [Point], later: Bool) -> [Pair] {
        let second = Dictionary(b.map { ($0.date, $0.value) }) { _, last in last }
        return a.compactMap { p in second[later ? Day.add(p.date, 1) : p.date].map { Pair(date: p.date, x: p.value, y: $0) } }
    }

    /// Each value's place from lowest to highest; equal values share the middle of theirs.
    private static func places(_ values: [Double]) -> [Double] {
        let sorted = values.sorted()
        return values.map { v in Double(sorted.firstIndex(of: v)! + sorted.lastIndex(of: v)!) / 2 }
    }

    /// Whether the second tends to be higher or lower when the first is high. It goes by place rather than size
    /// (Spearman's correlation), so one wild day can't make a pattern, and it has to be both strong enough to see (0.3)
    /// and unlikely to be luck for that many days (2 over their square root).
    static func pattern(_ pairs: [Pair]) -> Pattern {
        let n = Double(pairs.count)
        if pairs.count < minDays { return .few }
        let xs = places(pairs.map(\.x)), ys = places(pairs.map(\.y)), middle = (n - 1) / 2
        let sum = { (a: [Double], b: [Double]) in zip(a, b).reduce(0) { $0 + ($1.0 - middle) * ($1.1 - middle) } }
        let size = (sum(xs, xs) * sum(ys, ys)).squareRoot()
        let r = size == 0 ? 0 : sum(xs, ys) / size
        return abs(r) < max(0.3, 2 / n.squareRoot()) ? .none : r > 0 ? .higher : .lower
    }

    /// A signal running high, as it reads after "On days with".
    private static let more = ["sleep_hours": "more sleep", "resting_hr": "a higher resting heart rate", "resp_rate": "a higher breathing rate",
                               "temperature": "a higher temperature", "strain": "more strain", "steps": "more steps"]

    static func sentence(_ a: Signal, _ b: Signal, _ pairs: [Pair], later: Bool) -> String {
        let way: String
        switch pattern(pairs) {
        case .few: return "Needs at least \(minDays) days with both (this range has \(pairs.count))"
        case .none: return "No clear pattern in \(pairs.count) days"
        case .higher: way = b.id == "sleep_hours" ? "longer" : "higher"
        case .lower: way = b.id == "sleep_hours" ? "shorter" : "lower"
        }
        return "\(later ? "The day after" : "On days with") \(more[a.id] ?? "higher \(a.inline)"), your \(b.inline) tended to be \(way) (\(pairs.count) days)"
    }
}

/// Two signals against each other: a dot for each day that has both. Tap near one to read it.
struct CompareChart: View {
    struct Axis {
        let name: String
        let unit: String
        let format: (Double) -> String
        let tick: TickFormat
        var named: String { unit.isEmpty ? name : "\(name) (\(unit))" }
    }

    let pairs: [Comparing.Pair]
    let x: Axis
    let y: Axis
    let later: Bool
    @State private var picked: String?

    private func said(_ p: Comparing.Pair) -> String { later ? "\(Fmt.day(p.date)), then \(Fmt.day(Day.add(p.date, 1)))" : Fmt.day(p.date, "EEEMMMdyyyy") }

    var body: some View {
        if !pairs.isEmpty {
            let xs = ChartMath.niceTicks(pairs.map(\.x).min()!, pairs.map(\.x).max()!, count: 3), ys = ChartMath.niceTicks(pairs.map(\.y).min()!, pairs.map(\.y).max()!)
            let on = pairs.first { $0.date == picked }
            VStack(alignment: .leading, spacing: 6) {
                Text(y.named).font(.axis).foregroundStyle(Palette.muted).accessibilityHidden(true)
                Chart {
                    if let on {
                        ForEach([0, 1], id: \.self) { leg in
                            LineMark(x: .value(x.name, leg == 0 ? xs[0] : on.x), y: .value(y.name, on.y), series: .value("Cross", "across"))
                            LineMark(x: .value(x.name, on.x), y: .value(y.name, leg == 0 ? ys[0] : on.y), series: .value("Cross", "up"))
                        }
                        .foregroundStyle(Palette.mark)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .accessibilityHidden(true)
                    }
                    ForEach(pairs) { p in
                        PointMark(x: .value(x.name, p.x), y: .value(y.name, p.y))
                            .symbol { Circle().fill(Palette.accent).background(Circle().fill(Palette.surface).padding(-1)).frame(width: p == on ? 13 : 10, height: p == on ? 13 : 10) }
                            .opacity(on != nil && on != p ? 0.45 : 1)
                            .accessibilityLabel(said(p))
                            .accessibilityValue("\(x.name) \(x.format(p.x)), \(y.name) \(y.format(p.y))")
                    }
                    if let on {
                        PointMark(x: .value(x.name, on.x), y: .value(y.name, on.y))
                            .foregroundStyle(.clear)
                            .accessibilityHidden(true)
                            .annotation(position: on.x * 2 > xs[0] + xs[xs.count - 1] ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartTip {
                                    TipRow(value: x.format(on.x), label: x.name)
                                    TipRow(value: y.format(on.y), label: y.name)
                                    Text(said(on)).foregroundStyle(Palette.muted)
                                }
                            }
                    }
                }
                .chartLegend(.hidden)
                .chartXScale(domain: xs[0]...xs[xs.count - 1], range: .plotDimension(padding: 8))
                .chartYScale(domain: ys[0]...ys[ys.count - 1])
                .chartYAxis { ValueAxis(ticks: ys, format: y.tick).marks }
                .chartXAxis {
                    AxisMarks(values: xs) { v in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                        AxisValueLabel { Text(x.tick(v.as(Double.self) ?? 0, xs.count > 1 ? xs[1] - xs[0] : 0)).font(.axis).monospacedDigit().foregroundStyle(Palette.muted) }
                    }
                }
                .chartOverlay { chart in
                    GeometryReader { geo in
                        Color.clear.contentShape(Rectangle()).onTapGesture { at in
                            guard let plot = chart.plotFrame.map({ geo[$0] }) else { return }
                            let far = { (p: Comparing.Pair) in hypot((chart.position(forX: p.x) ?? 0) + plot.minX - at.x, (chart.position(forY: p.y) ?? 0) + plot.minY - at.y) }
                            picked = pairs.min { far($0) < far($1) }?.date
                        }
                    }
                    .accessibilityHidden(true)
                }
                .onChange(of: pairs) { picked = nil }
                .duoChartHeight(270)
                .accessibilityLabel("\(x.name) and \(y.name): a dot for each of \(pairs.count) days")
                Text(x.named).font(.axis).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, alignment: .trailing).accessibilityHidden(true)
            }
        }
    }
}
