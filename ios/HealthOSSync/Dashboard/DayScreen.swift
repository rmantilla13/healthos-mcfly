import Charts
import SwiftUI

// shortcut: what the old metric sheet still uses of the old Day page, until its port is merged and deletes this.

// MARK: - Metrics and day math (src/charts/day.ts)

enum HoursKind {
    /// A running total climbing from zero at midnight, plotted at the end of each hour (steps, energy).
    case running
    /// An hourly average at the middle of each hour, with its low–high band (heart rate).
    case hourly
}

struct HourMetric {
    let title: String
    let kind: HoursKind
    let unit: String
    let color: Color

    func format(_ v: Double) -> String { "\(Fmt.number(v)) \(unit)" }
    func axis(_ v: Double) -> String { kind == .running ? Fmt.compact(v) : Fmt.number(v) }

    static let steps = HourMetric(title: "Steps", kind: .running, unit: "steps", color: Palette.accent)
    static let energy = HourMetric(title: "Active energy", kind: .running, unit: "kcal", color: Palette.data2)
    static let heart = HourMetric(title: "Heart rate", kind: .hourly, unit: "bpm", color: Palette.data2)
}

private extension DayMath {
    /// Clean axis ticks: 1, 2, 2.5 or 5 times a power of ten (niceTicks in src/charts/core.tsx).
    static func ticks(_ lo: Double, _ hi: Double, count: Double = 4) -> [Double] {
        var lo = lo, hi = hi
        if lo == hi { lo -= 1; hi += 1 }
        let raw = (hi - lo) / count
        let pow = Foundation.pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * pow }.first { $0 >= raw } ?? raw
        var out: [Double] = []
        var t = floor(lo / step) * step
        while t <= hi + step * 0.001 {
            out.append((t * 1e10).rounded() / 1e10)
            t += step
        }
        if let last = out.last, last < hi { out.append(last + step) }
        return out
    }

    /// "14:00"; 24 is the midnight that ends the day.
    static func clock(_ h: Int) -> String { String(format: "%02d:00", h) }
    static func by(_ h: Int) -> String { h >= 24 ? "midnight" : clock(h) }
    /// "14:00–15:00" for the hour starting at h.
    static func span(_ h: Int) -> String { "\(clock(h))–\(clock(h + 1))" }
}

/// What one metric's day says: the line to draw and the headline (the web DayCard's value and note).
struct DayReading {
    let through: Int?
    /// Running totals or hourly averages, nil after `through`.
    let shown: [Double?]
    let value: Double?
    let note: String

    init(metric: HourMetric, series: DaySeries, data: DayData) {
        let through = DayMath.through(date: data.date, today: data.today, asOf: data.asOf)
        let isToday = data.date >= data.today
        self.through = through
        switch metric.kind {
        case .running: shown = DayMath.cumulative(series.hours, through: through)
        case .hourly: shown = series.hours.enumerated().map { h, v in through.map { h <= $0 } == true ? v : nil }
        }

        guard let through else {
            if metric.kind == .running, let total = series.total {
                // No hours for this day (the phone didn't sync it), but the day has a count, as Today shows it.
                value = total.value
                note = "\(isToday ? "so far" : "whole day")\(total.source == "whoop" ? ", from WHOOP" : "") · no hourly readings"
            } else {
                value = nil
                note = "No readings on this day"
            }
            return
        }
        switch metric.kind {
        case .running:
            let soFar = shown[through] ?? 0
            if let total = series.total, total.source == "whoop", total.value > soFar {
                // WHOOP counted clearly more than the phone or Watch did: that's the day's figure, as on Today; the
                // hours (WHOOP has none) are the phone's or Watch's share of it.
                value = total.value
                note = "\(isToday ? "so far" : "whole day"), from WHOOP · hourly line from iPhone or Apple Watch (\(metric.format(soFar)))"
            } else {
                value = soFar
                var n = isToday ? "by \(DayMath.by(through + 1))" : "whole day"
                if let typical = series.typical[through] { n += " · typical \(isToday ? "by now " : "")\(metric.format(typical))" }
                note = n
            }
        case .hourly:
            guard let h = DayMath.lastReading(series.hours, through: through), let v = series.hours[h] else {
                value = nil
                note = "No readings on this day"
                return
            }
            let upTo = { (l: [Double?]?) in Array((l ?? []).prefix(through + 1)) }
            let range = DayMath.extent(upTo(series.min), upTo(series.max)) ?? DayMath.extent(upTo(series.hours))
            value = v
            var n = "\(DayMath.span(h)) average"
            if let range { n += " · \(isToday ? "today" : "that day") \(metric.axis(range.lowerBound))–\(metric.format(range.upperBound))" }
            note = n
        }
    }
}

// MARK: - Cards and chart

