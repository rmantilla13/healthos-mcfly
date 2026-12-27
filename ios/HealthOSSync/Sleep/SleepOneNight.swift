import SwiftUI

/// One night. Its figures are all from the one device that the server picked for it.
struct SleepOneNight: View {
    let tabs: PageTabs
    @Environment(Dashboard.self) private var dashboard
    @State private var night = Loaded<SleepNightDetail>()
    @State private var usual = Loaded<Trends>()
    @State private var heart = Loaded<[DayData]>()

    private static let metrics = ["sleep_hours", "sleep_in_bed", "sleep_performance", "sleep_efficiency"] + StageLook.all.map(\.key)

    /// Which days' heart rate: a night spans two calendar days, those of the night on screen, even while the next one loads.
    private struct Beats: Equatable {
        let day: String
        let shown: Bool
    }

    var body: some View {
        let date = dashboard.date, beats = Beats(day: night.data?.date ?? date ?? dashboard.today, shown: dashboard.cardShown("sleep.rhr"))
        DuoPage { _ in SleepNightPage(tabs: tabs, night: $night, usual: usual, heart: heart) }
            .reads($night, date) { d in try await d.fetchForThisSession { try await $0.sleepNight(date: date) } }
            .reads($usual, date) { try await $0.trends(Self.metrics, days: 31, usual: true, date: date) }
            .reads($heart, beats) { d in
                guard beats.shown else { return [] }
                return try await d.fetchForThisSession { client in
                    // One day without the other still draws its part of the night.
                    async let woke = client.day(date: beats.day, metrics: ["heart_rate"])
                    async let before = client.day(date: Day.add(beats.day, -1), metrics: ["heart_rate"])
                    return [(try? await woke) ?? nil, (try? await before) ?? nil].compactMap { $0 }
                }
            }
    }
}

struct SleepNightPage: View {
    let tabs: PageTabs
    @Binding var night: Loaded<SleepNightDetail>
    let usual: Loaded<Trends>
    let heart: Loaded<[DayData]>
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let nav = DayNav(today: dashboard.today, date: Binding(get: { dashboard.date }, set: { day in Task { await dashboard.show(date: day) } }))
        // The usual and the heart rate add lines to the page, so it's drawn once they're in and nothing moves after.
        let waiting = (usual.data == nil && usual.error == nil) || (heart.data == nil && heart.error == nil)
        // The night before stays on screen while the next one loads, but not when that fails: it isn't the one the picker names.
        let shown = night.data.flatMap { n in waiting || (night.error != nil && n.date != (dashboard.date ?? n.today)) ? nil : n }
        let reading = shown.map { NightReading($0, usual: usual.data, naps: naps($0), shown: dashboard.cardShown) }
        let main = Group {
            if let reading {
                if reading.empty {
                    Panel { none(reading.night) }
                } else if reading.hidden {
                    Panel {
                        Empty("Everything about the night is hidden") {
                            Button("Choose what Sleep shows") { dashboard.open(AppRoute(.profile, query: ["tab": "show", "page": "sleep"])) }.buttonStyle(.btn)
                        }
                    }
                } else if reading.main {
                    SleepNightPanel(reading: reading, usual: usual.data, days: heart.data ?? [])
                }
            } else {
                Loading(error: night.error, what: "this night") { night.again += 1 }
            }
        }
        .refreshing(night.loading && reading != nil)
        let also = Group {
            if let reading, !reading.empty, !reading.rest.isEmpty {
                Panel("Also from this night") {
                    Stats(items: reading.rest.map { r in
                        Stats.Item(name: r.name, value: r.value, note: r.note, at: r.at, open: r.metric.map { key in { dashboard.showMetric(key, page: .sleep, date: dashboard.date) } })
                    }, minimum: 130)
                }
            }
        }
        .refreshing(night.loading)
        let hidden = Group { if let reading, !reading.empty, !reading.hidden { HiddenHere(ids: Cards.all.filter { $0.page == .sleep }.map(\.id)) } }
        DuoPanes(anchor: .secondary) {
            VStack(alignment: .leading, spacing: 14) {
                tabs
                nav
                also
            }
            .padding(.vertical, 16)
        } secondary: {
            VStack(alignment: .leading, spacing: 14) {
                main.id("sleep.night")
                hidden.id("sleep.hidden")
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        } single: {
            VStack(alignment: .leading, spacing: 14) {
                tabs.id("sleep.tabs")
                nav.id("sleep.day")
                main.id("sleep.night")
                also.id("sleep.also")
                hidden.id("sleep.hidden")
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        }
    }

    private func naps(_ night: SleepNightDetail) -> [TimelineEvent] {
        guard let line = dashboard.summary?.timeline, line.date == night.date else { return [] }
        return line.events.filter { $0.kind == "nap" }
    }

    @ViewBuilder private func none(_ night: SleepNightDetail) -> some View {
        if case .night(let last) = night.lastNight {
            Empty(night.date == night.today ? "No sleep recorded for last night" : "No sleep recorded for this night", "Your watch or strap may not have sent it yet.") {
                Button("Show the night to \(Fmt.day(last))") { Task { await dashboard.show(date: last == night.today ? nil : last) } }.buttonStyle(.btn)
            }
        } else {
            SleepNoNights()
        }
    }
}

/// What the page says of one night, from the night, the usual of its figures, and what the person chose to show.
struct NightReading {
    /// One of the night's figures: `metric` opens its sheet.
    struct Figure {
        let name: String
        let value: String
        var note: String?
        var metric: MetricKey?
        var at: Against?
    }

