import Charts
import SwiftUI

/// One day's readings hour by hour, from GET /api/day (the web's src/charts/day.ts).
enum DayMath {
    /// The last hour to draw. A past day is complete, so it runs to 11 PM. Today stops at the latest hour that has
    /// synced, so a lagging phone doesn't read as a flat, inactive afternoon.
    static func through(date: String, today: String, asOf: Int?) -> Int? {
        guard let asOf else { return nil }
        return date < today ? 23 : min(max(asOf, 0), 23)
    }

    /// Running total by the end of each hour, through `through`. Hours without readings add nothing; later hours are nil.
    static func cumulative(_ hours: [Double?], through: Int?) -> [Double?] {
        var sum = 0.0
        return hours.enumerated().map { h, v in
            guard let through, h <= through else { return nil }
            sum += v ?? 0
            return sum
        }
    }

    /// The latest hour, at or before `through`, that has a reading.
    static func lastReading(_ hours: [Double?], through: Int?) -> Int? {
        guard let through else { return nil }
        return hours.indices.last { $0 <= through && hours[$0] != nil }
    }

    /// Lowest and highest of the values there are, or nil when there are none.
    static func extent(_ lists: [Double?]?...) -> ClosedRange<Double>? {
        let values = lists.flatMap { $0 ?? [] }.compactMap { $0 }.filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }

    /// "2 PM" (or the phone's own form) for hour 0–24; 24 is midnight at the end of the day.
    static func hourLabel(_ h: Int) -> String { hour.string(from: Date(timeIntervalSince1970: Double(h % 24) * 3600)) }

    /// "2 PM–3 PM" for the hour starting at h.
    static func hourSpan(_ h: Int) -> String { "\(hourLabel(h))–\(hourLabel(h + 1))" }

    private static let hour: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("j")
        return f
    }()

    /// The hours in runs that follow each other, so a gap in the data isn't drawn through.
    static func runs(_ values: [Double?]) -> [[Int]] {
        values.indices.filter { values[$0] != nil }.reduce(into: []) { runs, h in
            if runs.last?.last == h - 1 { runs[runs.count - 1].append(h) } else { runs.append([h]) }
        }
    }
}

/// One day, hour by hour, against the person's typical day (the web's src/charts/Day.tsx).
/// `running`: a running total (steps, energy) climbing from zero at midnight, plotted at the end of each hour, against
/// the dashed typical total by then. `hourly`: an hourly average (heart rate) at the middle of each hour, with its low
/// to high band. Only hours up to `through` are drawn.
struct DayChart: View {
    enum Kind { case running, hourly }

    let kind: Kind
    let series: DaySeries
    let through: Int?
    let format: (Double) -> String
    var tick: TickFormat?
    var height: CGFloat = 240
    var goal: (value: Double, label: String)?
    let label: String
    @State private var picked: Int?
    @State private var width: CGFloat = 340

    private var running: Bool { kind == .running }
    private var shown: [Double?] {
        running ? DayMath.cumulative(series.hours, through: through) : series.hours.enumerated().map { h, v in through.map { h <= $0 } == true ? v : nil }
    }

    private func at(_ h: Int) -> Double { running ? Double(h + 1) : Double(h) + 0.5 }

    var body: some View {
        let shown = shown
        if let through, let span = DayMath.extent(shown, series.typical, running ? nil : series.min, running ? nil : series.max, goal.map { [$0.value] }) {
            chart(shown, through: through, span: span)
        } else {
            Text(series.total == nil ? "No readings on this day." : "No hourly readings on this day.")
                .font(.app(.text)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).duoChartHeight(height)
        }
    }

