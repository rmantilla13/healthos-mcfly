import SwiftUI

/// Nights over time: when they began and ended, how long they were and in what stages, what the person needs, and what
/// tends to go with their sleep.
struct SleepOverTime: View {
    let tabs: PageTabs
    @Environment(Dashboard.self) private var dashboard
    @State private var timing = Loaded<SleepTiming?>()
    @State private var recent = Loaded<SleepTiming?>()
    @State private var trends = Loaded<Trends>()
    @State private var newest = Loaded<SleepNightDetail>()
    @State private var patterns = Loaded<Patterns?>()

    private static let metrics = ["sleep_hours"] + StageLook.all.map(\.key) + SleepTimePage.others.map(\.metric) + ["sleep_consistency"]

    var body: some View {
        let days = dashboard.rangeDays
        DuoPage { _ in SleepTimePage(tabs: tabs, timing: $timing, recent: recent, trends: $trends, newest: newest, patterns: $patterns) }
            .reads($timing, days) { try await $0.sleepTiming(days: days) }
            // The usual is the last 30 days, as everywhere else, whatever range is on screen.
            .reads($recent) { try await $0.sleepTiming(days: 30) }
            .reads($trends, days) { try await $0.trends(Self.metrics, days: days, usual: true) }
            .reads($newest) { d in try await d.fetchForThisSession { try await $0.sleepNight(date: nil) } }
            .reads($patterns) { try await $0.patterns() }
    }
}

struct SleepTimePage: View {
    let tabs: PageTabs
    @Binding var timing: Loaded<SleepTiming?>
    let recent: Loaded<SleepTiming?>
    @Binding var trends: Loaded<Trends>
    let newest: Loaded<SleepNightDetail>
    @Binding var patterns: Loaded<Patterns?>
    @Environment(Dashboard.self) private var dashboard
    /// The night pointed at, in every chart.
    @State private var day: String?

    /// What else a night is given, each as its average and a small trend. Time in bed has no sheet of its own.
    static let others: [(metric: String, sheet: MetricKey?, name: String, write: (Double) -> String)] = [
        ("sleep_performance", .sleepPerformance, "Sleep performance", NightReading.percent),
        ("sleep_efficiency", .sleepEfficiency, "Sleep efficiency", NightReading.percent),
        ("sleep_in_bed", nil, "Time in bed", Fmt.hoursMinutes),
    ]

    static func hourTick(_ v: Double, _ step: Double) -> String { "\(Fmt.number(v, ChartMath.stepDigits(step)))h" }

    /// At most 30 values, all a small trend has room for: each is a run of nights averaged.
    static func thin(_ points: [Point]) -> [Double] {
        let run = max(1, Int((Double(points.count) / 30).rounded(.up)))
        return stride(from: 0, to: points.count, by: run).map { Array(points[$0..<min($0 + run, points.count)]).average! }
    }

    var body: some View {
        @Bindable var dashboard = dashboard
        let range = RangeFilters(days: $dashboard.rangeDays)
        let error = timing.error ?? trends.error
        let retry = {
            timing.again += 1
            trends.again += 1
        }
        let waiting = (recent.data == nil && recent.error == nil) || (newest.data == nil && newest.error == nil)
        if let nights = timing.data, let t = trends.data, !waiting {
            let days = dashboard.rangeDays, slept = t["sleep_hours"] ?? [], spans = NightSpan.of(nights?.nights ?? [], slept: slept, days: days)
            let average = averages(t).refreshing(trends.loading)
            let main = Group {
                if spans.isEmpty && slept.isEmpty {
                    Panel { none }.id("sleep.empty")
                } else {
                    if let error { Loading(error: error, what: "all of this range", retry: retry) }
                    charts(t, slept: slept, spans: spans, days: days)
                }
            }
            DuoPanes(anchor: .secondary) {
                VStack(alignment: .leading, spacing: 14) {
                    tabs
                    range
                    average
                }
                .padding(.vertical, 16)
            } secondary: {
                VStack(alignment: .leading, spacing: 14) {
                    main
                    if !(spans.isEmpty && slept.isEmpty) { after(t) }
                }
                .scrollTargetLayout()
                .padding(.vertical, 16)
            } single: {
                VStack(alignment: .leading, spacing: 14) {
                    tabs.id("sleep.tabs")
                    range.id("sleep.range")
                    main
                    average.id("sleep.average")
                    if !(spans.isEmpty && slept.isEmpty) { after(t) }
                }
                .scrollTargetLayout()
                .padding(.vertical, 16)
            }
        } else {
            DuoScroll {
                VStack(alignment: .leading, spacing: 14) {
                    tabs
                    range
                    Loading(error: error, what: "your sleep", retry: retry)
                }
                .padding(.vertical, 16)
            }
        }
    }