    struct Part: Identifiable {
        let stage: StageLook
        let hours: Double
        let share: Int
        let at: Against?
        var id: String { stage.key }
    }

    let night: SleepNightDetail
    let shown: (String) -> Bool
    let asleep: Double?
    /// The night's sleep with its usual; nil when there's no reading of it.
    let total: Point?
    let at: Against?
    let times: String
    let parts: [Part]
    let rest: [Figure]

    var empty: Bool { night.asleepHours == nil && night.fellAsleep == nil && night.segments.isEmpty }
    var main: Bool { ["sleep.total", "sleep.timeline", "sleep.stages"].contains(where: shown) }
    var hidden: Bool { !main && rest.isEmpty }

    static let sources = ["apple": "Apple Health", "whoop": "WHOOP", "noop": "NOOP", "fitbit": "Fitbit"]
    /// Why a night has its stages' totals, but not when each one was.
    static let noTimes = [
        "whoop": "WHOOP shares each stage's total, not when in the night it happened.",
        "noop": "NOOP's export has this night's stage totals, not when in the night each happened.",
        "fitbit": "The Fitbit export has this night's stage totals, not when in the night each happened.",
    ]
    /// The iPhone app sends the last month's nights again once, with their stages (SyncState.recentDays).
    static let resentDays = 30

    static func percent(_ v: Double) -> String { "\(Fmt.number(v))%" }

    /// The night's figures come rounded to a hundredth of an hour, which can read a minute off the same night elsewhere.
    static func exact(_ hours: Double, _ at: Point?) -> Double { at.flatMap { abs($0.value - hours) < 0.006 ? $0.value : nil } ?? hours }

