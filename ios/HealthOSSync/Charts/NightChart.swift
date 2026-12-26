import Charts
import SwiftUI

// One night on a clock (the web's src/charts/Night.tsx NightPanel), hanging from the line between awake and asleep, so
// the deeper the sleep the lower it reaches, with heart rate under it on the same hours.

/// A stage's name and colour, and how far below the line it reaches.
struct StageLook {
    /// As GET /api/trends names it: "sleep_deep".
    let key: String
    let label: String
    let color: Color
    let depth: Int

    /// Deepest first: a night's stacked bar starts at the bottom.
    static let all = [
        StageLook(key: "sleep_deep", label: "Deep", color: Palette.stageDeep, depth: 3),
        StageLook(key: "sleep_light", label: "Light", color: Palette.stageLight, depth: 2),
        StageLook(key: "sleep_rem", label: "REM", color: Palette.stageRem, depth: 1),
        StageLook(key: "sleep_awake", label: "Awake", color: Palette.stageAwake, depth: 0),
    ]

    /// A stretch's look. "Asleep" is all an older Watch says, so it's as deep as there is on its night.
    static func of(_ stage: String) -> StageLook {
        all.first { $0.key == "sleep_\(stage)" }
            ?? (stage == "asleep" ? StageLook(key: stage, label: "Asleep", color: Palette.stageLight, depth: 1) : StageLook(key: stage, label: "In bed", color: Palette.mark, depth: 0))
    }
}

/// A clock hour of a night, and its heart rate.
struct NightHour: Equatable {
    let at: TimeInterval
    /// On the wearer's clock, 0 to 23.
    let hour: Int
    let bpm: Double?
    let typical: Double?

    var clock: String { Fmt.clockTime("\(hour):00") }

    /// The clocks can change during a night, on an hour, so each hour is read in the offset of the next timestamp. Heart
    /// rate comes by the calendar day, and a night spans two of them.
    static func of(_ stamps: [String], days: [DayData]) -> [NightHour] {
        let times = stamps.compactMap { iso in SleepClock.time(iso).map { (at: $0, offset: Double(SleepClock.offset(iso) * 60)) } }
        guard let first = times.first, let last = times.last else { return [] }
        let start = ((first.at + first.offset) / 3600).rounded(.down) * 3600 - first.offset
        return stride(from: start, to: last.at, by: 3600).map { at in
            let wall = at + (times.first { $0.at >= at } ?? last).offset
            let days0 = (wall / 86_400).rounded(.down), date = Day.add("1970-01-01", Int(days0)), hour = Int((wall - days0 * 86_400) / 3600)
            let heart = days.first { $0.date == date }?.heartRate
            return NightHour(at: at, hour: hour, bpm: heart?.hours[hour], typical: heart?.typical[hour])
        }
    }
}

/// One night as a chart, and the same as a table. Nothing when only its totals are known. It goes inside a panel.
struct NightPanel: View {
    let night: SleepNightDetail
    let days: [DayData]
    var note: String?

    private typealias Segment = SleepNightDetail.Segment

    var body: some View {
        let segments = night.segments
        if let start = segments.first?.start ?? night.fellAsleep, let end = segments.last?.end ?? night.wokeUp, let from = SleepClock.time(start), let to = SleepClock.time(end), to > from {
            let hours = NightHour.of(segments.isEmpty ? [start, end] : segments.flatMap { [$0.start, $0.end] }, days: days)
            let heart = hours.contains { $0.bpm != nil }
            if heart || !segments.isEmpty {
                ChartPanel(title: "Through the night", note: note, table: table(hours, heart: heart), bare: true) {
                    NightChart(stretches: segments.compactMap(NightChart.Stretch.init), staged: night.staged, hours: hours, heart: heart, from: from, to: to,
                               label: "\(segments.isEmpty ? "Your heart rate" : "How deep you slept\(heart ? ", and your heart rate," : "")") from \(Fmt.clock(start)) to \(Fmt.clock(end))")
                        .id(start)
                }
            }
        }
    }