    private func chart(_ shown: [Double?], through: Int, span: ClosedRange<Double>) -> some View {
        let ticks = ChartMath.niceTicks(running ? 0 : span.lowerBound, span.upperBound)
        let floor = ticks.first ?? 0, top = ticks.last ?? 1
        let write = tick ?? { v, _ in format(v) }
        // Hours with both a low and a high.
        let both = (0..<24).map { h in running || h > through || series.max?[h] == nil ? nil : series.min?[h] }
        let focus = picked ?? (running ? through : DayMath.lastReading(shown, through: through))
        let hours = width > 320 ? [0, 6, 12, 18, 24] : [0, 12, 24]
        return Chart {
            ForEach(DayMath.runs(both), id: \.first) { run in
                ForEach(run, id: \.self) { h in
                    AreaMark(x: .value("Hour", at(h)), yStart: .value("Lowest", series.min![h]!), yEnd: .value("Highest", series.max![h]!), series: .value("Part", "band\(run[0])"))
                }
                .foregroundStyle(Palette.usual)
                .interpolationMethod(.monotone)
                .accessibilityHidden(true)
            }
            if let goal {
                RuleMark(y: .value("Goal", goal.value)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4])).accessibilityHidden(true)
                    .annotation(position: .top, alignment: .leading, spacing: 2) { Text(goal.label).font(.axis).foregroundStyle(Palette.muted).padding(.leading, 4) }
            }
            line(series.typical, "typical") { _ in nil }
                .foregroundStyle(Palette.mark)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                .accessibilityHidden(true)
            line(shown, "day") { h in shown[h].map { said(h, $0) } }
                .foregroundStyle(Palette.accent)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if !running {
                ForEach(DayMath.runs(shown).filter { $0.count == 1 }, id: \.first) { run in dot(run[0], shown[run[0]]!, size: 3) }
            }
            if let picked {
                RuleMark(x: .value("Hour", at(picked))).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1)).accessibilityHidden(true)
                PointMark(x: .value("Hour", at(picked)), y: .value(label, shown[picked] ?? series.typical[picked] ?? (floor + top) / 2))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                    .annotation(position: picked >= 12 ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip(picked, shown, write, step: ticks.count > 1 ? ticks[1] - ticks[0] : 0) }
            }
            if let focus, let value = shown[focus] { dot(focus, value, size: 5) }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: 0...24)
        .chartYScale(domain: floor...top)
        .chartYAxis { ValueAxis(ticks: ticks, format: write).marks }
        .chartXAxis {
            AxisMarks(values: hours) { v in
                let h = hours[min(v.index, hours.count - 1)]
                AxisValueLabel(anchor: h == 0 ? .topLeading : h == 24 ? .topTrailing : .top) { Text(DayMath.hourLabel(h)).font(.axis).foregroundStyle(Palette.muted) }
            }
        }
        .chartScrub(Binding(get: { nil }, set: { (x: Double?) in
            guard let x else { return }
            picked = min(max(Int((running ? x - 1 : x - 0.5).rounded()), 0), through)
        }))
        .onChange(of: series.hours) { picked = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .duoChartHeight(height)
        // Room for the goal's words when its line is the top of the chart.
        .padding(.top, goal?.value == top ? 16 : 0)
        .accessibilityLabel(label)
    }

    /// A line through the hours there are. A running total starts from zero at midnight.
    private func line(_ values: [Double?], _ part: String, said: @escaping (Int) -> String?) -> some ChartContent {
        ForEach(DayMath.runs(values), id: \.first) { run in
            if running, run[0] == 0 {
                LineMark(x: .value("Hour", 0.0), y: .value(label, 0.0), series: .value("Part", "\(part)\(run[0])")).accessibilityHidden(true)
            }
            ForEach(run, id: \.self) { h in
                LineMark(x: .value("Hour", at(h)), y: .value(label, values[h]!), series: .value("Part", "\(part)\(run[0])"))
                    .accessibilityLabel(DayMath.hourSpan(h))
                    .accessibilityValue(said(h) ?? "")
            }
        }
        .interpolationMethod(.monotone)
    }

    private func dot(_ h: Int, _ value: Double, size: CGFloat) -> some ChartContent {
        PointMark(x: .value("Hour", at(h)), y: .value(label, value))
            .symbol { Circle().fill(Palette.accent).background(Circle().fill(Palette.surface).padding(-2)).frame(width: size * 2, height: size * 2) }
            .accessibilityHidden(true)
    }

    private func said(_ h: Int, _ value: Double) -> String {
        [running ? "\(format(value)) so far" : "\(format(value)) average", series.typical[h].map { "\(format($0)) \(usual)" }].compactMap { $0 }.joined(separator: ", ")
    }

    private var usual: String { running ? "usual by then" : "usual" }

    private func tip(_ h: Int, _ shown: [Double?], _ write: TickFormat, step: Double) -> some View {
        ChartTip {
            Text(DayMath.hourSpan(h)).foregroundStyle(Palette.muted)
            if running {
                TipRow(value: format(shown[h] ?? 0), label: "so far")
                TipRow(value: format(series.hours[h] ?? 0), label: "this hour")
            } else if let value = shown[h] {
                TipRow(value: format(value), label: "average")
                if let low = series.min?[h], let high = series.max?[h] { TipRow(value: "\(write(low, step)) to \(format(high))", label: "lowest to highest") }
            } else {
                TipRow(value: "No reading")
            }
            if let typical = series.typical[h] { TipRow(value: format(typical), label: usual) }
        }
    }
}
