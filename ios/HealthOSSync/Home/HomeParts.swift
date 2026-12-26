import SwiftUI

/// The bar over Home (Shell.tsx on a phone): the day, the demo note and search. The sentence under it is the title.
struct HomeBar: View {
    let summary: Summary
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        // The next button goes back to today rather than to a date.
        let date = Binding<String?>(get: { summary.date >= summary.today ? nil : summary.date }, set: { day in
            Task { await dashboard.show(date: day.flatMap { $0 >= summary.today ? nil : $0 }) }
        })
        WrapLayout(spacing: 8, lineSpacing: 0) {
            DayNav(today: summary.today, date: date, long: true)
            if dashboard.status?.demo ?? summary.demo ?? false { DemoChip() }
            if SearchScreen.ready {
                Button { dashboard.searchOpen = true } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.btnPlain).accessibilityLabel("Search").accessibilityIdentifier("search")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The lines above the page: a load that failed, nothing connected yet, and once, that family can see you.
struct HomeNotices: View {
    @Environment(Dashboard.self) private var dashboard

    static let connect = "Your pages fill in once healthOS has readings: from WHOOP, the healthOS iPhone app, or a NOOP or Fitbit export."
    static let family: LocalizedStringKey = "Your family can see your daily status and your last 30 days on the [Family](healthos://family) page. You can turn that off in [Profile](healthos://profile?tab=sharing)."

    func shows(_ d: Dashboard) -> Bool { d.error != nil || Self.noSources(d.status) || d.showsFamilyNotice }

    /// App.tsx noSources, on what the status says; a status that names neither Apple Health nor WHOOP says nothing.
    static func noSources(_ s: ServerStatus?) -> Bool {
        guard let s, s.apple != nil || s.whoop != nil else { return false }
        return s.demo != true && s.apple?.lastImport == nil && s.apple?.lastSync == nil && s.whoop?.connected != true
            && s.noop?.lastImport == nil && s.fitbit?.lastImport == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let error = dashboard.error {
                Notice(error, tone: .error, icon: "exclamationmark.circle") { Button("Try again") { Task { await dashboard.load() } }.buttonStyle(.btn(small: true)) }
            }
            if Self.noSources(dashboard.status) {
                Notice(Self.connect, icon: "link") { Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btnPrimary) }
                    .accessibilityIdentifier("noSources")
            }
            if dashboard.showsFamilyNotice {
                Notice(Text(Self.family), icon: "person.2") {
                    Button("Got it") { Task { await dashboard.dismissFamilyNotice() } }.buttonStyle(.btn).accessibilityIdentifier("familyNoticeGotIt")
                }
                .tint(Palette.accent)
                .environment(\.openURL, OpenURLAction { dashboard.open(url: $0) ? .handled : .systemAction })
            }
        }
    }
}

/// What was logged and written that day, and the ways to add more; and the heart rate now, which only the iPhone has.
/// What was written stays on the Journal page: this only says that it was.
struct HomeLog: View {
    let day: String
    let today: String
    /// nil: not asked for, or a server without it.
    let food: Loaded<[FoodEntry]>
    let journal: Loaded<JournalData?>
    let live: () -> Void
    @Environment(Dashboard.self) private var dashboard

    /// The log goes back this many days.
    static let kept = 31
    static let unread = "Couldn't be loaded"
    /// Keeps a line's place until what it says has loaded.
    private static let waiting = "\u{a0}"

    static func foodShown(_ d: Dashboard) -> Bool { d.status != nil && d.cardShown("home.nutrition") }
    static func journalShown(_ d: Dashboard) -> Bool { d.cardShown("home.journal") }

