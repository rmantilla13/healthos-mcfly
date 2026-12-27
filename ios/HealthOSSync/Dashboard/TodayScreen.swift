import SwiftUI

/// The Home page, the web's (src/pages/Home.tsx). It opens with the day and a sentence about it, so the navigation bar
/// is hidden here.
struct TodayScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        // No server, sign-in and a server whose sign-in isn't set up are the shell's (PhaseGate); the rest is Home's.
        PhaseGate {
            switch dashboard.phase {
            case .unavailable(let message):
                Unavailable("Can't load your dashboard", systemImage: "wifi.exclamationmark", description: message) {
                    Button("Try again") { Task { await dashboard.start() } }
                }
            case .ready:
                if let summary = dashboard.summary {
                    // One person's, on one server: after Change server or someone else's sign-in, everything read here
                    // starts again from nothing.
                    TodayContent(summary: summary).id(Self.identity(of: dashboard))
                } else {
                    ProgressView()
                }
            default:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
        .toolbar(.hidden, for: .navigationBar)
        .task { await dashboard.startIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: .healthOSSynced)) { _ in
            Task { await dashboard.refreshIfChanged(includeStatus: false) }
        }
    }

    /// Whose Home this is: the server and the person, as Nutrition's page (`NutritionScreen.identity`).
    static func identity(of dashboard: Dashboard) -> String {
        NutritionScreen.identity(server: Config.serverURL(), user: dashboard.status?.user?.id ?? dashboard.account?.id)
    }
}

/// Home: the day in a sentence, then every reading against your own usual, beside the body it was taken from. A reading,
/// or its point on the body, opens what it means. Under them, the day's food and journal, and the extras a person turned
/// on in "Choose what Home shows". Two parts only the iPhone has: live heart rate and, while tracking is on, the cycle.
///
/// On the open iPhone Duo sideways, the day, its sentence and the body sit still on the leading side of the fold and the
/// rest scrolls on the trailing side. What has to outlast that swap (the reads, the sheets, the timeline's moment) is
/// kept here, above it (P4).
struct TodayContent: View {
    let summary: Summary
    @Environment(Dashboard.self) private var dashboard
    @Environment(AppModel.self) private var sync
    @State private var day = Loaded<HomeDay>()
    @State private var food = Loaded<[FoodEntry]>()
    @State private var journal = Loaded<JournalData?>()
    @State private var cycle = Loaded<CycleData?>()
    @State private var choosing = false
    @State private var live = false
    /// While a moment is picked on the timeline, the body's heart keeps its pace.
    @State private var bpm: Double?

    var body: some View {
        let date = summary.date, today = summary.today
        // Nothing is asked for while its row is hidden, Nutrition is off, or the log doesn't go back that far.
        let back = Fmt.daysBetween(date, today), wantsFood = HomeLog.foodShown(dashboard) && dashboard.nutritionOn && back < HomeLog.kept
        let wantsJournal = HomeLog.journalShown(dashboard), tracks = dashboard.cycleTrackingOn
        DuoPage { _ in
            HomePage(summary: summary, day: $day, food: food, journal: journal, cycle: tracks ? cycle.data ?? nil : nil, bpm: $bpm, choose: { choosing = true }, live: { live = true })
        }
        .refreshable { await sync.syncAll(force: true) }
        .reads($day, date) { d in
            let summary = d.summary ?? summary
            let trends = try await d.trends(Reading.metrics(HomeDay.signals), days: 30, usual: true, date: summary.date == summary.today ? nil : summary.date)
            return HomeDay(summary: summary, trends: trends)
        }
        .reads($food, "\(date)|\(wantsFood)") { d in wantsFood ? try await d.loadFoodLog(days: back + 1)?.entries.filter { $0.date == date } ?? [] : [] }
        .reads($journal, "\(date)|\(wantsJournal)") { d in wantsJournal ? try await d.journal(days: back + 1) : nil }
        .reads($cycle, tracks) { d in tracks ? try await d.cycle() : nil }
        // Another day's are never shown for this one.
        .onChange(of: date) { (food.data, journal.data, bpm) = (nil, nil, nil) }
        .sheet(isPresented: $choosing) { EditWidgetsSheet { dashboard.open(AppRoute(.profile, query: ["tab": "show"])) } }
        .sheet(isPresented: $live) { LiveHeartRateView() }
    }
}

