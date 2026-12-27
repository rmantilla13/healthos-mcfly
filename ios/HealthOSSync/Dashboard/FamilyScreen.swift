import SwiftUI
import UIKit

/// The Family board (GET /api/family), as on the web (src/pages/Family.tsx): everyone who shares, each against their own
/// usual and never against each other. A line per person, opening their last 30 days. Everything here is what the server
/// sends for a person who shares; turned off, you see no one and no one sees you.
///
/// Under More. A person's page is pushed over it (AppRoute.familyMember); the shell drops it whenever the board can't be
/// shown (asked to sign in again, another server), so no one's page outlives the board it came from.
struct FamilyScreen: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        PhaseGate { FamilyFrame { FamilyContent() } }
        // Other people's changes don't move your data version, so the board re-reads itself: on opening the tab, on
        // returning to the app, after your own data reloads, then every five minutes while it's on screen. The task
        // ends when the tab is left or the app goes to the background.
        .task(id: "\(scenePhase == .active)|\(dashboard.phase == .ready)|\(dashboard.generation)") {
            guard scenePhase == .active, dashboard.phase == .ready else { return }
            await dashboard.loadFamily()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Dashboard.familyRefresh))
                if Task.isCancelled { break }
                await dashboard.loadFamily(force: true)
            }
        }
    }
}

/// One column, on the leading side of the iPhone Duo's fold when it's open sideways: a person's row opens them.
private struct FamilyFrame<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        DuoPage(side: .leadingOfFold) { _ in
            DuoScroll {
                VStack(alignment: .leading, spacing: 12) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
            }
        }
        .refreshable { await dashboard.loadFamily(force: true) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
    }
}

private struct FamilyContent: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        switch dashboard.familyDisplay {
        case .needsAccounts: Panel("The Family board needs sign-in, so each person has their own account.") {}
        case .sharingOff: SharingOff()
        case .board(let board): FamilyBoardView(board: board)
        case .missing: Panel("Family isn't available on this server yet.") {}
        case .failed(let error): Loading(error: error, what: "the Family board") { Task { await dashboard.loadFamily(force: true) } }
        case .unavailable(let message): Loading(error: message, what: "the Family board") { Task { await dashboard.start() } }
        case .loading: Loading()
        }
    }
}

// MARK: - Board

struct FamilyBoardView: View {
    let board: FamilyBoard
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        FamilyStale()
        Panel {
            VStack(spacing: 0) {
                ForEach(Array(board.members.enumerated()), id: \.element.id) { i, m in
                    if i > 0 { Hairline() }
                    NavigationLink(value: AppRoute.familyMember(m.id)) { FamilyRow(member: m, today: board.today ?? m.today) }
                        .buttonStyle(RowPress())
                        .accessibilityIdentifier("family.\(m.id)")
                }
            }
        }
        if board.members.count == 1 {
            Panel("No one else is sharing yet") {
                Text("Other people with an account here show up once they share.").familyWords()
                if dashboard.account?.role == "admin" {
                    Button("Invite someone") { dashboard.open(.admin) }.buttonStyle(.btn)
                }
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            Text("Each person is compared only with their own last 30 days. A reading outside someone's usual can be a reason to check in with them.")
            Text("Everyone chooses what they share. [Change what you share](healthos://profile?tab=sharing)")
        }
        .modifier(FamilyFoot())
    }
}

/// The last check failed; what's on screen is from before it.
private struct FamilyStale: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View { Problem(dashboard.familyError.map { "Couldn't check for changes. \($0)" }) }
}

private struct FamilyFoot: ViewModifier {
    @Environment(Dashboard.self) private var dashboard

    func body(content: Content) -> some View {
        content
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in dashboard.open(url: url) ? .handled : .systemAction })
    }
}

