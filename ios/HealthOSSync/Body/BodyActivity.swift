import SwiftUI

extension BodySportKind {
    /// In the web's order (KINDS in Activity.tsx).
    static let listed: [(kind: BodySportKind, name: String, symbol: String)] = [
        (.run, "Running", "figure.run"), (.walk, "Walking", "figure.walk"), (.cycle, "Cycling", "figure.outdoor.cycle"), (.swim, "Swimming", "figure.pool.swim"),
        (.strength, "Strength", "figure.strengthtraining.traditional"), (.mind, "Yoga and stretching", "figure.yoga"), (.other, "Other", "figure.mixed.cardio"),
    ]
    var symbol: String { Self.listed.first { $0.kind == self }!.symbol }
}

/// Body's Activity tab (src/pages/Activity.tsx): a day's movement by the hour next to how this person's day usually
/// goes, then steps, strain, active and resting energy, exercise and heart rate recovery over the range, and the
/// workouts. Today's totals are still growing, so they're called "so far" and are never averaged or held against a usual.
struct BodyActivity: View {
    let tabs: PageTabs
    @Environment(Dashboard.self) private var dashboard
    /// The day by the hour; nil is today.
    @State private var date: String?
    @State private var trends = Loaded<Trends>()
    @State private var day = Loaded<DayData?>()
    @State private var workouts = Loaded<[Workout]>()
    @State private var open: Workout?
    /// The suggestions ticked, by workout: in memory only, and gone with the page.
    @State private var ticked: Set<String> = []

    /// The first day of the bars: whole weeks, so the first isn't cut short.
    static func since(_ days: Int, today: String) -> String {
        let from = Day.add(today, 1 - days)
        return days > 7 ? Point.weekStart(from) : from
    }

    var body: some View {
        let days = dashboard.rangeDays, today = dashboard.today, since = Self.since(days, today: today)
        // Far enough back for the day picked by the hour too, which can be before the range.
        let reach = max(days, Fmt.daysBetween(date ?? today, today) + 1)
        DuoPage { _ in BodyActivityPage(tabs: tabs, date: $date, trends: $trends, day: $day, workouts: $workouts) { open = $0 } }
            .reads($trends, reach) { try await $0.trends(["steps", "active_energy", "resting_energy", "exercise_min", "strain", "hr_recovery"], days: reach, usual: true) }
            .reads($day, date) { try await $0.day(date: date) }
            .reads($workouts, since) { try await $0.workouts(days: Fmt.daysBetween(since, today) + 1) }
            .sheet(item: $open) { BodyWorkoutSheet(workout: $0, ticked: $ticked).environment(dashboard) }
    }
}

struct BodyActivityPage: View {
    let tabs: PageTabs
    @Binding var date: String?
    @Binding var trends: Loaded<Trends>
    @Binding var day: Loaded<DayData?>
    @Binding var workouts: Loaded<[Workout]>
    let open: (Workout) -> Void
    @Environment(Dashboard.self) private var dashboard

    static let steps = Writing(metric: "steps", unit: "") { Fmt.number($0) }
    static let energy = Writing(metric: "active_energy", unit: "kcal") { Fmt.number($0) }
    static let heart = Writing(metric: "heart_rate", unit: "bpm") { Fmt.number($0) }
    static let resting = Writing(metric: "resting_energy", unit: "kcal") { Fmt.number($0) }
    static let recovery = Writing(metric: "hr_recovery", unit: "bpm") { Fmt.number($0) }