/// One metric's day on DayScreen: headline, the chart you can scrub, and the legend.
private struct HoursCard: View {
    let metric: HourMetric
    let series: DaySeries
    let data: DayData
    var goal: Double?

    var body: some View {
        let reading = DayReading(metric: metric, series: series, data: data)
        let dayLabel = data.date >= data.today ? "Today" : Fmt.day(data.date, "EEEMMMd")
        VStack(alignment: .leading, spacing: 6) {
            Text(metric.title).font(.app(.text, weight: .medium)).foregroundStyle(Palette.muted)
            Text(reading.value.map(metric.format) ?? "—").font(.app(.reading, weight: .semibold)).foregroundStyle(Palette.ink).monospacedDigit()
            Text(reading.note).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if reading.through != nil, DayMath.extent(reading.shown, series.typical) != nil {
                HoursChart(metric: metric, series: series, reading: reading, goal: goal, label: "\(metric.title) by hour, \(dayLabel)")
                    .duoChartHeight(200)
                    .padding(.top, 6)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { legend(dayLabel) }
                    VStack(alignment: .leading, spacing: 4) { legend(dayLabel) }
                }
            } else {
                Text(series.total != nil ? "No hourly readings on this day" : "No readings on this day")
                    .font(.app(.small)).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .card()
    }

    @ViewBuilder private func legend(_ dayLabel: String) -> some View {
        LegendKey(color: metric.color, dashed: false, label: dayLabel)
        LegendKey(color: Palette.muted, dashed: true, label: "Typical (median of the last 30 days)")
    }
}

private struct LegendKey: View {
    let color: Color
    let dashed: Bool
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 1))
                p.addLine(to: CGPoint(x: 16, y: 1))
            }
            .stroke(color, style: StrokeStyle(lineWidth: dashed ? 1.25 : 2, lineCap: .round, dash: dashed ? [3, 3] : []))
            .frame(width: 16, height: 2)
            Text(label).font(.app(.small)).foregroundStyle(Palette.muted).lineLimit(1)
        }
    }
}

private struct HourPoint: Identifiable {
    let x: Double
    let y: Double
    let run: Int
    var id: String { "\(run)|\(x)" }
}

private struct BandPoint: Identifiable {
    let x: Double
    let lo: Double
    let hi: Double
    let run: Int
    var id: String { "\(run)|\(x)" }
}

/// The day against the dashed typical day (src/charts/Day.tsx DayChart). `compact` is Today's mini version: no axes,
/// no goal and no scrubbing. Vitals and Body draw a day with it too.
struct HoursChart: View {
    let metric: HourMetric
    let series: DaySeries
    let reading: DayReading
    var goal: Double?
    var compact = false
    var label = ""
    @State private var selectedX: Double?

    private var running: Bool { metric.kind == .running }

    /// Each point sits at the end of its hour for a running total, in the middle of it for an average.
    private func x(_ h: Int) -> Double { running ? Double(h + 1) : Double(h) + 0.5 }

    /// Runs of consecutive hours with values, so a gap isn't drawn through. Running totals start at zero at midnight.
    private func points(_ values: [Double?]) -> [HourPoint] {
        var out: [HourPoint] = []
        var run = 0
        var open = false
        for (h, v) in values.enumerated() {
            guard let v else {
                if open { run += 1 }
                open = false
                continue
            }
            if !open, running, h == 0 { out.append(HourPoint(x: 0, y: 0, run: run)) }
            out.append(HourPoint(x: x(h), y: v, run: run))
            open = true
        }
        return out
    }

    private var band: [BandPoint] {
        guard !running, let lo = series.min, let hi = series.max, let through = reading.through else { return [] }
        var out: [BandPoint] = []
        var run = 0
        for h in 0...through {
            if let a = lo[h], let b = hi[h] {
                out.append(BandPoint(x: x(h), lo: a, hi: b, run: run))
            } else {
                run += 1
            }
        }
        // A one-hour band has no width to fill.
        let counts = Dictionary(grouping: out, by: \.run).mapValues(\.count)
        return out.filter { counts[$0.run, default: 0] > 1 }
    }

    /// The hour picked by scrubbing, snapped and kept within what's drawn.
    private var picked: Int? {
        guard let s = selectedX, let through = reading.through else { return nil }
        let h = running ? Int((s - 1).rounded()) : Int(s.rounded(.down))
        return min(max(h, 0), through)
    }