    /// Tables turn their rows round to show the newest day first; a night reads from its beginning.
    private func table(_ hours: [NightHour], heart: Bool) -> ChartTable {
        let bpm = { (v: Double?) in v.map { "\(Fmt.number($0)) bpm" } ?? "" }
        let stretches = night.segments.compactMap(NightChart.Stretch.init)
        return stretches.isEmpty
            ? ChartTable(columns: ["Hour", "Heart rate", "Usual"], rows: hours.reversed().map { [$0.clock, bpm($0.bpm), bpm($0.typical)] })
            : ChartTable(columns: ["From", "To", "Stage", "Length"] + (heart ? ["Heart rate"] : []),
                         rows: stretches.reversed().map { [Fmt.clock($0.segment.start), Fmt.clock($0.segment.end), $0.stage.label, $0.length] + (heart ? [bpm($0.hour(hours)?.bpm)] : []) })
    }
}

private struct NightChart: View {
    /// A stretch of one stage, and when it was.
    struct Stretch {
        let segment: SleepNightDetail.Segment
        let from: TimeInterval
        let to: TimeInterval

        init?(_ segment: SleepNightDetail.Segment) {
            guard let from = SleepClock.time(segment.start), let to = SleepClock.time(segment.end) else { return nil }
            (self.segment, self.from, self.to) = (segment, from, to)
        }

        var stage: StageLook { .of(segment.stage) }
        var length: String { Fmt.duration(minutes: (to - from) / 60) }
        /// The hour its middle falls in.
        func hour(_ hours: [NightHour]) -> NightHour? { hours.last { $0.at <= (from + to) / 2 } }
    }

    let stretches: [Stretch]
    let staged: Bool
    let hours: [NightHour]
    let heart: Bool
    let from: TimeInterval
    let to: TimeInterval
    let label: String
    @State private var picked: Int?
    @State private var width: CGFloat = 340

    // Points down from the chart's top: how far a waking stands above the line, a level of sleep, and the heart rate.
    private static let up = 18.0, row = 48.0, lane = 72.0
    private var line: Double { stretches.isEmpty ? 0 : Self.up + 4 }
    private var levels: [StageLook] { stretches.isEmpty ? [] : staged ? StageLook.all.filter { $0.depth > 0 } : [.of("asleep")] }
    private var laneTop: Double { line + Double(levels.count) * Self.row + 34 }
    private var height: Double { heart ? laneTop + Self.lane : line + Double(levels.count) * Self.row }

    /// What can be pointed at: each stretch, or each hour when there's only heart rate.
    private var stops: [(from: TimeInterval, to: TimeInterval)] { stretches.isEmpty ? hours.map { ($0.at, $0.at + 3600) } : stretches.map { ($0.from, $0.to) } }

    private func depth(_ level: StageLook) -> Double { line + Double(level.depth) * Self.row }
    private func y(_ down: Double) -> PlottableValue<Double> { .value("Depth", -down) }
    private func x(_ at: TimeInterval) -> PlottableValue<Double> { .value("Time", min(to, max(from, at))) }