    var body: some View {
        @Bindable var dashboard = dashboard
        let range = RangeFilters(days: $dashboard.rangeDays)
        let error = trends.error ?? day.error ?? workouts.error
        let retry = {
            trends.again += 1
            day.again += 1
            workouts.again += 1
        }
        if let totals = trends.data, let hours = day.data, let list = workouts.data {
            let days = dashboard.rangeDays, today = dashboard.today, from = Day.add(today, 1 - days), since = BodyActivity.since(days, today: today)
            // Today's list can hold one that hasn't happened yet.
            let done = list.filter { w in w.date >= since && !(BodyWorkoutMath.instant(w.end).map { $0 > Date() } ?? false) }
            // What's loaded can go further back than the range: only the days asked for are drawn.
            let points = totals.mapValues { $0.filter { $0.date >= from } }
            let nothing = points.values.allSatisfy(\.isEmpty) && done.isEmpty
            let latest = Group { if let error { Loading(error: error, what: "the latest", retry: retry) } }
            let shown = Group {
                if nothing {
                    Panel {
                        Empty("Nothing to show for these days", "Steps, energy and workouts from a phone, a watch or a strap show here. If yours are older, choose a longer range.") {
                            Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btn)
                        }
                    }
                    .id("body.empty")
                }
                DailyBars(title: "Steps", points: points["steps"] ?? [], days: days, today: today, format: Self.steps.format, tick: Self.steps.ticks, goal: dashboard.stepGoal) { sheet(.steps) }.id("body.steps")
                DailyBars(title: "Active energy", points: points["active_energy"] ?? [], days: days, today: today, format: Self.energy.format, tick: Self.energy.ticks) { sheet(.activeEnergy) }.id("body.energy")
                DailyBars(title: "Resting energy", points: points["resting_energy"] ?? [], days: days, today: today, format: Self.resting.format, tick: Self.resting.ticks).id("body.resting")
                DailyBars(title: "Exercise", points: points["exercise_min"] ?? [], days: days, today: today, format: { Fmt.duration(minutes: $0) }, tick: { v, step in Fmt.number(v, ChartMath.stepDigits(step)) }).id("body.exercise")
                strain(points["strain"] ?? [], days: days, from: from, today: today).id("body.strain")
                if let recovery = points["hr_recovery"], !recovery.isEmpty {
                    TrendPanel(title: "Heart rate recovery", points: recovery, format: Self.recovery.format, note: "How far it drops in the minute after a workout",
                               tick: Self.recovery.ticks, from: from, to: today).id("body.hr-recovery")
                }
            }
            .refreshing(trends.loading)
            let sport = Group {
                if !done.isEmpty { WorkoutTime(list: done, since: since, today: today, byWeek: days > 7).id("body.workout-time") }
                if !nothing { WorkoutList(list: done, since: since, today: today, open: open).id("body.workouts") }
            }
            .refreshing(workouts.loading)
            let hourly = Group { if let hours { DayByHour(day: hours, totals: totals, date: $date, goal: dashboard.stepGoal) { sheet($0, date: hours.date) }.refreshing(day.loading) } }
            DuoPanes(anchor: .secondary) {
                VStack(alignment: .leading, spacing: 14) {
                    tabs
                    hourly
                }
                .padding(.vertical, 16)
            } secondary: {
                VStack(alignment: .leading, spacing: 14) {
                    range.id("body.range")
                    latest
                    if let hours { DayFigures(day: hours, totals: totals, panel: true).id("body.figures") }
                    shown
                    sport
                }
                .scrollTargetLayout()
                .padding(.vertical, 16)
            } single: {
                VStack(alignment: .leading, spacing: 14) {
                    tabs.id("body.tabs")
                    range.id("body.range")
                    latest
                    hourly.id("body.day")
                    shown
                    sport
                }
                .scrollTargetLayout()
                .padding(.vertical, 16)
            }
        } else {
            DuoScroll {
                VStack(alignment: .leading, spacing: 14) {
                    tabs
                    range
                    Loading(error: error, what: "your activity", retry: retry)
                }
                .padding(.vertical, 16)
            }
        }
    }

    private func sheet(_ key: MetricKey, date: String? = nil) { dashboard.showMetric(key, page: .activity, range: date == nil ? nil : .day, date: date) }

    @ViewBuilder private func strain(_ points: [Point], days: Int, from: String, today: String) -> some View {
        let signal = Signal.of("strain")!, writing = Writing(metric: "strain", unit: signal.unit) { signal.write($0, dashboard.units) }
        // A year of days is a scribble as a line: past three months it's a bar a week, like the rest.
        if days > 90 {
            DailyBars(title: "Strain", points: points, days: days, today: today, format: writing.format, tick: writing.ticks) { sheet(.strain) }
        } else if !points.isEmpty {
            TrendPanel(title: "Strain", points: ChartMath.finished(points, today: today), format: writing.format, tick: writing.ticks, from: from, to: today) { sheet(.strain) }
        }
    }
}

