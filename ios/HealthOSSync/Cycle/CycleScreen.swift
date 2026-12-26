import SwiftUI

/// The Cycle page (src/pages/Cycle.tsx), under More while cycle tracking is on: where this cycle is, logging today, the
/// calendar, and the cycles before. Its data comes from GET /api/cycle on its own, for this page only: nothing else in
/// the app carries it. Every estimate is worded as one: no day is ever shown as safe, and nothing is fit to use as
/// contraception. On the open iPhone Duo the cycle's own panel spans the page and the rest go in pairs.
struct CycleScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate {
            // One person's, on one server, as Vitals.
            CyclePage().id(VitalsScreen.identity(server: Config.serverURL(), user: dashboard.status?.user?.id ?? dashboard.account?.id))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
    }
}

private struct CycleCallsKey: EnvironmentKey {
    static let defaultValue: CycleModel.Calls? = nil
}

extension EnvironmentValues {
    /// The Cycle page's calls to the server; nil (the app) means the live ones. Tests put their own in.
    var cycleCalls: CycleModel.Calls? {
        get { self[CycleCallsKey.self] }
        set { self[CycleCallsKey.self] = newValue }
    }
}

/// The day whose sheet is open.
struct CycleOpenDay: Identifiable { let id: String }

private struct CyclePage: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.cycleCalls) private var injected
    @State private var model: CycleModel?
    @State private var open: CycleOpenDay?

    var body: some View {
        DuoPage { _ in
            DuoScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if let model { CycleContent(model: model, units: dashboard.units, open: $open) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
            }
            .refreshable {
                await dashboard.load()
                await model?.load()
            }
        }
        .task(id: dashboard.generation) {
            let shown = model ?? CycleModel(calls: injected ?? .live(dashboard))
            model = shown
            await shown.load()
        }
        .sheet(item: $open) { day in
            if let model, let data = model.data { CycleDaySheet(date: day.id, data: data, units: dashboard.units, model: model) }
        }
    }
}

struct CycleContent: View {
    let model: CycleModel
    let units: Units
    @Binding var open: CycleOpenDay?

    var body: some View {
        if let data = model.data, data.enabled {
            if let error = model.error { Loading(error: error, what: "your latest cycle data") { Task { await model.load() } }.duoOneSide() }
            ThisCycle(data: data)
            DuoPair {
                CycleLogToday(model: model, data: data, units: units) { open = CycleOpenDay(id: data.today) }
            } second: {
                CycleCalendar(data: data, units: units) { open = CycleOpenDay(id: $0) }
            }
            if !data.history.isEmpty {
                DuoPair {
                    CycleLengths(data: data, units: units)
                } second: {
                    CyclePatterns(insights: data.insights, units: units)
                }
                CycleTemperature(data: data, units: units)
            }
            LinkedText("Only you can see this page. In your profile you can [turn tracking off](healthos://profile?tab=show), choose whether [family sees your phase](healthos://profile?tab=sharing), or [delete your cycle data](healthos://profile?tab=data).")
                .font(.app(.small))
                .foregroundStyle(Palette.muted)
                .duoOneSide()
        } else if model.loaded, model.error == nil {
            CycleOff()
        } else {
            Loading(error: model.error, what: "your cycle") { Task { await model.load() } }.duoOneSide()
        }
    }
}

private struct CycleOff: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Panel("Cycle tracking is off") {
            Text("Turn it on to log periods, symptoms and temperature, and to see when your next period is likely to start. Only you can see it.")
                .font(.app(.text)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            Button("Turn it on in your profile") { dashboard.open(AppRoute(.profile, query: ["tab": "show"])) }.buttonStyle(.btn)
        }
        .duoOneSide()
    }
}

/// Where this cycle is, in words, then its days, its estimates and what they rest on.
private struct ThisCycle: View {
    let data: CycleData

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(CycleWords.headline(data)).font(.app(.reading)).tracking(-0.48).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let current = data.current, let estimate = data.shownEstimate {
                if estimate.nextPeriod.latest < data.today { quiet("If it has started, log its first day in the calendar below.") }
                CycleStrip(data: data, current: current, estimate: estimate)
                Stats(items: stats(estimate), minimum: 230).padding(.top, 8)
                Text("\(estimate.confidence == "low" ? "These are early estimates" : "These dates are estimates"), based on \(CycleWords.basis(estimate)). Ovulation tests, cervical mucus and your temperature on waking make them more exact. They can still be wrong, so don’t use them as contraception: a day outside the fertile days isn’t a safe day.")
                    .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            } else if data.current != nil {
                quiet("Log your most recent one to see estimates again.")
            } else {
                LinkedText("Log the first day of your next one below, or bring in your history from Apple Health in [Integrations](healthos://integrations).")
                    .font(.app(.text)).foregroundStyle(Palette.muted)
            }
        }
        .card()
    }

    private func quiet(_ words: String) -> some View {
        Text(words).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func stats(_ estimate: CycleData.Estimate) -> [Stats.Item] {
        var items: [Stats.Item] = []
        if let phase = data.phase.flatMap({ CycleWords.phase[$0.name] }) { items.append(.init(name: "Now", value: phase.name, note: phase.note)) }
        // The first of the most fertile days, as the web's reduce keeps it.
        let best = data.fertility.reduce(nil as CycleData.Fertility?) { best, f in best.map { f.chance > $0.chance ? f : $0 } ?? f }
        items.append(.init(name: "Fertile days", value: CycleWords.span(estimate.fertile.start, estimate.fertile.end),
                           note: best.map { "The most fertile day \($0.date < data.today ? "was" : "is") around \(Fmt.day($0.date))." }))
        items.append(.init(name: "Ovulation", value: "Around \(Fmt.day(data.history.last?.ovulation?.date ?? estimate.ovulation))", note: CycleWords.ovulationNote(data, estimate)))
        return items
    }
}