private extension Text {
    /// A panel's quiet words.
    func familyWords() -> some View { font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
}

/// A person's line: who they are and how they're doing, their four numbers under it, and a chevron.
struct FamilyRow: View {
    let member: FamilyMember
    /// The viewer's today: a member a day ahead or behind says which day it is there.
    let today: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let known = Array(FamilyReading.of(member).prefix(4).filter(\.known))
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                FamilyWho(member: member, today: today)
                Chevron()
            }
            // Not a lazy grid: VoiceOver reads the row as one link, and leaves a lazy grid's numbers out.
            if !known.isEmpty {
                Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: known.count, by: columns)), id: \.self) { first in
                        GridRow {
                            ForEach(known[first..<min(first + columns, known.count)]) { number($0) }
                            // The last of an odd number keeps to its own column.
                            if first > 0, first + 1 == known.count, columns == 2 { Color.clear.frame(height: 0) }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func number(_ r: FamilyReading) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(r.name).font(.app(.small)).foregroundStyle(Palette.muted)
            Text(r.said(r.value))
                .font(.app(.text, weight: .semibold))
                .foregroundStyle(r.outside ? Palette.watch : Palette.ink)
                .monospacedDigit()
                .accessibilityLabel(r.spoken(r.value))
            if !r.note.isEmpty { Text(r.note).font(.app(.small)).foregroundStyle(Palette.muted) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Their picture, name and how they're doing; under it, what measures them and how fresh that is.
struct FamilyWho: View {
    let member: FamilyMember
    let today: String

    var body: some View {
        let m = member
        HStack(spacing: 12) {
            FamilyFace(member: m)
            VStack(alignment: .leading, spacing: 2) {
                WrapLayout(spacing: 8, lineSpacing: 4) {
                    (Text(FamilyText.name(m)).foregroundStyle(Palette.ink) + Text(m.isYou ? " (you)" : "").foregroundStyle(Palette.muted)).font(.app(.title))
                    if let phase = FamilyText.phase(m.cyclePhase) { Chip(phase) }
                    if m.demo { Chip("Demo data", tone: .quiet) }
                }
                if let standing = FamilyText.standing(m) {
                    Text(standing).font(.app(.text)).foregroundStyle(FamilyText.outside(m).isEmpty ? Palette.ink : Palette.watch)
                }
                let fresh = FamilyText.fresh(m, today: today)
                if !fresh.isEmpty { Text(fresh).font(.app(.small)).foregroundStyle(Palette.muted) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Their photo, or their initial when there's none (or it can't be loaded any more: they stopped sharing).
private struct FamilyFace: View {
    let member: FamilyMember
    @Environment(Dashboard.self) private var dashboard
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Palette.line
                Text(FamilyText.initial(member.name)).font(.app(fixedSize: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .task(id: "\(member.id)|\(member.avatarKey ?? "none")") {
            image = nil
            guard let version = member.avatarKey, let data = await dashboard.familyAvatar(id: member.id, version: version), !Task.isCancelled else { return }
            image = UIImage(data: data)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - One person

/// A person's last 30 days, as on the web's #/family?member=<id>. Pushed with only an id: the page looks the person up
/// on the board on screen, so it follows each re-read and is gone the moment they (or you) stop sharing, or the board
/// can't be shown. The tabs go to anyone else on the board, or back to everyone.
struct FamilyPersonScreen: View {
    @State private var id: String
    @Environment(Dashboard.self) private var dashboard

    init(id: String) { _id = State(initialValue: id) }

    var body: some View {
        FamilyFrame {
            switch dashboard.familyPerson(id) {
            case .shown(let member, let today):
                tabs
                FamilyStale()
                FamilyPersonPage(member: member, today: today).id(member.id)
            case .notOnBoard:
                tabs
                FamilyStale()
                Panel("This person isn't on the Family board right now.") {}
            case .noBoard:
                // Never the board itself: behind a sign-in screen it can still be in memory.
                switch dashboard.familyDisplay {
                case .sharingOff: SharingOff()
                case .loading: Loading()
                default: Panel("The Family board isn't available right now.") {}
                }
            }
        }
        .navigationTitle(AppPage.family.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var tabs: some View {
        if case .board(let board) = dashboard.familyDisplay {
            PageTabs(tabs: [PageTab(id: "", label: "Everyone")] + board.members.map { PageTab(id: $0.id, label: $0.isYou ? "You" : FamilyText.name($0)) },
                     selection: Binding { id } set: { if $0.isEmpty { dashboard.open(.family) } else { id = $0 } }, label: "People", wraps: true)
                // A tab's touch area reaches 8 past its word: not onto the open Duo's fold.
                .padding(.trailing, 8)
        }
    }
}

/// What a person's page may show.
enum FamilyPersonState {
    /// On the board on screen, as of its last read.
    case shown(FamilyMember, boardToday: String)
    /// The board is there and they're not on it: they stopped sharing (or left).
    case notOnBoard
    /// No board to show (sharing off, signed out, loading, another server): no one's page either.
    case noBoard

    var member: FamilyMember? { if case .shown(let m, _) = self { m } else { nil } }
}

extension Dashboard {
    /// A person's page draws only from the board the Family tab would show right now, never from a member kept from
    /// before: a board still in memory behind a sign-in screen, or one from before sharing went off, shows no one.
    func familyPerson(_ id: String) -> FamilyPersonState {
        guard phase == .ready, case .board(let board) = familyDisplay else { return .noBoard }
        guard let member = board.members.first(where: { $0.id == id }) else { return .notOnBoard }
        return .shown(member, boardToday: board.today ?? member.today)
    }
}

struct FamilyPersonPage: View {
    let member: FamilyMember
    let today: String
    @State private var cursor: String?

    var body: some View {
        let m = member
        let lanes = FamilyReading.of(m).filter { !$0.points.isEmpty }
        let lastLine = lanes.last { !$0.total }?.id
        FamilyWho(member: m, today: today).padding(.vertical, 10).accessibilityElement(children: .combine)
        if lanes.isEmpty {
            Panel("Nothing recorded in the last 30 days") {}
        } else {
            ChartPanel(title: "Last 30 days", table: FamilyReading.table(lanes, today: m.today)) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(lanes) { FamilyLane(reading: $0, today: m.today, cursor: $cursor, xLabels: $0.id == lastLine) }
                }
            }
        }
        Text(FamilyText.foot(m)).modifier(FamilyFoot())
    }
}

/// One reading over the 30 days, its words above its chart. Pointing at a day in any of them reads that day in all.
private struct FamilyLane: View {
    let reading: FamilyReading
    /// Their today, which ends the axis.
    let today: String
    @Binding var cursor: String?
    let xLabels: Bool

    var body: some View {
        let r = reading
        let value = cursor.map { day in r.points.first { $0.date == day }?.value } ?? r.value
        let label = "\(r.name), last 30 days"
        // Without a day the app can read, the axis is the readings' own.
        let from = FamilyText.isDay(today) ? Day.add(today, -29) : nil
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(r.name).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text(r.said(value))
                    .font(.app(.reading))
                    .foregroundStyle(r.outside && cursor == nil ? Palette.watch : Palette.ink)
                    .monospacedDigit()
                    .accessibilityLabel(r.spoken(value))
                Text(cursor.map { r.total && $0 == today ? "So far today" : Fmt.day($0, "EEEMMMd") } ?? r.note).font(.app(.small)).foregroundStyle(Palette.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            if r.total {
                StackedBars(rows: r.points.map { BarRow(date: $0.date, values: ["v": $0.value]) }, series: [BarSeries(key: "v", label: r.name, color: Palette.accent)],
                            format: r.write, tick: r.tick, label: label, height: 120, from: from, to: from == nil ? nil : today, cursor: $cursor, partial: today)
            } else {
                TrendChart(points: r.points, format: r.write, tick: r.tick, label: label, height: xLabels ? 112 : 98, from: from, to: from == nil ? nil : today, cursor: $cursor, xLabels: xLabels)
            }
        }
    }
}

// MARK: - Sharing

/// Family is off: the only thing to do here is turn it on.
private struct SharingOff: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Panel("Family is off") {
            Text("You don't see anyone, and nobody sees you.").familyWords()
            Text("Everyone who shares sees each other's sleep last night, recovery or heart rate variability, steps today, resting heart rate and training load, the last 30 days of each, and how they compare with their usual.").familyWords()
            Button("Turn on sharing") { Task { await turnOn() } }.buttonStyle(.btnPrimary).disabled(busy)
            Problem(error)
        }
    }

    private func turnOn() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await dashboard.setFamilySharing(true)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Wording

/// The board's words, ported from src/pages/Family.tsx so the app and the web read the same: each person against their
/// own usual, never a diagnosis.
enum FamilyText {
    private static let devices = ["whoop": "WHOOP", "watch": "Apple Watch", "iphone": "iPhone"]
    /// Only these three words, ever: never "ovulation" or "fertile", and nothing near the next period.
    private static let phases = ["period": "Period", "follicular": "Follicular phase", "luteal": "Luteal phase"]
    private static let signals = ["recovery": "recovery", "hrv": "hrv", "resting_hr": "resting_hr", "sleep": "sleep_hours"]

    static func name(_ m: FamilyMember) -> String {
        let n = m.name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Family member" : n
    }

    static func initial(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "·"
    }

    static func phase(_ phase: String?) -> String? { phase.flatMap { phases[$0] } }

    static func capital(_ s: String) -> String { s.hasPrefix("iPhone") ? s : s.prefix(1).uppercased() + s.dropFirst() }

    /// "yesterday", "3 days ago", "Dec 12": relativeDay in the middle of a sentence.
    static func when(_ date: String, _ today: String) -> String {
        guard isDay(date), isDay(today) else { return date }
        let s = Fmt.relativeDay(date, today: today)
        return s == "Today" || s == "Yesterday" ? s.lowercased() : s
    }

    /// Nothing new from any device, rather than only from the watch or WHOOP.
    private static func allQuiet(_ m: FamilyMember) -> Bool {
        m.status == "quiet" && (m.latestDataDate == nil || m.latestDataDate == m.quietSince)
    }

    /// The reasons this app knows, which the server gives for a reading clearly outside the person's own usual.
    static func outside(_ m: FamilyMember) -> [String] { m.reasons.filter { signals[$0] != nil } }

    /// The server's status and its reasons as one line; nil for a status this app doesn't know.
    static func standing(_ m: FamilyMember) -> String? {
        let usual = "\(m.isYou ? "your" : "their") usual"
        switch m.status {
        // Only a phone measures them, so there's nothing to compare.
        case nil: return "Heart readings need a watch or WHOOP"
        case "learning": return Usual.none
        case "good": return "Within \(usual)"
        case "quiet": return m.quietSince.map { "Last \(allQuiet(m) ? "" : "watch or WHOOP ")data was \(when($0, m.today))" } ?? "No data yet"
        case "off", "check":
            func names(_ above: Bool) -> String {
                outside(m).filter { ($0 == "resting_hr") == above }.compactMap { Signal.of(signals[$0]!)?.inline }.joined(separator: " and ")
            }
            let parts = [(names(false), "below"), (names(true), "above")].filter { !$0.0.isEmpty }.map { "\($0.0) \($0.1)" }
            return capital("\(parts.isEmpty ? "outside" : parts.joined(separator: " and ")) \(usual)")
        default: return nil
        }
    }

    /// "WHOOP and iPhone, last data today. It's Sunday there".
    static func fresh(_ m: FamilyMember, today: String) -> String {
        let last = allQuiet(m) ? nil : m.latestDataDate.map { "last data \(when($0, m.today))" }
        let measured = [m.devices.compactMap { devices[$0] }.joined(separator: " and "), last ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        let there = m.today != today && isDay(m.today) ? "It's \(Fmt.day(m.today, "EEEE")) there" : ""
        return capital([measured, there].filter { !$0.isEmpty }.joined(separator: ". "))
    }

    static func foot(_ m: FamilyMember) -> AttributedString {
        var text = m.isYou ? "This is what the others on the board can see. " : "Only what \(name(m)) shares is here. "
        if m.sleep?.usual != nil || m.readiness?.usual != nil || m.restingHr?.usual != nil {
            text += "Usual is \(m.isYou ? "your" : "their") own average over the 30 days before. "
        }
        // The name is the person's own words: only the link is read as markdown.
        return AttributedString(text) + (m.isYou ? (try? AttributedString(markdown: "[Open your full dashboard](healthos://home)")) ?? "" : "")
    }

    static func isDay(_ s: String) -> Bool { s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
}

// MARK: - Readings

/// One of a person's readings (readingsOf in Family.tsx). The board shows the first four; their page charts every one
/// that has data.
struct FamilyReading: Identifiable {
    let id: String
    var name: String
    var write: (Double) -> String
    var tick: TickFormat = FamilyReading.tick("")
    /// The latest, and what there is to say about it: when it's from if that isn't today, and their usual.
    var value: Double?
    var note: String
    /// The server gave this one as a reason: it's clearly outside their own usual.
    var outside = false
    /// The last 30 days.
    var points: [Point]
    /// An amount that grows through the day: bars, and today's is only so far.
    var total = false

    /// One with nothing in the 30 days isn't shown on the board.
    var known: Bool { value != nil || !points.isEmpty }

    func said(_ value: Double?) -> String { value.map(write) ?? "—" }
    func spoken(_ value: Double?) -> String { value.map(write) ?? "None" }

    private static func tick(_ suffix: String) -> TickFormat {
        { v, step in (step >= 1000 ? Fmt.compact(v) : Fmt.number(v, ChartMath.stepDigits(step))) + suffix }
    }

    /// A reading's one name and way of being written. None of these differ between metric and imperial.
    private static func named(_ id: String, value: Double?, note: String, points: [Point]) -> FamilyReading {
        let signal = Signal.of(id)!
        return FamilyReading(id: id, name: signal.name, write: { signal.written($0, .metric) }, value: value, note: note, points: clean(points))
    }

    private static func say(_ parts: String?...) -> String { FamilyText.capital(parts.compactMap { $0 }.joined(separator: ", ")) }

    /// Now, else the last one in the 30 days, with its day.
    private static func level(_ id: String, _ m: FamilyMember, value: Double?, date: String?, usual: Double?, points: [Point]) -> FamilyReading {
        let last = clean(points).last
        let day = value == nil ? last?.date : date
        var r = named(id, value: value ?? last?.value, note: "", points: points)
        r.note = say(day.flatMap { $0 == m.today ? nil : FamilyText.when($0, m.today) }, value == nil ? nil : usual.map { "usual \(r.write($0))" })
        r.outside = m.reasons.contains(id)
        return r
    }

    static func of(_ m: FamilyMember) -> [FamilyReading] {
        let h = m.history
        let phone = h?.sleep?.inBed == true

        var sleep = named("sleep_hours", value: m.sleep?.hours, note: "None for last night", points: h?.sleep?.points ?? [])
        // A phone only knows the time in bed. The nights it filled in for a watch are left out of the 30 days.
        if phone { sleep.name = "Time in bed" }
        sleep.tick = tick("h")
        if let s = m.sleep {
            // Sleep is dated by the morning you woke: yesterday's means last night's hasn't synced yet.
            sleep.note = say(s.date == m.today ? nil : "the night before last",
                             s.inBed == true ? "\(phone ? "" : "in bed, ")from the iPhone" : s.usual.map { "usual \(Fmt.hoursMinutes($0))" })
        }
        sleep.outside = m.reasons.contains("sleep")

        // A kind this app doesn't know is left out rather than mislabelled.
        let now = m.readiness.flatMap { ["recovery", "hrv"].contains($0.kind) ? $0 : nil }
        let past = h?.readiness.flatMap { ["recovery", "hrv_rmssd", "hrv_sdnn"].contains($0.kind) ? $0 : nil }
        let recovery = (now?.kind ?? past?.kind).map { $0 == "recovery" } ?? m.devices.contains("whoop")
        var readiness = level(recovery ? "recovery" : "hrv", m, value: now?.value, date: now?.date, usual: now?.usual, points: past?.points ?? [])
        if recovery { readiness.tick = tick("%") }

        let rhr = m.restingHr
        var steps = named("steps", value: m.steps?.value, note: "None yet today", points: h?.steps ?? [])
        steps.total = true
        if let s = m.steps {
            if s.source == "whoop" { steps.note = "So far today, since waking" }
            else if let hour = s.asOfHour {
                // Math.round: halves go up, as on the web.
                steps.note = "So far, by \(DayMath.hourLabel(hour + 1))" + (s.usualByNow.map { ", usually about \(Fmt.number(($0 / 100 + 0.5).rounded(.down) * 100))" } ?? "")
            } else { steps.note = "So far today" }
        }

        var all = [sleep, readiness, level("resting_hr", m, value: rhr?.value, date: rhr?.date, usual: rhr?.usual, points: h?.restingHr ?? []), steps]
        if let load = h?.load, load.kind == "strain" || load.kind == "energy", let last = clean(load.points).last {
            var r = named("strain", value: last.value, note: last.date == m.today ? "So far today" : FamilyText.capital(FamilyText.when(last.date, m.today)), points: load.points)
            if load.kind == "energy" {
                r.name = "Active energy"
                r.write = { "\(Fmt.number($0)) kcal" }
            }
            r.total = true
            all.append(r)
        }
        return all
    }

    /// Points a chart can place: a real day and a finite value.
    static func clean(_ points: [Point]) -> [Point] { points.filter { FamilyText.isDay($0.date) && $0.value.isFinite } }

    static func table(_ lanes: [FamilyReading], today: String) -> ChartTable {
        let days = Set(lanes.flatMap { $0.points.map(\.date) }).sorted()
        return ChartTable(columns: ["Day"] + lanes.map(\.name), rows: days.map { day in
            [Fmt.day(day, "EEEMMMd")] + lanes.map { r in
                r.points.first { $0.date == day }.map { r.write($0.value) + (r.total && day == today ? " so far" : "") } ?? ""
            }
        })
    }
}
