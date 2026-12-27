import SwiftUI

/// Vitals (src/pages/Vitals.tsx): each nightly reading in a lane of its own over the same days, any two of them against
/// each other, and what else is recorded.
struct VitalsScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate { Vitals().id(dashboard.owner) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page.ignoresSafeArea())
    }
}

/// A reading ready to chart: in the units the person reads, so the axis has round numbers in those.
struct VitalsLane: Identifiable {
    let signal: Signal
    let points: [Point]
    let writing: Writing
    var id: String { signal.name }

    init(_ reading: Reading, units: Units, from: String) {
        signal = reading.signal
        let own = { (v: Double) in reading.signal.id == "temperature" ? units.temp(v).value : v }
        points = reading.points.filter { $0.date >= from }.map { Point(date: $0.date, value: own($0.value), low: $0.low.map(own), high: $0.high.map(own), normal: $0.normal) }
        writing = Writing(metric: reading.metric, unit: reading.signal.unit(units)) { reading.signal.write($0, .metric) }
    }

    /// Measured every day, and whole once measured.
    static let daily = Signal.all.filter { !$0.total && !["vo2max", "glucose", "body_composition"].contains($0.id) }.flatMap { $0.id == "temperature" ? Signal.temperatures : [$0] }
    static let others = Signal.all.filter { s in s.id != "temperature" && !daily.contains { $0.name == s.name } }
    /// The choice a reading has on Body: hidden there, it's hidden here.
    static let cards = ["resting_hr": "body.rhr", "hrv": "body.hrv", "recovery": "body.recovery", "strain": "body.strain", "steps": "body.steps", "glucose": "body.glucose", "body_composition": "body.composition"]
}

private struct Vitals: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var daily = Loaded<Trends>()
    @State private var rest = Loaded<Trends>()
    @State private var heart = Loaded<DayData?>()

    var body: some View {
        let days = dashboard.rangeDays
        DuoPage { _ in VitalsPage(daily: $daily, rest: $rest, heart: heart.data ?? nil) }
            .refreshable { await dashboard.load() }
            .reads($daily, days) { try await $0.trends(Reading.metrics(VitalsLane.daily), days: days, usual: true) }
            // A year of these whatever the range: the last fitness estimate or weigh-in can be months old.
            .reads($rest) { try await $0.trends(Reading.metrics(VitalsLane.others), days: 365, usual: true) }
            .reads($heart) { try await $0.day(date: nil) }
    }
}