    init(_ night: SleepNightDetail, usual: Trends?, naps: [TimelineEvent], shown: @escaping (String) -> Bool) {
        self.night = night
        self.shown = shown
        let pointOf = { (metric: String) in usual?[metric]?.first { $0.date == night.date } }
        let with = { (p: Point?, value: Double) in p.map { Point(date: $0.date, value: value, low: $0.low, high: $0.high) } }
        let asleep = night.asleepHours.map { Self.exact($0, pointOf("sleep_hours")) }
        self.asleep = asleep
        total = asleep.flatMap { with(pointOf("sleep_hours"), $0) }
        at = total.flatMap { Against($0, format: Fmt.hoursMinutes) }

        // WHOOP's and NOOP's records begin on getting into bed; the others' at the first moment asleep.
        let record = night.source == "whoop" || night.source == "noop", first = night.segments.first
        let bed = record ? night.fellAsleep : first?.stage == "in_bed" ? first?.start : nil
        let said = [bed.map { "in bed at \(Fmt.clock($0))" }, record ? nil : night.fellAsleep.map { "asleep at \(Fmt.clock($0))" }, night.wokeUp.map { "up at \(Fmt.clock($0))" }]
            .compactMap { $0 }.joined(separator: ", ")
        times = said.isEmpty ? "" : said.prefix(1).uppercased() + said.dropFirst() + "."

        let stages = night.stageTotals, whole = stages?.total ?? 0
        // From the top of the chart down: awake first, deep last.
        parts = whole > 0 ? StageLook.all.reversed().map { stage in
            let point = pointOf(stage.key), hours = Self.exact(stages!.hours(String(stage.key.dropFirst(6))), point)
            return Part(stage: stage, hours: hours, share: Int((hours / whole * 100).rounded()), at: with(point, hours).flatMap { Against($0, format: Fmt.hoursMinutes) })
        } : []

        var rest: [Figure] = []
        let score = { (metric: MetricKey, name: String, value: Double, note: String) in
            Figure(name: name, value: Self.percent(value), note: note, metric: metric, at: with(pointOf(metric.rawValue), value).flatMap { Against($0, format: Self.percent) })
        }
        if shown("sleep.insights"), let minutes = night.latencyMin {
            let words = night.insights.first { $0.id == "latency" }?.text
            rest.append(Figure(name: "Time to fall asleep", value: Fmt.duration(minutes: minutes), note: words?.replacing(/^You fell asleep |\.$/, with: "")))
        }
        if shown("sleep.score"), let v = night.performance {
            rest.append(score(.sleepPerformance, "Sleep performance", v, "\(night.source == "noop" ? "NOOP's estimate" : "WHOOP's score") of the sleep you got against the sleep you needed"))
        }
        if shown("sleep.efficiency"), let v = night.efficiency {
            let inBed = night.inBedHours.map { "the \(Fmt.hoursMinutes(Self.exact($0, pointOf("sleep_in_bed"))))" }
            rest.append(score(.sleepEfficiency, "Sleep efficiency", v, "Time asleep as a share of \(inBed ?? "time") in bed"))
        }
        if shown("sleep.total"), !naps.isEmpty {
            let minutes = naps.reduce(0) { sum, n in sum + ((SleepClock.time(n.end) ?? 0) - (SleepClock.time(n.start) ?? 0)) / 60 }
            rest.append(Figure(name: naps.count > 1 ? "Naps" : "Nap", value: Fmt.duration(minutes: minutes),
                               note: "\(naps.map { "\(Fmt.clock($0.start)) to \(Fmt.clock($0.end))" }.joined(separator: ", ")), counted in the total"))
        }
        self.rest = rest
    }

    /// Under the stages of a night without its stages through the night.
    var noTimes: String {
        if let words = night.source.flatMap({ Self.noTimes[$0] }) { return words }
        return Fmt.daysBetween(night.date, night.today) <= Self.resentDays
            ? "The stages through the night arrive once the healthOS iPhone app is updated and syncs."
            : "The stages through the night aren't available for this night."
    }
}

/// How long, when, and how deep.
private struct SleepNightPanel: View {
    let reading: NightReading
    let usual: Trends?
    let days: [DayData]
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let night = reading.night, total = reading.shown("sleep.total")
        Panel(total ? reading.asleep.map { "You slept \(Fmt.hoursMinutes($0))" } ?? "Your night" : nil, note: reading.at == .within ? Against.within.words : nil,
              onOpen: { dashboard.showMetric(.sleepHours, page: .sleep, date: dashboard.date) }) {
            if total {
                UsualChip(at: reading.at)
                let source = dashboard.status?.demo == true ? nil : night.source.flatMap { NightReading.sources[$0] }
                if !reading.times.isEmpty || source != nil {
                    (Text(reading.times.isEmpty ? "" : "\(reading.times) ").foregroundStyle(Palette.ink) + Text(source.map { "From \($0)." } ?? "").foregroundStyle(Palette.muted))
                        .font(.app(.text))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let point = reading.total {
                    UsualStrip(point: point, past: (usual?["sleep_hours"] ?? []).filter { $0.date < night.date }, format: Fmt.hoursMinutes)
                }
            }
            if reading.shown("sleep.timeline") { NightPanel(night: night, days: days, note: night.staged ? "Deeper sleep reaches lower" : nil) }
            if reading.shown("sleep.stages") {
                if reading.parts.isEmpty {
                    quiet("No stages for this night. Apple Watch, WHOOP and Fitbit all record them.")
                } else {
                    if !night.staged { share }
                    Stats(items: reading.parts.map { .init(name: $0.stage.label, value: Fmt.hoursMinutes($0.hours), note: "\($0.share)% of the night", at: $0.at, color: $0.stage.color) })
                    if !night.staged { quiet(reading.noTimes) }
                }
            }
        }
    }

    private func quiet(_ words: String) -> some View { Text(words).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }

    /// Each stage's share of the night, when there's no chart of it.
    private var share: some View {
        GeometryReader { geo in
            let whole = reading.parts.reduce(0) { $0 + $1.hours }, room = geo.size.width - CGFloat(reading.parts.count - 1) * 2
            HStack(spacing: 2) { ForEach(reading.parts) { $0.stage.color.frame(width: max(2, room * $0.hours / whole)) } }
        }
        .frame(height: 14)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