    /// "3 entries today, 1,240 kcal". No calories for people who chose not to see them.
    static func said(_ all: [FoodEntry], day: String, today: String, mode: NutritionMode?) -> String {
        let entries = all.filter { $0.date == day }, when = day == today ? "today" : "that day"
        let kcal = mode == .all ? entries.reduce(0) { $0 + ($1.values["energy_kcal"] ?? 0) } : 0
        let food = entries.filter { !($0.values.count == 1 && $0.values["water_ml"] != nil) }.count
        if food > 0 { return "\(food) \(food == 1 ? "entry" : "entries") \(when)" + (kcal > 0 ? ", \(Fmt.number(kcal)) kcal" : "") }
        return entries.isEmpty ? "Nothing logged \(when)" : "Only water \(when)"
    }

    static func written(_ entries: [JournalEntry], day: String, today: String) -> (note: String, button: String) {
        let latest = entries.first { $0.date == day }, past = day != today
        return (latest.map { "Written at \(Fmt.clockTime($0.time))" } ?? (past ? "Nothing written that day" : "How are you feeling today?"),
                past ? "Open Journal" : latest != nil ? "Write more" : "Write a check-in")
    }

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            if Self.foodShown(dashboard) {
                let on = dashboard.nutritionOn, back = Fmt.daysBetween(day, today)
                PanelRow("Nutrition", note: !on ? "Keep track of what you eat and drink." : back >= Self.kept ? "The log here goes back a month"
                    : food.data.map { Self.said($0, day: day, today: today, mode: dashboard.nutritionMode) } ?? (food.error != nil ? Self.unread : Self.waiting), icon: AppPage.nutrition.symbol) {
                    Button(!on ? "Set it up" : back > 0 ? "Open Nutrition" : "Log food") { dashboard.open(on && back == 0 ? AppRoute(.nutrition, query: ["compose": "1"]) : .nutrition) }
                        .buttonStyle(.btn).accessibilityIdentifier("home.logFood")
                }
                Hairline()
            }
            // Read, and there's none: an older server without a journal.
            if Self.journalShown(dashboard), journal.data.map({ $0 != nil }) ?? true {
                let (note, button) = Self.written(journal.data??.entries ?? [], day: day, today: today)
                PanelRow("Journal", note: journal.data != nil ? note : journal.error != nil ? Self.unread : Self.waiting, icon: AppPage.journal.symbol) {
                    Button(button) { dashboard.open(day == today ? AppRoute(.journal, query: ["new": "1"]) : .journal) }.buttonStyle(.btn).accessibilityIdentifier("home.checkin")
                }
                Hairline()
            }
            PanelRow("Live heart rate", note: "From a strap or your Watch", icon: "heart") {
                Button("Measure", action: live).buttonStyle(.btn).accessibilityLabel("Measure live heart rate").accessibilityIdentifier("liveHeartRate")
            }
            Hairline()
        }
    }
}

/// Monday to the day shown, each figure next to the same days of the week before; under it, what else stands out lately.
struct HomeWeek: View {
    let summary: Summary
    @Environment(Dashboard.self) private var dashboard

    static func week(_ s: Summary, _ d: Dashboard) -> WeekSummary? { d.cardShown("home.week") ? s.week : nil }
    /// Beside the week's own figures, only what they don't already say: these look back seven days, so the two could disagree.
    static func insights(_ s: Summary, _ d: Dashboard) -> [Insight]? {
        guard d.cardShown("home.insights") else { return nil }
        let week = week(s, d) != nil
        return (s.insights ?? []).filter { !week || !["sleep", "rhr", "hrv", "steps"].contains($0.id) }
    }
    static func shows(_ s: Summary, _ d: Dashboard) -> Bool { week(s, d) != nil || insights(s, d) != nil }

    static func span(_ w: WeekSummary) -> String { (w.start == w.end ? [w.start] : [w.start, w.end]).map { Fmt.day($0, "EEEE") }.joined(separator: " to ") }

    /// nil without a week before; changes too small to mean anything say so.
    static func change(_ now: Double, _ before: Double?, small: Double, _ write: (Double) -> String, more: String, less: String) -> String? {
        guard let before else { return nil }
        let by = now - before
        return abs(by) < small ? "about the same" : "\(write(abs(by))) \(by > 0 ? more : less)"
    }