struct VitalsPage: View {
    @Binding var daily: Loaded<Trends>
    @Binding var rest: Loaded<Trends>
    let heart: DayData?
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var dashboard = dashboard
        let units = dashboard.units, today = dashboard.today, from = Day.add(today, 1 - dashboard.rangeDays)
        let chosen = { (r: Reading) in VitalsLane.cards[r.signal.id].map(dashboard.cardShown) ?? true }
        let nightly = daily.data.map { Reading.from($0, signals: VitalsLane.daily, day: today, today: today, units: units) }
        let lanes = (nightly ?? []).filter(chosen).map { VitalsLane($0, units: units, from: from) }.filter { !$0.points.isEmpty }
        let others = (rest.data.map { Reading.from($0, signals: VitalsLane.others, day: today, today: today, units: units) } ?? []).filter(chosen)
        // Whole days only, and not weight: it isn't something to hold against the rest.
        let totals = others.filter { $0.signal.total || $0.signal.id == "glucose" }.map { r in
            let lane = VitalsLane(r, units: units, from: from)
            return r.signal.total ? lane.finished(today) : lane
        }.filter { !$0.points.isEmpty }
        let range = RangeFilters(days: $dashboard.rangeDays)
        let main = Group {
            if let nightly {
                if let error = daily.error { Loading(error: error, what: "all of this range") { daily.again += 1 } }
                if !lanes.isEmpty {
                    DayByDay(lanes: lanes, from: from, to: today) { dashboard.showMetric($0, page: .vitals) }.refreshing(daily.loading).id("vitals.days")
                } else if nightly.allSatisfy(chosen) {
                    Panel {
                        Empty("No readings in this range", "Sleep, heart and breathing readings from a watch or a strap show here, day by day. If yours are older, choose a longer range.") {
                            Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btn)
                        }
                    }
                    .id("vitals.empty")
                }
            } else {
                Loading(error: daily.error, what: "your vitals") { daily.again += 1 }.id("vitals.loading")
            }
            if lanes.count + totals.count > 1 { Together(signals: lanes + totals).id("vitals.together") }
        }
        let also = Group {
            if let error = rest.error, rest.data == nil, nightly != nil { Loading(error: error, what: "your other readings") { rest.again += 1 } }
            recorded(others, today: today)
        }
        let hidden = HiddenHere(ids: Signal.all.compactMap { VitalsLane.cards[$0.id] } + ["body.heart"])
        DuoPanes(anchor: .secondary) {
            VStack(alignment: .leading, spacing: 14) {
                range
                also
            }
            .padding(.vertical, 16)
        } secondary: {
            VStack(alignment: .leading, spacing: 14) {
                main
                hidden.id("vitals.hidden")
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        } single: {
            VStack(alignment: .leading, spacing: 14) {
                range.id("vitals.range")
                main
                also.id("vitals.also")
                hidden.id("vitals.hidden")
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder private func recorded(_ others: [Reading], today: String) -> some View {
        let hours = dashboard.cardShown("body.heart") ? heart?.heartRate?.hours : nil
        if hours != nil || !others.isEmpty {
            Panel("Also recorded") {
                VStack(spacing: 0) {
                    if let hours {
                        let at = DayMath.lastReading(hours, through: heart?.asOf)
                        PanelRow("Heart rate", note: at.map { "Around \(DayMath.hourLabel($0)) today" } ?? "Nothing yet today", open: { dashboard.showMetric(.heartRate, page: .vitals) }) {
                            if let bpm = at.flatMap({ hours[$0] }) { value("\(Fmt.number(bpm)) bpm") }
                        }
                    }
                    ForEach(others) { r in
                        if hours != nil || r.id != others.first?.id { Hairline() }
                        PanelRow(r.signal.name, note: r.soFar ? "So far today" : Fmt.relativeDay(r.latest.date, today: today), open: { if let sheet = r.signal.sheet { dashboard.showMetric(sheet, page: .vitals) } }) {
                            value(r.written(dashboard.units))
                        }
                    }
                }
            }
        }
    }

    private func value(_ words: String) -> some View { Text(words).font(.app(.text, weight: .medium)).monospacedDigit() }
}

private extension VitalsLane {
    init(signal: Signal, points: [Point], writing: Writing) { (self.signal, self.points, self.writing) = (signal, points, writing) }
    func finished(_ today: String) -> VitalsLane { VitalsLane(signal: signal, points: ChartMath.finished(points, today: today), writing: writing) }
}

/// A lane for each signal, all over the same days. Pointing at a day in one marks it in all, and the words follow. The
/// lanes don't fit on a phone's screen together, so a day that's tapped stays marked when the finger lifts.
private struct DayByDay: View {
    let lanes: [VitalsLane]
    let from: String
    let to: String
    let onOpen: (MetricKey) -> Void
    @State private var day: String?

    var body: some View {
        ChartPanel(title: "Day by day", table: table) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pick a day to see it in every chart")
                if lanes.contains(where: { $0.points.contains { $0.low != nil } }) {
                    ChartLegend.usual(lanes.map { (points: $0.points, format: $0.writing.format) })
                } else {
                    Text("\(Usual.none). That takes seven readings within 30 days.")
                }
            }
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            VStack(spacing: 0) {
                ForEach(lanes) { lane in
                    if lane.id != lanes.first?.id { Hairline() }
                    row(lane, last: lane.id == lanes.last?.id)
                }
            }
        }
    }

    private var table: ChartTable {
        let byDay = lanes.map { lane in Dictionary(lane.points.map { ($0.date, lane.writing.format($0.value)) }) { $1 } }
        return ChartTable(columns: ["Day"] + lanes.map(\.signal.name), rows: Set(byDay.flatMap(\.keys)).sorted().map { date in [Fmt.longDate(date)] + byDay.map { $0[date] ?? "" } })
    }

    private func row(_ lane: VitalsLane, last: Bool) -> some View {
        let on = day.map { day in lane.points.first { $0.date == day } } ?? lane.points.last
        let date = on?.date ?? day ?? to
        return VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name(lane)
                    Spacer(minLength: 0)
                    value(on, lane)
                }
                VStack(alignment: .leading, spacing: 0) {
                    name(lane)
                    value(on, lane)
                }
            }
            // Kept for the day and the chip, so pointing along a chart never moves the ones below it.
            HStack(spacing: 12) {
                if date != to { Text(Fmt.day(date)).font(.app(.small)).foregroundStyle(Palette.muted) }
                if let on { UsualChip(at: Against(on, format: lane.writing.format)) }
            }
            .frame(minHeight: 28)
            .padding(.bottom, 6)
            // The last has the days along its bottom, and as much more height.
            TrendChart(points: lane.points, format: lane.writing.format, tick: lane.writing.ticks, label: "\(lane.signal.name), day by day", height: last ? 106 : 92, from: from, to: to, cursor: $day, xLabels: last)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private func name(_ lane: VitalsLane) -> some View {
        if let sheet = lane.signal.sheet {
            Button { onOpen(sheet) } label: {
                HStack(spacing: 4) {
                    Text(lane.signal.name)
                    Chevron()
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.app(.text, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(lane.signal.name).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).frame(minHeight: 44).accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private func value(_ on: Point?, _ lane: VitalsLane) -> some View {
        if let on {
            BigValue(value: lane.writing.number(on.value), unit: lane.writing.unit)
        } else {
            Text("No reading").font(.app(.small)).foregroundStyle(Palette.muted)
        }
    }
}

/// Any two, a dot for each day, and in words whether they tend to move together.
private struct Together: View {
    let signals: [VitalsLane]
    @State private var first = "Sleep"
    @State private var second = "Heart rate variability"
    @State private var later = false

    var body: some View {
        let a = signals.first { $0.id == first } ?? signals.first { $0.id != second }!
        let b = signals.first { $0.id == second && $0.id != a.id } ?? signals.first { $0.id != a.id }!
        let days = Comparing.pairs(a.points, b.points, later: later)
        Panel("Two readings together") {
            VStack(alignment: .leading, spacing: 4) {
                pick("Compare", "First reading", a, other: b, set: { first = $0 }, setOther: { second = $0 })
                pick("with", "Second reading", b, other: a, set: { second = $0 }, setOther: { first = $0 })
            }
            Segmented("Which day of the second reading", value: $later, options: [.init(value: false, label: "The same day"), .init(value: true, label: "The day after")])
            ChartPanel(title: Comparing.sentence(a.signal, b.signal, days, later: later),
                       table: ChartTable(columns: ["Day", a.id, later ? "\(b.id), the day after" : b.id], rows: days.map { [Fmt.longDate($0.date), a.writing.format($0.x), b.writing.format($0.y)] }), bare: true) {
                CompareChart(pairs: days, x: axis(a), y: axis(b), later: later)
            }
            Text("Two things that move together don't show that one causes the other.").font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func axis(_ lane: VitalsLane) -> CompareChart.Axis {
        .init(name: lane.id, unit: lane.signal.id == "sleep_hours" ? "hours" : lane.writing.unit, format: lane.writing.format, tick: lane.writing.ticks)
    }

    private func pick(_ word: String, _ label: String, _ mine: VitalsLane, other: VitalsLane, set: @escaping (String) -> Void, setOther: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(word).font(.app(.text)).foregroundStyle(Palette.ink).accessibilityHidden(true)
            Menu {
                Picker(label, selection: Binding(get: { mine.id }, set: { new in
                    // Choosing the one that's already on the other side swaps them.
                    if new == other.id { setOther(mine.id) }
                    set(new)
                })) { ForEach(signals) { Text($0.id).tag($0.id) } }
            } label: {
                HStack(spacing: 8) {
                    Text(mine.id).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                }
                .font(.app(.text, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(label)
            .accessibilityValue(mine.id)
        }
    }
}
