import SwiftUI

/// Sleep's tabs, by the ids the web's links use (src/pages/Sleep.tsx).
enum SleepTab: String {
    case night, trends

    /// Stages and coaching were tabs of their own, and are part of the nights over time now (isOverTime in nav.ts).
    init(query: String?) { self = ["trends", "stages", "coaching"].contains(query ?? "") ? .trends : .night }
}

/// Sleep (src/pages/Sleep.tsx): one night, and nights over time. A night counts on the day you wake up, and everything
/// on the first tab is about the night the day picker names.
struct SleepScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate { SleepTabs().id(dashboard.owner) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page.ignoresSafeArea())
    }
}

private struct SleepTabs: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var tab = SleepTab.night

    var body: some View {
        let night = PageTab(id: SleepTab.night.rawValue, label: dashboard.date.map { "Night to \(Fmt.day($0))" } ?? "Last night")
        let tabs = PageTabs(tabs: [night, PageTab(id: SleepTab.trends.rawValue, label: "Over time")],
                            selection: Binding(get: { tab.rawValue }, set: { tab = SleepTab(query: $0) }), label: "Sleep")
        Group {
            switch tab {
            case .night: SleepOneNight(tabs: tabs)
            case .trends: SleepOverTime(tabs: tabs)
            }
        }
        .refreshable { await dashboard.load() }
        // Each time a link is opened, whatever was picked since.
        .onChange(of: dashboard.request(for: .sleep)?.id, initial: true) { _, _ in
            guard let query = dashboard.request(for: .sleep)?.route.query else { return }
            tab = SleepTab(query: query["tab"])
        }
    }
}

/// Before the first night. A device that's connected may be one that doesn't record sleep.
struct SleepNoNights: View {
    @Environment(Dashboard.self) private var dashboard

    /// Something that can record a night is set up.
    static func hasSource(_ status: ServerStatus?) -> Bool {
        guard let s = status else { return false }
        return s.demo == true || s.whoop?.connected == true || s.apple?.lastSync != nil || s.apple?.lastImport != nil || s.noop?.lastImport != nil || s.fitbit?.lastImport != nil
    }

    var body: some View {
        Empty("No nights yet", Self.hasSource(dashboard.status)
            ? "Each night shows here once your watch or strap has sent it. If yours doesn't record sleep, connect one that does."
            : "Connect a watch or a strap that records sleep, and each night shows here.") {
            Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btn)
        }
    }
}