/// What a day came to beside its chart: energy, exercise, strain and the heart rate's lowest and highest. In the day's
/// own panel, or with `panel` one of its own.
private struct DayFigures: View {
    let day: DayData
    let totals: Trends
    var panel = false

    var body: some View {
        let items = items
        if !items.isEmpty {
            if panel { Panel { Stats(items: items) } } else { Stats(items: items) }
        }
    }

    private var items: [Stats.Item] {
        let through = DayMath.through(date: day.date, today: day.today, asOf: day.asOf)
        let total = { (m: String) in totals[m]?.first { $0.date == day.date }?.value }
        var items: [Stats.Item] = []
        if let through, let energy = DayMath.cumulative(day.activeEnergy?.hours ?? [], through: through)[safe: through] ?? nil, energy > 0 {
            items.append(.init(name: "Active energy", value: Fmt.number(energy), unit: "kcal", note: day.typical(day.activeEnergy, through: through, step: 10).map { "Usually \($0)" }))
        }
        if let exercise = total("exercise_min") { items.append(.init(name: "Exercise", value: Fmt.duration(minutes: exercise))) }
        if let strain = total("strain") { items.append(.init(name: "Strain", value: Fmt.number(strain, 1), unit: "of 21")) }
        if let through, let heart = day.heartRate, let span = DayMath.extent(heart.min.map { Array($0.prefix(through + 1)) }, heart.max.map { Array($0.prefix(through + 1)) }) {
            items.append(.init(name: "Heart rate", value: "\(Fmt.number(span.lowerBound)) to \(Fmt.number(span.upperBound))", unit: "bpm", note: "Lowest to highest"))
        }
        return items
    }
}

