import SwiftUI

/// Body's tabs, by the ids the web's links use (TABS in src/pages/Body.tsx).
enum BodyTab: String, CaseIterable {
    case explore, activity, metabolism

    var label: String {
        switch self {
        case .explore: "Explore"
        case .activity: "Activity"
        case .metabolism: "Measurements"
        }
    }

    static let pageTabs = allCases.map { PageTab(id: $0.rawValue, label: $0.label) }

    /// Links to tabs this page used to have: strain is on Activity now, and the rest are on Vitals (nil).
    static func of(_ query: [String: String]) -> BodyTab? {
        switch query["tab"] {
        case "recovery", "cardiovascular", "temperature": nil
        case "strain": .activity
        case let tab: tab.flatMap(BodyTab.init) ?? .explore
        }
    }
}

/// Body (src/pages/Body.tsx): the 3D body as a map of what's measured, the day's movement, and the measurements you
/// take yourself, a tab each. `#/body?about=hrv` opens on a point.
struct BodyScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate { BodyTabs().id(dashboard.owner) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page.ignoresSafeArea())
    }
}

private struct BodyTabs: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var tab = BodyTab.explore
    @State private var chosen: String?

    var body: some View {
        let tabs = PageTabs(tabs: BodyTab.pageTabs, selection: Binding(get: { tab.rawValue }, set: { tab = BodyTab(rawValue: $0) ?? .explore }), label: "Body")
        Group {
            switch tab {
            case .explore: BodyExplore(tabs: tabs, chosen: $chosen)
            case .activity: BodyActivity(tabs: tabs)
            case .metabolism: BodyMeasurements(tabs: tabs)
            }
        }
        .refreshable { await dashboard.load() }
        // Each time a link is opened, whatever was picked since.
        .onChange(of: dashboard.request(for: .body)?.id, initial: true) { _, _ in
            guard let query = dashboard.request(for: .body)?.route.query else { return }
            guard let asked = BodyTab.of(query) else { return dashboard.open(.vitals) }
            tab = asked
            if let about = query["about"] { chosen = about }
        }
    }
}
