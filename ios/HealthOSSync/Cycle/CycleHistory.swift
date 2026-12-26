import Charts
import SwiftUI

// The cycles before this one (src/components/cycle/History.tsx): how long they were, the temperature through them, and
// what tends to come when.

// MARK: How long they were

struct CycleLengths: View {
    let data: CycleData
    let units: Units

    /// One whose period was logged long ago isn't a cycle this long: the ones since weren't logged.
    static func recent(_ d: CycleData) -> [CycleData.History] { Array(d.history.filter { $0.end != nil || d.noEstimate != "stale" }.suffix(6)) }

    var body: some View {
        let recent = Self.recent(data)
        let deviations = (data.insights?.deviations ?? []).compactMap(CycleWords.deviation)
        let items = stats
        Panel(data.stats?.cycleDays.map { "Your cycles usually last \(CycleWords.plural($0, "day"))" } ?? "Your cycles", note: "\(CycleWords.plural(data.periods.count, "period")) logged") {
            if !items.isEmpty { Stats(items: items) }
            if !recent.isEmpty { lengths(recent) }
            if !deviations.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(deviations, id: \.self) { Text($0).font(.app(.text)).foregroundStyle(Palette.ink) }
                    Text("That’s outside the ranges doctors usually see (FIGO). It’s often nothing, but worth mentioning to one if it goes on.").font(.app(.small)).foregroundStyle(Palette.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .inset()
            }
        }
    }

    private var stats: [Stats.Item] {
        guard let s = data.stats else { return [] }
        var items: [Stats.Item] = []
        if let a = s.shortest, let b = s.longest, a != b { items.append(.init(name: "Shortest to longest", value: "\(a) to \(b)", unit: "days", note: s.regular.map { $0 ? "Regular" : "Not regular" })) }
        if let n = s.periodDays { items.append(.init(name: "Period", value: "\(n)", unit: n == 1 ? "day" : "days")) }
        if let n = s.lutealDays { items.append(.init(name: "Ovulation to next period", value: "\(n)", unit: n == 1 ? "day" : "days")) }
        return items
    }

    private func lengths(_ recent: [CycleData.History]) -> some View {
        let longest = max(1, recent.map(\.days).max() ?? 1)
        return ChartPanel(title: recent.count > 1 ? "The last \(recent.count), side by side" : recent[0].end != nil ? "The last one" : "This cycle so far",
                         legend: ChartLegend([.init(label: "Period", color: Palette.data3), .init(label: "Other days", color: Palette.line)]
                             + (recent.contains { $0.ovulation != nil } ? [.init(label: "After ovulation", color: Palette.accent)] : [])),
                         table: ChartTable(columns: ["Started", "Days", "Period days", "Ovulation", "Temperature"], rows: recent.map { c in
                             [Fmt.day(c.start), c.end != nil ? "\(c.days)" : "\(c.days) so far", c.periodDays.map(String.init) ?? "–",
                              c.ovulation.map { "Day \(c.follicularDays ?? 0)\($0.basis == "lh_test" ? " (LH test)" : "")" } ?? "Not found",
                              c.temperature?.rise.map { CycleWords.change($0, units) } ?? "No rise found"]
                         }), bare: true) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(recent) { c in
                    GridRow {
                        Text(Fmt.day(c.start)).foregroundStyle(Palette.muted)
                        CycleLengthBar(cycle: c, longest: longest)
                        Text("\(CycleWords.plural(c.days, "day"))\(c.end == nil ? " so far" : "")").foregroundStyle(Palette.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.app(.small))
            .monospacedDigit()
        }
    }
}

/// One cycle's days: the period, the rest, and after ovulation when it was found.
private struct CycleLengthBar: View {
    let cycle: CycleData.History
    let longest: Int