    var body: some View {
        let line = points(reading.shown)
        let typical = points(series.typical)
        let bandPoints = band
        let span = DayMath.extent(reading.shown, series.typical, bandPoints.map(\.lo), bandPoints.map(\.hi), goal.map { [$0] } ?? [])
        let ticks = span.map { DayMath.ticks(running ? 0 : $0.lowerBound, $0.upperBound) } ?? [0, 1]
        let domain = (ticks.first ?? 0)...max((ticks.last ?? 1), (ticks.first ?? 0) + 1)
        let lineRuns = Dictionary(grouping: line, by: \.run).mapValues(\.count)
        let endH = running ? reading.through : DayMath.lastReading(reading.shown, through: reading.through)
        let focus = picked ?? endH

        Chart {
            if let goal, !compact {
                RuleMark(y: .value("Goal", goal))
                    .foregroundStyle(Palette.accent.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    // Left, where the running total is still low: on the right it would sit on the line's end.
                    .annotation(position: .top, alignment: .leading) {
                        Text("Goal \(Fmt.compact(goal))").font(.app(.small)).foregroundStyle(Palette.accent)
                    }
            }
            ForEach(bandPoints) { p in
                AreaMark(x: .value("Hour", p.x), yStart: .value("Low", p.lo), yEnd: .value("High", p.hi), series: .value("Part", "band \(p.run)"))
                    .foregroundStyle(metric.color.opacity(0.16))
                    .interpolationMethod(.monotone)
            }
            ForEach(typical) { p in
                LineMark(x: .value("Hour", p.x), y: .value("Typical", p.y), series: .value("Part", "typical \(p.run)"))
                    .foregroundStyle(Palette.muted.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.25, dash: [4, 4]))
                    .interpolationMethod(.monotone)
            }
            if running {
                ForEach(line) { p in
                    AreaMark(x: .value("Hour", p.x), yStart: .value("Base", domain.lowerBound), yEnd: .value(metric.title, p.y), series: .value("Part", "area \(p.run)"))
                        .foregroundStyle(metric.color.opacity(0.1))
                        .interpolationMethod(.monotone)
                }
            }
            ForEach(line) { p in
                if lineRuns[p.run, default: 0] > 1 {
                    LineMark(x: .value("Hour", p.x), y: .value(metric.title, p.y), series: .value("Part", "day \(p.run)"))
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                } else {
                    PointMark(x: .value("Hour", p.x), y: .value(metric.title, p.y))
                        .foregroundStyle(metric.color)
                        .symbolSize(28)
                }
            }
            if let p = picked {
                RuleMark(x: .value("Hour", x(p)))
                    .foregroundStyle(Palette.muted.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { tooltip(p) }
            }
            if let h = focus, let v = reading.shown[h] {
                PointMark(x: .value("Hour", x(h)), y: .value(metric.title, v))
                    .foregroundStyle(metric.color)
                    .symbolSize(compact ? 30 : 50)
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: domain)
        .modifier(HoursAxes(compact: compact, ticks: ticks, format: metric.axis, selectedX: $selectedX))
        .accessibilityLabel(label)
        .accessibilityValue("\(reading.value.map(metric.format) ?? "No readings"). \(reading.note)")
        .accessibilityHidden(compact)
    }

    private func tooltip(_ h: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(DayMath.span(h)).font(.app(.small)).foregroundStyle(Palette.muted)
            if running {
                Text("\(metric.format(reading.shown[h] ?? 0)) so far").font(.app(.small, weight: .semibold))
                Text("\(metric.format(series.hours[h] ?? 0)) this hour").font(.app(.small))
            } else if let v = reading.shown[h] {
                Text("\(metric.format(v)) average").font(.app(.small, weight: .semibold))
                if let lo = series.min?[h], let hi = series.max?[h] {
                    Text("range \(metric.axis(lo))–\(metric.format(hi))").font(.app(.small))
                }
            } else {
                Text("No reading").font(.app(.small, weight: .semibold))
            }
            if let t = series.typical[h] {
                Text("typical\(running ? " by then" : "") \(metric.format(t))").font(.app(.small)).foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Palette.hover, in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(Palette.ink)
    }
}

/// Hour axis and value axis with scrubbing, or nothing at all for the compact chart.
private struct HoursAxes: ViewModifier {
    let compact: Bool
    let ticks: [Double]
    let format: (Double) -> String
    @Binding var selectedX: Double?

    @ViewBuilder func body(content: Content) -> some View {
        if compact {
            content
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
        } else {
            content
                .chartXSelection(value: $selectedX)
                .chartYAxis {
                    AxisMarks(position: .leading, values: ticks) { v in
                        AxisGridLine().foregroundStyle(Palette.line)
                        AxisValueLabel { if let n = v.as(Double.self) { Text(format(n)) } }.font(.axis)
                    }
                }
                // Labels sit just after their hour, as in Health; the day's end needs none.
                .chartXAxis {
                    AxisMarks(values: [0.0, 6, 12, 18]) { v in
                        AxisTick().foregroundStyle(Palette.line)
                        AxisValueLabel { Text(DayMath.clock(Int(v.as(Double.self) ?? 0))) }.font(.axis)
                            .foregroundStyle(Palette.muted)
                    }
                }
        }
    }
}