    static func figures(_ w: WeekSummary, today: String) -> [Stats.Item] {
        let percent = { (of: Double?) in { (v: Double) in "\(Fmt.number(v / (of ?? 1) * 100))%" } }
        let notes = { (n: [String?]) in n.compactMap { $0 }.joined(separator: "\n") }
        var items: [Stats.Item] = []
        if let v = w.sleep.avg {
            items.append(.init(name: "Sleep a night", value: Fmt.hoursMinutes(v), note: notes([change(v, w.sleep.prev, small: 5.0 / 60, { Fmt.hoursMinutes($0) }, more: "more", less: "less")])))
        }
        if let v = w.steps.avg {
            items.append(.init(name: "Steps a day", value: Fmt.number(v), note: notes([
                change(v, w.steps.prev, small: (w.steps.prev ?? 0) * 0.05, percent(w.steps.prev), more: "more", less: "fewer"),
                w.end == today ? "up to yesterday" : nil, w.steps.goalDays > 0 ? "goal met on \(w.steps.goalDays) of \(w.steps.daysWithData) days" : nil])))
        }
        items.append(.init(name: "Workouts", value: "\(w.workouts.count)", note: w.workouts.count > 0 ? "\(Fmt.duration(minutes: w.workouts.minutes)) in all" : nil))
        if let v = w.restingHr.avg {
            items.append(.init(name: "Resting heart rate", value: Fmt.number(v), unit: "bpm", note: notes([change(v, w.restingHr.prev, small: 1, { "\(Fmt.number($0, 1)) bpm" }, more: "higher", less: "lower")])))
        }
        if let v = w.hrv.avg {
            items.append(.init(name: "Heart rate variability", value: Fmt.number(v), unit: "ms", note: notes([change(v, w.hrv.prev, small: (w.hrv.prev ?? 0) * 0.03, percent(w.hrv.prev), more: "higher", less: "lower")])))
        }
        if let v = w.recovery.avg {
            items.append(.init(name: "Recovery", value: Fmt.number(v), unit: "%", note: notes([change(v, w.recovery.prev, small: 3, { "\(Fmt.number($0)) points" }, more: "higher", less: "lower")])))
        }
        return items.map { $0.note == "" ? .init(name: $0.name, value: $0.value, unit: $0.unit) : $0 }
    }

    static func symbol(_ icon: String) -> String {
        switch icon {
        case "trend-up": "chart.line.uptrend.xyaxis"
        case "trend-down": "chart.line.downtrend.xyaxis"
        case "moon": "moon"
        case "shield": "checkmark.shield"
        case "sun": "sun.max"
        case "steps": "figure.walk"
        case "heart": "heart"
        default: "sparkles"
        }
    }

    var body: some View {
        let week = Self.week(summary, dashboard), insights = Self.insights(summary, dashboard)
        Panel(week != nil ? "This week" : "Lately", note: week.map { "\(Self.span($0)), next to the same days last week" }) {
            if let week { Stats(items: Self.figures(week, today: summary.today), minimum: 130) }
            if let insights, !insights.isEmpty {
                VStack(spacing: 0) {
                    ForEach(insights) { i in
                        if week != nil || i.id != insights.first?.id { Hairline() }
                        PanelRow(i.text, note: Fmt.daysBetween(i.date, summary.date) > 1 ? "As of \(Fmt.day(i.date))" : nil, icon: Self.symbol(i.icon),
                                 open: { if let route = AppRoute(page: i.page) { dashboard.open(route) } }) { EmptyView() }
                    }
                }
            } else if week == nil {
                Text("This fills in after a week or two of readings.").font(.app(.text)).foregroundStyle(Palette.muted)
            }
        }
    }
}

// MARK: - Sync

/// How fresh this person's data is: syncing now, synced within the last 24 hours, or not for longer than that, or never.
enum SyncFreshness: Equatable {
    case syncing
    case synced(Date)
    case stale(Date?)