struct HomePage: View {
    /// The day asked for; `day` is the one that has come.
    let summary: Summary
    @Binding var day: Loaded<HomeDay>
    let food: Loaded<[FoodEntry]>
    let journal: Loaded<JournalData?>
    let cycle: CycleData?
    @Binding var bpm: Double?
    let choose: () -> Void
    let live: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.duoScopeHeight) private var height

    /// Under a resting heart rate flag, in the luteal or menstrual phase. The summary never mentions the cycle.
    private static let cycleNote = "Temperature and resting heart rate often run a little higher in this part of your cycle."

    var body: some View {
        // A day arrives whole: until it has, the one before stays up as it was, dimmed.
        let shown = day.data.flatMap { day.error == nil || $0.summary.date == summary.date ? $0 : nil }
        let readings = shown?.readings(units: dashboard.units, shown: dashboard.cardShown) ?? []
        let wanted = HomeDay.signals.contains { $0.card.map(dashboard.cardShown) ?? false }
        let drawn = wanted && !readings.isEmpty && Perspective.of(dashboard.status?.settings) != .stats
        DuoPanes(anchor: .secondary) {
            VStack(alignment: .leading, spacing: 14) {
                HomeBar(summary: summary)
                if let shown, wanted { say(shown, readings) }
                if let shown, drawn { map(shown, readings).frame(minHeight: 260, maxHeight: .infinity) }
            }
            .padding(.vertical, 16)
            .frame(maxHeight: drawn ? height : nil, alignment: .top)
        } secondary: {
            VStack(alignment: .leading, spacing: 14) {
                notices
                rows(shown, readings, wanted: wanted, body: false)
            }
                .scrollTargetLayout()
                .padding(.vertical, 16)
        } single: {
            VStack(alignment: .leading, spacing: 14) {
                HomeBar(summary: summary).id("home.bar")
                notices
                if let shown, wanted { say(shown, readings).id("home.sayRow") }
                rows(shown, readings, wanted: wanted, body: drawn)
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder private var notices: some View {
        let all = HomeNotices()
        if all.shows(dashboard) { all.id("home.notices") }
    }

    private var waiting: Bool { day.loading || day.data?.summary.date != summary.date }

    private func say(_ shown: HomeDay, _ readings: [Reading]) -> some View {
        HomeSay(readings: readings, past: shown.summary.date != shown.summary.today).refreshing(waiting)
    }

    private func map(_ shown: HomeDay, _ readings: [Reading]) -> some View {
        let latest = { (id: String) in readings.first { $0.signal.id == id }?.latest.value }
        return BodyMap(variant: .of(dashboard.status?.settings), points: readings.map { BodyPoint($0.signal, $0, dashboard.units) },
                       bpm: bpm ?? latest("resting_hr"), breaths: latest("resp_rate")) { id in
            if let r = readings.first(where: { $0.signal.id == id }) { open(r, on: shown) }
        }
    }

    private func open(_ r: Reading, on shown: HomeDay) {
        guard let sheet = r.signal.sheet else { return dashboard.open(AppRoute(.body, query: ["about": r.signal.id])) }
        dashboard.showMetric(sheet, page: r.signal.id == "sleep_hours" ? .sleep : r.signal.total ? .activity : .vitals, date: shown.summary.date == shown.summary.today ? nil : shown.summary.date)
    }

    @ViewBuilder private func rows(_ shown: HomeDay?, _ readings: [Reading], wanted: Bool, body: Bool) -> some View {
        if let shown {
            let s = shown.summary, isToday = s.date == s.today, phase = isToday ? cycle?.phase : nil
            Group {
                if !s.flags.isEmpty {
                    VStack(spacing: 14) {
                        ForEach(s.flags) { f in
                            Notice("\(f.title). \(f.text)" + (f.id.hasPrefix("rhr") && phase?.luteal == true ? " \(Self.cycleNote)" : ""), tone: f.caution ? .watch : nil, icon: "heart") {
                                let route = f.page.flatMap { AppRoute(page: $0) } ?? .vitals
                                Button("Open \(route.title)") { dashboard.open(route) }.buttonStyle(.btn(small: true))
                            }
                        }
                    }
                    .id("home.flags")
                }
                if wanted, !readings.isEmpty { HomeReadings(readings: readings, today: s.today) { open($0, on: shown) }.id("home.readings") }
                if body { map(shown, readings).frame(height: min(520, max(320, (height ?? 700) * 0.7))).id("home.body") }
            }
            .refreshing(waiting)
            HomeLog(day: summary.date, today: summary.today, food: food, journal: journal, live: live).id("home.log")
            Group {
                if let cycle, let phase { CycleCard(cycle: cycle, phase: phase).id("home.cycle") }
                if let timeline = s.timeline, dashboard.cardShown("home.timeline") {
                    TimelinePanel(timeline: timeline, day: s.date, today: s.today) { bpm = $0 }.id("home.timeline")
                }
                if HomeWeek.shows(s, dashboard) { HomeWeek(summary: s).id("home.week") }
            }
            .refreshing(waiting)
        } else {
            Loading(error: day.error, what: "your readings") { day.again += 1 }.id("home.loading")
        }
        HomeEnd(choose: choose).id("home.end")
    }
}

extension ISO8601DateFormatter {
    /// Accepts timestamps with or without fractional seconds.
    static let flexible: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    func flexibleDate(_ s: String) -> Date? {
        date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