    var body: some View {
        let period = min(cycle.periodDays ?? 0, cycle.days)
        let after = cycle.follicularDays.map { max(0, cycle.days - max($0, period)) } ?? 0
        let parts = [(period, Palette.data3), (cycle.days - period - after, Palette.line), (after, Palette.accent)].filter { $0.0 > 0 }
        GeometryReader { geo in
            let gaps = CGFloat(max(0, parts.count - 1)) * 2
            let day = max(0, geo.size.width - gaps) / CGFloat(longest)
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in Rectangle().fill(part.1).frame(width: day * CGFloat(part.0)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: 12)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: Temperature

struct CycleTemperature: View {
    let data: CycleData
    let units: Units
    /// Kept by its first day, so logging a new period moves on to that cycle unless another was chosen.
    @State private var start: String?

    var body: some View {
        let history = data.history
        let index = history.firstIndex { $0.start == start } ?? history.count - 1
        let cycle = history[index]
        let inCycle = data.temperatures.filter { $0.date >= cycle.start && $0.date <= (cycle.end ?? data.today) }
        let source = cycle.temperature?.source
        let others = CycleWords.source.filter { s in s.key != source && inCycle.contains { $0.source == s.key } }.map(\.label)
        let name = cycle.end.map { CycleWords.span(cycle.start, $0) } ?? "This cycle"
        Panel("Temperature through your cycle", note: "It rises a little after ovulation and stays up until the next period.") {
            if !data.temperatures.isEmpty, history.count > 1 {
                HStack(spacing: 0) {
                    IconButton("chevron.left", "The cycle before") { start = history[index - 1].start }.disabled(index <= 0)
                    Text(name).font(.app(.text)).foregroundStyle(Palette.ink).multilineTextAlignment(.center)
                    IconButton("chevron.right", "The cycle after") { start = history[index + 1].start }.disabled(index >= history.count - 1)
                }
                .padding(.leading, -12)
            }
            if let source, inCycle.contains(where: { $0.source == source }) {
                CycleTemperatureChart(data: data, units: units, index: index, name: name, title: found(cycle)).id(cycle.start)
            } else {
                Text("No temperatures in this cycle. Wear an Apple Watch (Series 8 or later) or a WHOOP to sleep and each night’s shows here, or log a thermometer reading when you wake.")
                    .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let source {
                Text("In \(units.temp(0).unit) above or below your own usual level, from your \(CycleWords.label(source, in: CycleWords.readings))."
                    + (others.isEmpty ? "" : " Also recorded: \(others.joined(separator: " and ")). Each cycle uses the device that covered it best, because devices read at different levels."))
                    .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func found(_ c: CycleData.History) -> String {
        let around = c.ovulation.map { Fmt.day($0.date) } ?? ""
        switch c.status {
        case "confirmed":
            let rise = c.temperature?.rise.flatMap { $0 == 0 ? nil : " about \(Fmt.number(units.tempDelta($0).value, 2))\(units.temp(0).unit)" } ?? ""
            return "It rose\(rise) after ovulation, around \(around)"
        case "lh_test": return "No lasting rise. A positive LH test puts ovulation around \(around)"
        case "waiting": return "No lasting rise yet"
        case "not_found": return "No lasting rise"
        default: return "Too few readings to look for a rise"
        }
    }
}

private struct CycleTemperatureChart: View {
    let data: CycleData
    let units: Units
    let index: Int
    let name: String
    let title: String
    @State private var picked: Int?
    @State private var width: CGFloat = 340

    private struct Reading: Identifiable {
        let t: CycleData.Temperature
        let day: Int
        let change: Double
        var id: Int { day }
    }

    private struct Phase: Identifiable {
        let day: Int
        let date: String
        let what: CycleDayIs
        var id: Int { day }
    }

    private func readings(_ c: CycleData.History, _ source: String) -> [Reading] {
        data.temperatures.filter { $0.source == source && $0.date >= c.start && $0.date <= (c.end ?? data.today) }
            .map { Reading(t: $0, day: Fmt.daysBetween(c.start, $0.date) + 1, change: units.tempDelta($0.deviation).value) }
    }

    var body: some View {
        let cycle = data.history[index]
        let source = cycle.temperature?.source ?? ""
        let read = CycleDayReader(data)
        let points = readings(cycle, source)
        // Only cycles from the same device can lie over each other.
        let earlier = data.history[max(0, index - 5)..<index].filter { $0.temperature?.source == source }.map { readings($0, source).filter { $0.t.excluded == nil } }
        let next = cycle.end == nil ? data.shownEstimate?.nextPeriod.date : nil
        let span = max(14, next.map { Fmt.daysBetween(cycle.start, $0) } ?? cycle.days, points.last?.day ?? 1)
        let phases = (1...span).map { Phase(day: $0, date: Day.add(cycle.start, $0 - 1), what: read(Day.add(cycle.start, $0 - 1))) }.filter { $0.what.kind != .start }
        let tests = data.days.filter { $0.ovulationTest == "lh_surge" && $0.day.date >= cycle.start && $0.day.date <= (cycle.end ?? data.today) }.map { Fmt.daysBetween(cycle.start, $0.day.date) + 1 }
        let cover = cycle.temperature?.coverline.map { units.tempDelta($0).value }
        let noted = { (r: Reading) -> [String] in
            [r.t.excluded.map { $0 == "disturbed" ? "Left out: marked as possibly off" : "Left out: far from the ones around it" }, tests.contains(r.day) ? "Positive LH test" : nil].compactMap { $0 } + read(r.t.date).words
        }
        ChartPanel(title: title,
                  legend: ChartLegend([.init(label: name, color: Palette.ink, kind: .line)]
                      + (earlier.isEmpty ? [] : [.init(label: earlier.count > 1 ? "The \(earlier.count) cycles before" : "The cycle before", color: Palette.mark, kind: .line)])
                      + (cover == nil ? [] : [.init(label: "Cover line, which a rise has to pass", color: Palette.mark, kind: .dash)])
                      + CycleStrip.legend(phases.map(\.what)).items),
                  table: ChartTable(columns: ["Date", "Day", "Temperature", "Against your usual", "Noted"], rows: points.map {
                      [Fmt.day($0.t.date), "\($0.day)", CycleWords.temperature($0.t.value, units), CycleWords.change($0.t.deviation, units), noted($0).joined(separator: ", ")]
                  }), bare: true) {
            chart(points: points, earlier: earlier, phases: phases, tests: tests, cover: cover, ovulation: cycle.ovulation.map { Fmt.daysBetween(cycle.start, $0.date) + 1 }, span: span, noted: noted)
            if !tests.isEmpty || points.contains(where: { $0.t.excluded != nil }) {
                Text([tests.isEmpty ? nil : "LH marks a positive LH test.", points.contains { $0.t.excluded != nil } ? "A hollow dot is a reading left out of the search for a rise." : nil].compactMap { $0 }.joined(separator: " "))
                    .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chart(points: [Reading], earlier: [[Reading]], phases: [Phase], tests: [Int], cover: Double?, ovulation: Int?, span: Int, noted: @escaping (Reading) -> [String]) -> some View {
        let length = max(span, earlier.compactMap { $0.last?.day }.max() ?? 0)
        let all = points.map(\.change) + earlier.flatMap { $0.map(\.change) }
        // Room for a rise even before there's one, so a few early readings don't look like big swings.
        let ticks = ChartMath.niceTicks(min(all.min() ?? 0, units.tempDelta(-0.2).value), max(all.max() ?? 0, cover ?? 0, units.tempDelta(0.4).value))
        let low = ticks.first ?? 0, high = ticks.last ?? 1
        let digits = ChartMath.stepDigits(ticks.count > 1 ? ticks[1] - ticks[0] : nil)
        // The phases have a strip of their own under the plot, a little apart from it.
        let unit = (high - low) / 220
        let step = max(1, (width - 40) / CGFloat(length))
        let weeks = Int((Double(length) / 7 / Double(max(3, Int(width / 60)))).rounded(.up))
        let at = points.first { $0.day == picked }
        return Chart {
            ForEach(phases) { p in
                if let kind = p.what.kind {
                    RectangleMark(x: .value("Day", Double(p.day)), yStart: .value("From", low - 14 * unit), yEnd: .value("To", low - 8 * unit), width: .fixed(max(2, step - 2)))
                        .foregroundStyle(kind.color.color.opacity(p.date > data.today ? 0.6 : 1))
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .accessibilityHidden(true)
                }
            }
            ForEach(Array(earlier.enumerated()), id: \.offset) { i, run in
                ForEach(run) { LineMark(x: .value("Day", Double($0.day)), y: .value("Temperature", $0.change), series: .value("Cycle", "before\(i)")) }
                    .foregroundStyle(Palette.mark.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1.25))
                    .interpolationMethod(.monotone)
                    .accessibilityHidden(true)
            }
            if let cover { RuleMark(y: .value("Cover line", cover)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4])).accessibilityHidden(true) }
            if let ovulation {
                RuleMark(x: .value("Day", Double(ovulation)), yStart: .value("From", low - 14 * unit), yEnd: .value("To", high)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                PointMark(x: .value("Day", Double(ovulation)), y: .value("Temperature", high))
                    .symbol { Text("Ovulation").font(.axis).foregroundStyle(Palette.muted).padding(.horizontal, 4).background(Palette.surface).fixedSize() }
                    .accessibilityHidden(true)
            }
            ForEach(tests, id: \.self) { day in
                PointMark(x: .value("Day", Double(day)), y: .value("Temperature", low + 8 * unit))
                    .symbol { Text("LH").font(.axis).foregroundStyle(Palette.muted).padding(.horizontal, 2).background(Palette.surface) }
                    .accessibilityHidden(true)
            }
            ForEach(points.filter { $0.t.excluded == nil }) { LineMark(x: .value("Day", Double($0.day)), y: .value("Temperature", $0.change), series: .value("Cycle", "this")) }
                .foregroundStyle(Palette.ink)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
                .accessibilityHidden(true)
            ForEach(points) { p in
                PointMark(x: .value("Day", Double(p.day)), y: .value("Temperature", p.change))
                    .symbol {
                        let out = p.t.excluded != nil
                        Circle().fill(out ? Palette.surface : Palette.ink).overlay(Circle().stroke(out ? Palette.mark : Palette.surface, lineWidth: 1.5))
                            .frame(width: p.day == picked ? 10 : 6, height: p.day == picked ? 10 : 6)
                    }
                    .accessibilityLabel("Day \(p.day), \(Fmt.day(p.t.date))")
                    .accessibilityValue(([CycleWords.temperature(p.t.value, units), "\(CycleWords.change(p.t.deviation, units)) from your usual"] + noted(p)).joined(separator: ", "))
            }
            if let at {
                PointMark(x: .value("Day", Double(at.day)), y: .value("Temperature", at.change))
                    .symbol { Color.clear.frame(width: 1, height: 1) }
                    .annotation(position: at.day * 2 > length ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip {
                            Text("Day \(at.day), \(Fmt.day(at.t.date))").font(.app(.small, weight: .semibold))
                            TipRow(value: CycleWords.temperature(at.t.value, units), label: "\(CycleWords.change(at.t.deviation, units)) from your usual")
                            ForEach(noted(at), id: \.self) { Text($0) }
                        }
                        .fixedSize()
                    }
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: 0.5...Double(length) + 0.5)
        .chartYScale(domain: (low - 16 * unit)...high)
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                AxisValueLabel { Text(Fmt.signed(value.as(Double.self) ?? 0, digits)).font(.axis).monospacedDigit().foregroundStyle(Palette.muted) }
            }
        }
        .chartXAxis {
            AxisMarks(values: (1...length).filter { $0 == 1 || $0 % (7 * weeks) == 0 }.map(Double.init)) { value in
                AxisValueLabel(anchor: value.index == 0 ? .topLeading : .top) {
                    let day = Int(value.as(Double.self) ?? 1)
                    Text(day == 1 ? "Day 1" : "\(day)").font(.axis).foregroundStyle(Palette.muted)
                }
            }
        }
        .chartScrub(Binding(get: { nil }, set: { (x: Double?) in if let x { picked = points.min { abs(Double($0.day) - x) < abs(Double($1.day) - x) }?.day } }))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.top, ovulation == nil ? 0 : 8)
        .duoChartHeight(280)
        .accessibilityLabel("Temperature by day of the cycle, \(name). \(title).")
    }
}

// MARK: Patterns

struct CyclePatterns: View {
    let insights: CycleData.Insights?
    let units: Units

    /// "Heart rate variability is 6 ms lower after ovulation", and the two levels.
    static func body(_ b: CycleData.Insights.Body, _ units: Units) -> (title: String, note: String)? {
        guard let (name, digits) = ["resting_hr": ("Resting heart rate", 1), "hrv": ("Heart rate variability", 0), "temperature": ("Temperature", 2)][b.metric] else { return nil }
        let warm = b.metric == "temperature"
        let value = { (v: Double) in warm ? CycleWords.change(v, units) : "\(Fmt.number(v, digits)) \(b.unit)" }
        let change = b.luteal - b.follicular
        let size = warm ? String(CycleWords.change(abs(change), units).drop { $0 == "+" }) : "\(Fmt.number(abs(change), digits)) \(b.unit)"
        let same = Double(Fmt.number(abs(change), digits).replacingOccurrences(of: ",", with: ".")) == 0
        return ("\(name) is \(same ? "about the same" : "\(size) \(change > 0 ? "higher" : "lower")") after ovulation",
                "\(value(b.follicular)) before it, \(value(b.luteal)) after, over \(CycleWords.plural(b.cycles, "cycle"))")
    }

    var body: some View {
        let rows = (insights?.body ?? []).compactMap { Self.body($0, units) }
            + (insights?.symptoms ?? []).prefix(6).map { s in
                ("\(CycleWords.label(s.symptom, in: CycleWords.symptom)) \(s.phase.flatMap { CycleWords.phase[$0]?.when }.map { "mostly \($0)" } ?? "at different points")", "Logged in \(CycleWords.plural(s.cycles, "cycle"))")
            }
        Panel("Patterns", note: "From your own cycles") {
            if rows.isEmpty {
                Text("These show after a few cycles: how your resting heart rate, heart rate variability and temperature change after ovulation, once a temperature rise or an LH test finds it, and when the symptoms you log tend to come.")
                    .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        if i > 0 { Hairline() }
                        PanelRow(row.0, note: row.1).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