    /// Longer than this since the last sync that went through, and it reads "Last synced".
    static let staleAfter: TimeInterval = 24 * 60 * 60

    static func of(syncing: Bool, last: Date?, now: Date) -> SyncFreshness {
        if syncing { return .syncing }
        guard let last, now.timeIntervalSince(last) <= staleAfter else { return .stale(last) }
        return .synced(last)
    }

    /// The last sync that went through, from what's kept across launches as well as this launch's: this iPhone's last
    /// Apple Health push (background ones too) when it worked, a Sync this launch where a source synced (one where every
    /// source was skipped, signed out say, synced nothing), and the server's own last Apple Health and WHOOP syncs (another
    /// device's, or the server's hourly WHOOP refresh).
    static func lastSynced(report: SyncReport?, sources: SourcesSyncStatus?, status: ServerStatus?) -> Date? {
        var dates: [Date] = []
        if let report, report.ok { dates.append(report.finishedAt) }
        if let sources, sources.apple == .ok || sources.whoop == .ok { dates.append(sources.finishedAt) }
        if let s = status?.apple?.lastSync?.syncedAt, let d = ISO8601DateFormatter.flexible.flexibleDate(s) { dates.append(d) }
        if status?.whoop?.connected == true, let s = status?.whoop?.lastSync, let d = ISO8601DateFormatter.flexible.flexibleDate(s) { dates.append(d) }
        return dates.max()
    }

    /// "Syncing…", "Synced just now", "Synced 4 minutes ago", "Last synced 2 days ago", "Not synced yet".
    func words(now: Date) -> String {
        switch self {
        case .syncing: return "Syncing…"
        case .synced(let d): return now.timeIntervalSince(d) < 60 ? "Synced just now" : "Synced \(Self.ago(d, now))"
        case .stale(let d?): return "Last synced \(Self.ago(d, now))"
        case .stale(nil): return "Not synced yet"
        }
    }

    private static func ago(_ d: Date, _ now: Date) -> String {
        RelativeDateTimeFormatter.named.localizedString(for: min(d, now), relativeTo: now)
    }
}

private extension RelativeDateTimeFormatter {
    static let named: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.dateTimeStyle = .named
        f.unitsStyle = .full
        return f
    }()
}

/// The words, as on Home and in Profile.
struct SyncFreshnessLine: View {
    let freshness: SyncFreshness
    let now: Date

    var body: some View {
        Text(freshness.words(now: now))
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("syncStatus")
    }
}

/// When the readings last came in, a way to fetch them now, and Home's choices.
struct HomeEnd: View {
    let choose: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(AppModel.self) private var sync
    /// Beside the fold the button keeps its own edge: lined up with the words, it would reach onto it.
    @Environment(\.duoFold) private var fold

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !HomeNotices.noSources(dashboard.status) {
                WrapLayout(spacing: 12, lineSpacing: 0) {
                    let last = SyncFreshness.lastSynced(report: sync.last, sources: sync.sources, status: dashboard.status)
                    // Once a minute, so "4 minutes ago" moves on with the app open.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        SyncFreshnessLine(freshness: .of(syncing: sync.syncingSources || sync.syncing, last: last, now: context.date), now: context.date)
                    }
                    .frame(minHeight: 44)
                    Button("Sync now") { Task { await sync.syncAll(force: true) } }
                        .buttonStyle(.btnPlain(small: true))
                        .disabled(sync.syncingSources)
                        .accessibilityHint("Syncs Apple Health and WHOOP")
                        .accessibilityIdentifier("refresh")
                }
            }
            // Where the server can hide cards (its status names the list).
            if dashboard.status != nil, dashboard.cardsAvailable {
                Button("Choose what Home shows", action: choose).buttonStyle(.btnPlain).padding(.leading, fold.splits ? 0 : -16).accessibilityIdentifier("editWidgets")
            }
            PageFooter()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