private extension DayData {
    /// "about 8,400 by 3 PM": the usual by then, rounded, because the middle of a month of days isn't an exact number to reach.
    func typical(_ series: DaySeries?, through: Int?, step: Double) -> String? {
        guard let through, let usual = series?.typical[safe: through] ?? nil else { return nil }
        let about = (usual / step).rounded() * step
        return about > 0 ? "about \(Fmt.number(about))" + (date == today ? " by \(DayMath.hourLabel(through + 1))" : "") : nil
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// One day by the hour. The title is what the day came to.
private struct DayByHour: View {
    let day: DayData
    let totals: Trends
    @Binding var date: String?
    let goal: Double
    let onOpen: (MetricKey) -> Void
    @State private var picked = MetricKey.steps
    @Environment(\.duoInPane) private var inPane

    private struct Hourly { let key: MetricKey; let name: String; let series: DaySeries; let writing: Writing }

    var body: some View {
        let kinds = [(MetricKey.steps, "Steps", day.steps, BodyActivityPage.steps), (.activeEnergy, "Active energy", day.activeEnergy, BodyActivityPage.energy), (.heartRate, "Heart rate", day.heartRate, BodyActivityPage.heart)]
            .compactMap { key, name, series, writing in series.map { Hourly(key: key, name: name, series: $0, writing: writing) } }
        if let kind = kinds.first(where: { $0.key == picked }) ?? kinds.first {
            let through = DayMath.through(date: day.date, today: day.today, asOf: day.asOf)
            Panel(title(kind.name, through: through), note: day.typical(day.steps, through: through, step: 100).map { "Usually \($0)" }) {
                DayNav(today: day.today, date: $date)
                if kinds.count > 1 { Segmented("Shown by the hour", value: Binding(get: { kind.key }, set: { picked = $0 }), options: kinds.map { .init(value: $0.key, label: $0.name) }) }
                hours(kind, through: through).id(kind.key)
                // On the open Duo they're at the top of the other side: here, the chart has the room.
                if !inPane { DayFigures(day: day, totals: totals) }
            }
        }
    }

    private func title(_ name: String, through: Int?) -> String {
        let when = day.date == day.today ? "so far today" : day.date == Day.add(day.today, -1) ? "yesterday" : "on \(Fmt.day(day.date, "EEEEMMMMd"))"
        guard let steps = day.steps else { return "\(name) \(when)" }
        let count = steps.total?.value ?? through.flatMap { DayMath.cumulative(steps.hours, through: $0)[safe: $0] ?? nil } ?? 0
        return (count > 0 ? "\(Fmt.number(count)) steps" : "No steps recorded") + " \(when)"
    }

    /// The day's hours as a line over the typical day: added up for steps and energy, each hour's average for heart rate.
    private func hours(_ kind: Hourly, through: Int?) -> some View {
        let s = kind.series, write = kind.writing.format, running = kind.key != .heartRate
        let sum = DayMath.cumulative(s.hours, through: through), last = through.flatMap { sum[safe: $0] ?? nil } ?? 0
        let cell = { (list: [Double?]?, h: Int) -> String in (list?[safe: h] ?? nil).map(write) ?? "" }
        let rows = through.map { Array(0...$0) } ?? []
        // WHOOP has no hours: those are the phone's or the watch's own count, which can be lower than the day's.
        let whoop = through != nil && s.total?.source == "whoop" && s.total!.value > last
        return ChartPanel(title: "\(kind.name) by the hour" + (running ? ", added up" : ""),
                          note: whoop ? "The day's total is from WHOOP. The hours are from your iPhone or Apple Watch, and add up to \(write(last))." : nil,
                          legend: ChartLegend((running ? [] : [.init(label: "Lowest to highest in the hour", color: Palette.usual)]) + [.init(label: "Your usual day", color: Palette.mark, kind: .dash)]),
                          table: running
                              ? ChartTable(columns: ["Hour", "This hour", "So far", "Usual by then"], rows: rows.map { [DayMath.hourSpan($0), write((s.hours[safe: $0] ?? nil) ?? 0), cell(sum, $0), cell(s.typical, $0)] })
                              : ChartTable(columns: ["Hour", "Average", "Lowest", "Highest", "Usual"], rows: rows.map { [DayMath.hourSpan($0), cell(s.hours, $0), cell(s.min, $0), cell(s.max, $0), cell(s.typical, $0)] }),
                          onOpen: { onOpen(kind.key) }, bare: true) {
            DayChart(kind: running ? .running : .hourly, series: s, through: through, format: write, tick: kind.writing.ticks, height: inPane ? 190 : 240,
                     goal: kind.key == .steps ? (goal, "Goal \(Fmt.compact(goal))") : nil, label: "\(kind.name) by the hour, \(Fmt.longDate(day.date))")
        }
    }
}

/// An amount each day; past three months, each week's average day. Nothing without a reading in the range.
struct DailyBars: View {
    let title: String
    let points: [Point]
    let days: Int
    let today: String
    let format: (Double) -> String
    let tick: TickFormat
    var goal: Double?
    var onOpen: (() -> Void)?

    var body: some View {
        if !points.isEmpty {
            let byWeek = days > 90, from = Day.add(today, 1 - days)
            let whole = ChartMath.finished(points, today: today), bars = byWeek ? whole.weekly(days: days) : points
            ChartPanel(title: title, note: whole.average.map { "\(format($0)) a day on average" + (byWeek ? ", and each bar is a week" : "") },
                       legend: goal.map { ChartLegend([.init(label: "Your goal, \(format($0))", color: Palette.mark, kind: .dash)]) },
                       table: ChartTable(columns: byWeek ? ["Week of", "Average day"] : ["Day", title],
                                         rows: bars.map { [byWeek ? Fmt.day($0.date, "MMMdyyyy") : Fmt.longDate($0.date), format($0.value) + ($0.date == today ? " so far" : "")] }),
                       onOpen: onOpen) {
                StackedBars(points: bars, format: format, tick: tick, label: byWeek ? "\(title), each week's average day" : "\(title) each day",
                            from: byWeek ? Point.weekStart(from) : from, to: byWeek ? Point.weekStart(today) : today,
                            periodLabel: byWeek ? ChartMath.weekLabel : Fmt.longDate, goal: goal, partial: today, stepDays: byWeek ? 7 : 1)
            }
        }
    }
}

/// The time in all, and under it what the time went into, the most first.
private struct WorkoutTime: View {
    let list: [Workout]
    let since: String
    let today: String
    let byWeek: Bool

    var body: some View {
        let monday = Point.weekStart(today), each = byWeek ? "week" : "day"
        let hours = { (w: Workout) in (BodyWorkoutMath.num(w.durationMin) ?? 0) / 60 }
        let byDate = Dictionary(grouping: list) { byWeek ? Point.weekStart($0.date) : $0.date }
        let rows = byDate.map { Point(date: $0.key, value: $0.value.map(hours).reduce(0, +)) }.sorted { $0.date < $1.date }
        let byKind = Dictionary(grouping: list) { BodySportKind.of($0.sport) }
        let time = { (ws: [Workout]) in ws.map(hours).reduce(0, +) }
        let kinds = BodySportKind.listed.filter { byKind[$0.kind] != nil }.sorted { time(byKind[$0.kind]!) > time(byKind[$1.kind]!) }
        let label = { (d: String) in !byWeek ? Fmt.longDate(d) : d == monday ? "This week so far" : ChartMath.weekLabel(d) }
        ChartPanel(title: "Workout time each \(each)", note: "\(Fmt.hoursMinutes(time(list))) since \(Fmt.day(since))",
                   table: ChartTable(columns: [byWeek ? "Week" : "Day"] + kinds.map(\.name) + ["All"], rows: rows.map { r in
                       [label(r.date)] + kinds.map { k in
                           let part = time(byDate[r.date]!.filter { BodySportKind.of($0.sport) == k.kind })
                           return part > 0 ? Fmt.hoursMinutes(part) : ""
                       } + [Fmt.hoursMinutes(r.value)]
                   })) {
            StackedBars(points: rows, format: { Fmt.hoursMinutes($0) }, tick: { v, step in step < 1 ? "\(Fmt.number(v * 60))m" : "\(Fmt.number(v, ChartMath.stepDigits(step)))h" }, label: "Workout time each \(each)",
                        from: since, to: byWeek ? monday : today, periodLabel: label, stepDays: byWeek ? 7 : 1)
            Stats(items: kinds.map { k in
                let ws = byKind[k.kind]!
                return .init(name: k.name, value: Fmt.hoursMinutes(time(ws)), note: ws.count == 1 ? "Once" : "\(ws.count) times")
            })
        }
    }
}

private struct WorkoutList: View {
    let list: [Workout]
    let since: String
    let today: String
    let open: (Workout) -> Void
    @Environment(Dashboard.self) private var dashboard
    @State private var all = false

    /// The list shows this many until "Show all".
    private static let recent = 10

    var body: some View {
        Panel("Workouts", note: "\(list.isEmpty ? "None" : "\(list.count)") since \(Fmt.day(since))") {
            if list.isEmpty {
                Text("Workouts come from Apple Health and WHOOP.").font(.app(.text)).foregroundStyle(Palette.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(all ? list : Array(list.prefix(Self.recent))) { w in
                        let kind = BodySportKind.of(w.sport)
                        let far = BodyWorkoutMath.num(w.distanceM).map { BodyWorkoutMath.distance($0, units: dashboard.units, kind: kind) }
                        if w.id != list.first?.id { Hairline() }
                        PanelRow(w.sport, note: "\(Fmt.relativeDay(w.date, today: today)), \(Fmt.clock(w.start))", icon: kind.symbol, open: { open(w) }) {
                            Text((far.map { "\(Fmt.number($0.value, $0.digits)) \($0.unit) in " } ?? "") + Fmt.duration(minutes: BodyWorkoutMath.num(w.durationMin) ?? 0))
                                .font(.app(.text, weight: .medium)).monospacedDigit()
                        }
                    }
                }
            }
            if list.count > Self.recent { Button(all ? "Show fewer" : "Show all \(list.count)") { all.toggle() }.buttonStyle(.btn) }
        }
    }
}