    @ViewBuilder private var none: some View {
        if newest.data?.noNights == true {
            SleepNoNights()
        } else {
            Empty("No nights in this range", "Nights from a watch or a strap show here. If yours are older, choose a longer range.") {
                if !SleepNoNights.hasSource(dashboard.status) { Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btn) }
            }
        }
    }

    @ViewBuilder private func charts(_ t: Trends, slept: [Point], spans: [NightSpan], days: Int) -> some View {
        let today = dashboard.today, from = Day.add(today, 1 - days), week = days > 90
        let month = recent.data??.stats
        // A week's bar is dated its Monday, so those run over their own dates.
        let period: (String) -> String = week ? ChartMath.weekLabel : Fmt.longDate
        let first = week ? "Week of" : "Night", stepDays = week ? 7 : 1
        BedToWake(spans: spans, month: month, first: first, from: week ? nil : from, to: week ? nil : today, long: week, stepDays: stepDays, periodLabel: period, day: $day)
            .refreshing(timing.loading || trends.loading)
            .id("sleep.times")
        TrendPanel(title: "Time asleep", points: slept, format: Fmt.hoursMinutes, tick: Self.hourTick, from: from, to: today, cursor: $day) { dashboard.showMetric(.sleepHours, page: .sleep) }
            .refreshing(trends.loading)
            .id("sleep.asleep")
        let nights = Self.stages(t, days: days)
        if !nights.isEmpty {
            let mean = { (key: String) in nights.reduce(0) { $0 + ($1.values[key] ?? 0) } / Double(nights.count) }
            let whole = StageLook.all.reduce(0) { $0 + mean($1.key) }
            ChartPanel(title: week ? "Stages, a week at a time" : "Stages each night", note: newest.data?.insights.first { $0.id == "deep" }?.text,
                       legend: ChartLegend(StageLook.all.map { .init(label: "\($0.label) \(Fmt.hoursMinutes(mean($0.key))), \(Fmt.number(mean($0.key) / whole * 100))%", color: $0.color) }),
                       table: ChartTable(columns: [first] + StageLook.all.map(\.label), rows: nights.map { n in [Fmt.tableDate(n.date, long: week)] + StageLook.all.map { Fmt.hoursMinutes(n.values[$0.key] ?? 0) } })) {
                StackedBars(rows: nights, series: StageLook.all.map { BarSeries(key: $0.key, label: $0.label, color: $0.color) }, format: Fmt.hoursMinutes, tick: Self.hourTick,
                            label: "Time in each stage", from: week ? nil : from, to: week ? nil : today, cursor: $day, periodLabel: period, stepDays: stepDays)
            }
            .refreshing(trends.loading)
            .id("sleep.stages")
        }
        if let month {
            SleepNeed(stats: month, scored: t["sleep_performance"]?.isEmpty == false, slept: slept.filter { $0.date > Day.add(today, -7) }, today: today).id("sleep.need")
        }
    }

    /// The nights' stages, a row for each night, or each week past three months.
    static func stages(_ t: Trends, days: Int) -> [BarRow] {
        var rows: [String: [String: Double]] = [:]
        for s in StageLook.all { for p in (t[s.key] ?? []).weekly(days: days) { rows[p.date, default: [:]][s.key] = p.value } }
        return rows.sorted { $0.key < $1.key }.map { BarRow(date: $0.key, values: $0.value) }
    }

    @ViewBuilder private func averages(_ t: Trends) -> some View {
        let rows = Self.others.filter { t[$0.metric]?.isEmpty == false }
        if !rows.isEmpty {
            Panel("On average") {
                VStack(spacing: 0) {
                    ForEach(rows, id: \.metric) { row in
                        if row.metric != rows[0].metric { Hairline() }
                        PanelRow(row.name, open: row.sheet.map { key in { dashboard.showMetric(key, page: .sleep) } }) {
                            HStack(spacing: 12) {
                                Spark(values: Self.thin(t[row.metric]!)).frame(width: 64)
                                Text(row.write(t[row.metric]!.average!)).font(.app(.text, weight: .medium)).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func after(_ t: Trends) -> some View {
        if let alike = t["sleep_consistency"], !alike.isEmpty {
            TrendPanel(title: "Sleep consistency", points: alike, format: NightReading.percent, note: "How alike your sleep times are",
                       from: Day.add(dashboard.today, 1 - dashboard.rangeDays), to: dashboard.today, cursor: $day)
                .refreshing(trends.loading)
                .id("sleep.consistency")
        }
        goesWith.id("sleep.patterns")
    }

    /// What the person's own days say goes with their sleep.
    private var goesWith: some View {
        Panel("What goes with your sleep") {
            if let data = patterns.data {
                let list = (data?.patterns ?? []).filter { $0.page == "sleep" || $0.id == "short_sleep_rhr" }
                if list.isEmpty {
                    Text("Nothing stands out yet. Patterns need a few months of days with and without each habit.").font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        ForEach(list) { p in
                            if p.id != list[0].id { Hairline() }
                            PanelRow(p.text, note: p.detail, icon: p.icon.map(HomeWeek.symbol))
                        }
                    }
                    Text("These compare your own days with each other. They show what tends to go together, not what causes what.")
                        .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Loading(error: patterns.error, what: "your patterns") { patterns.again += 1 }
            }
        }
    }
}

/// When each night began and ended, and the usual times once there's a week of nights.
struct BedToWake: View {
    let spans: [NightSpan]
    let month: SleepTiming.Stats?
    let first: String
    let from: String?
    let to: String?
    let long: Bool
    let stepDays: Int
    let periodLabel: (String) -> String
    @Binding var day: String?

    /// The usual bedtime and wake-up, in minutes after 18:00.
    static func usual(_ month: SleepTiming.Stats?) -> (bed: Double, wake: Double)? {
        guard let month, month.nights >= 7, let bed = month.avgBedMin, let wake = month.avgWakeMin else { return nil }
        return (bed, wake + 360)
    }

    static func title(_ month: SleepTiming.Stats?) -> String {
        usual(month).map { "You usually sleep from \(NightSpan.clock($0.bed)) to \(NightSpan.clock($0.wake))" } ?? "Bed to wake"
    }

    static func note(_ month: SleepTiming.Stats?) -> String? {
        guard let month else { return nil }
        guard usual(month) != nil else { return "Your usual times show after a week of nights. So far there \(month.nights == 1 ? "is 1" : "are \(month.nights)")." }
        let shift = month.socialJetlag ?? 0
        return "Give or take \(Fmt.duration(minutes: month.bedSd ?? 0)) at bedtime and \(Fmt.duration(minutes: month.wakeSd ?? 0)) at wake-up."
            + (abs(shift) >= 30 ? " Weekends run \(Fmt.duration(minutes: abs(shift))) \(shift > 0 ? "later" : "earlier")." : "")
    }

    var body: some View {
        let usual = Self.usual(month)
        ChartPanel(title: Self.title(month), note: Self.note(month), legend: usual.map { _ in ChartLegend([.init(label: "Your usual bedtime and wake-up", color: Palette.mark, kind: .dash)]) },
                   table: ChartTable(columns: [first, "Bedtime", "Wake-up", "Asleep"], rows: spans.map { [Fmt.tableDate($0.date, long: long), NightSpan.clock($0.bed), NightSpan.clock($0.wake), $0.hours.map(Fmt.hoursMinutes) ?? ""] })) {
            BedToWakeChart(nights: spans, usual: usual, from: from, to: to, cursor: $day, periodLabel: periodLabel, stepDays: stepDays)
        }
    }
}

/// The last week of nights against what the person needs, and how short the short ones fell in all.
struct SleepNeed: View {
    let stats: SleepTiming.Stats
    /// There's a sleep performance, whose need is the strap's own.
    let scored: Bool
    let slept: [Point]
    let today: String

    static func title(debt: Double) -> String { debt * 60 >= 1 ? "You missed \(Fmt.hoursMinutes(debt)) on short nights" : "You got the sleep you need" }

    static func missing(_ stats: SleepTiming.Stats) -> String {
        stats.need.map { "About \(Fmt.hoursMinutes($0)) a night, the middle of your last 60. The last 7 days have no nights to compare with it." }
            ?? "This shows after two weeks of nights\(stats.nights > 0 ? ", and you have \(stats.nights) so far" : "")."
    }

    var body: some View {
        if let need = stats.need, let debt = stats.debt, !slept.isEmpty {
            ChartPanel(title: Self.title(debt: debt), note: "Over the last \(stats.debtNights == 1 ? "night" : "\(stats.debtNights) nights")",
                       legend: ChartLegend([.init(label: "Your need, \(Fmt.hoursMinutes(need)) a night", color: Palette.mark, kind: .dash)]),
                       table: ChartTable(columns: ["Night", "Asleep", "Your need"], rows: slept.map { [Fmt.tableDate($0.date, long: false), Fmt.hoursMinutes($0.value), Fmt.hoursMinutes(need)] })) {
                StackedBars(points: slept, format: Fmt.hoursMinutes, tick: SleepTimePage.hourTick, label: "Time asleep against your need", from: Day.add(today, -6), to: today, goal: need)
                Text("Your need here is the middle of your last 60 nights, kept between 7 and 9 hours. Longer nights aren't taken off.\(scored ? " Sleep performance uses your strap's own figure." : "")")
                    .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Panel("How much sleep you need") {
                Text(Self.missing(stats)).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