    var body: some View {
        let beats = hours.flatMap { [$0.bpm, $0.typical] }.compactMap { $0 }
        let ticks = heart ? ChartMath.niceTicks(beats.min()!, beats.max()!, count: 2) : []
        let beat = { (v: Double) in laneTop + (1 - (v - ticks[0]) / (ticks.last! - ticks[0])) * Self.lane }
        let on = picked.flatMap { stretches[safe: $0] }, hour = picked.flatMap { i in on?.hour(hours) ?? (stretches.isEmpty ? hours[safe: i] : nil) }
        let second = (to - from) / Double(max(1, width - 60))
        // As many hours as have room for their label.
        let every = [1, 2, 3, 4].first { Double($0) * 3600 / second >= 48 } ?? 6
        let named = hours.filter { $0.at >= from && $0.hour % every == 0 }
        Chart {
            ForEach(Array(stretches.enumerated()), id: \.offset) { i, s in bar(s, second: second, bpm: s.hour(hours)?.bpm).opacity(picked == nil || picked == i ? 1 : 0.55) }
            if !stretches.isEmpty {
                RuleMark(y: y(line)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1)).accessibilityHidden(true)
            }
            if heart {
                RuleMark(y: y(laneTop)).foregroundStyle(.clear).accessibilityHidden(true)
                    .annotation(position: .top, alignment: .leading, spacing: 5) { Text("Heart rate. Dashed: your usual day.").font(.axis).foregroundStyle(Palette.muted) }
                beatLine(\.typical, "typical", beat)
                    .foregroundStyle(Palette.mark)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                    .accessibilityHidden(true)
                beatLine(\.bpm, "bpm", beat)
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityHidden(!stretches.isEmpty)
                ForEach(DayMath.runs(hours.map(\.bpm)).filter { $0.count == 1 }, id: \.first) { run in dot(hours[run[0]], beat, size: 3) }
                if let hour, hour.bpm != nil { dot(hour, beat, size: 5) }
            }
            if let picked, let stop = stops[safe: picked] {
                let middle = (max(from, stop.from) + min(to, stop.to)) / 2
                PointMark(x: x(middle), y: y(on.map { line + Double($0.stage.depth) * Self.row / 2 } ?? laneTop + Self.lane / 2))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                    .annotation(position: middle > (from + to) / 2 ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip {
                            if let on {
                                TipRow(color: on.stage.color, value: on.stage.label, label: on.length)
                                Text("\(Fmt.clock(on.segment.start)) to \(Fmt.clock(on.segment.end))")
                            } else if let hour {
                                Text("From \(hour.clock)")
                            }
                            if let bpm = hour?.bpm { TipRow(value: "\(Fmt.number(bpm)) bpm", label: "heart rate") }
                        }
                    }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: from...to)
        .chartYScale(domain: -height...0)
        .chartYAxis {
            AxisMarks(position: .leading, values: levels.map { -depth($0) } + ticks.map { -beat($0) }) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                AxisValueLabel { Text(levels[safe: v.index]?.label ?? Fmt.number(ticks[safe: v.index - levels.count] ?? 0)).font(.axis).monospacedDigit().foregroundStyle(Palette.muted) }
            }
            AxisMarks(position: .leading, values: stretches.isEmpty ? [] : [-(line - Self.up / 2)]) { _ in
                AxisValueLabel { Text("Awake").font(.axis).foregroundStyle(Palette.muted) }
            }
        }
        .chartXAxis {
            AxisMarks(preset: .aligned, values: named.map(\.at)) { v in
                AxisValueLabel(anchor: .top) { Text(DayMath.hourLabel(named[safe: v.index]?.hour ?? 0)).font(.axis).foregroundStyle(Palette.muted) }
            }
        }
        // A level is as tall at any width.
        .chartPlotStyle { $0.frame(height: height) }
        // The stretch under the finger, not the one whose middle is nearest: a long one can sit beside a short one.
        .chartScrub(Binding(get: { nil }, set: { (at: Double?) in
            guard let at else { return }
            picked = stops.firstIndex { at < $0.to } ?? stops.count - 1
        }))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityLabel(label)
    }

    /// Sleep sinks from the line and wakings rise from it. A point shows between two stretches (`second`: how long a point is).
    private func bar(_ s: Stretch, second: Double, bpm: Double?) -> some ChartContent {
        let stage = s.stage, up = stage.depth == 0, end = max(s.from + 1.5 * second, s.to - second)
        return RectangleMark(xStart: x(s.from), xEnd: x(end), yStart: y(up ? line - Self.up : line), yEnd: y(up ? line : depth(stage)))
            .foregroundStyle(stage.color)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: up ? 4 : 0, bottomLeadingRadius: up ? 0 : 4, bottomTrailingRadius: up ? 0 : 4, topTrailingRadius: up ? 4 : 0))
            .accessibilityLabel("\(Fmt.clock(s.segment.start)) to \(Fmt.clock(s.segment.end))")
            .accessibilityValue([stage.label, s.length, bpm.map { "\(Fmt.number($0)) bpm" }].compactMap { $0 }.joined(separator: ", "))
    }

    /// A line through one of an hour's two values, in pieces where hours are missing.
    private func beatLine(_ value: KeyPath<NightHour, Double?>, _ part: String, _ beat: @escaping (Double) -> Double) -> some ChartContent {
        ForEach(DayMath.runs(hours.map { $0[keyPath: value] }), id: \.first) { run in
            ForEach(run, id: \.self) { i in
                LineMark(x: x(hours[i].at + 1800), y: y(beat(hours[i][keyPath: value]!)), series: .value("Part", "\(part)\(run[0])"))
                    .accessibilityLabel(hours[i].clock)
                    .accessibilityValue("\(Fmt.number(hours[i][keyPath: value]!)) bpm")
            }
        }
        .interpolationMethod(.monotone)
    }

    private func dot(_ h: NightHour, _ beat: (Double) -> Double, size: CGFloat) -> some ChartContent {
        PointMark(x: x(h.at + 1800), y: y(beat(h.bpm!)))
            .symbol { Circle().fill(Palette.accent).background(Circle().fill(Palette.surface).padding(-2)).frame(width: size * 2, height: size * 2) }
            .accessibilityHidden(true)
    }
}
