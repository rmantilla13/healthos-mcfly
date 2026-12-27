import SwiftUI

/// Search (src/components/Search.tsx): pages, tabs, readings and a few actions from anywhere, as a sheet from the
/// toolbar's Search. The catalogue and its ranking are in SearchCatalogue.swift. It's shown while `dashboard.searchOpen`
/// is true, and closing it sets that back.
struct SearchScreen: View {
    /// The toolbar's `Label("Search", systemImage: "magnifyingglass")` shows only while it's true.
    static let ready = true

    @Environment(Dashboard.self) private var dashboard
    @State private var query = ""
    @State private var chosen: SearchItem?
    @FocusState private var typing: Bool

    var body: some View {
        let sections = SearchCatalogue.rank(query, SearchCatalogue.items(dashboard.searchAccess))
        SheetScaffold(title: "Search", onClose: close) {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Search pages, readings and actions", text: $query)
                    .inputBox()
                    .focused($typing)
                    .submitLabel(.go)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Search pages, tabs, readings and actions")
                    .accessibilityIdentifier("search.field")
                    // Go opens the first result, the best one.
                    .onSubmit { if let first = sections.first?.items.first { choose(first) } }
                ForEach(sections, id: \.group) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(section.group.label).font(.app(.small)).foregroundStyle(Palette.muted).accessibilityAddTraits(.isHeader)
                        ForEach(section.items) { item in
                            PanelRow(item.label, icon: item.symbol, open: { choose(item) }) {
                                if let hint = item.hint { Text(hint).font(.app(.small)).foregroundStyle(Palette.muted) }
                            }
                            .accessibilityIdentifier("search.\(item.id)")
                        }
                    }
                }
            }
        }
        .onAppear { typing = true }
        .onChange(of: query) { _, now in
            guard !now.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let n = sections.reduce(0) { $0 + $1.items.count }
            AccessibilityNotification.Announcement("\(n) \(n == 1 ? "result" : "results")").post()
        }
        // Once the sheet has gone: what's chosen may open a sheet of its own (Log food, Admin on the web).
        .onDisappear { if let chosen { dashboard.go(to: chosen) } }
    }

    private func choose(_ item: SearchItem) {
        chosen = item
        close()
    }

    private func close() { dashboard.searchOpen = false }
}

private extension SearchItem {
    /// A page and an action by the page they open; a tab and a reading by their kind (iconOf).
    var symbol: String {
        switch group {
        case .pages, .actions: route.page.symbol
        case .tabs: "tablecells"
        case .metrics: "chart.xyaxis.line"
        }
    }
}

extension Dashboard {
    /// Who can see what (useAccess): Family and Admin need sign-in, without it there's only you.
    var searchAccess: Set<SearchItem.Need> {
        let settings = status?.settings
        var allowed: Set<SearchItem.Need> = []
        if cycleTrackingOn { allowed.insert(.cycle) }
        if let numbers = settings?.nutritionNumbers, settings?.nutrition == true {
            allowed.insert(.nutrition)
            if numbers != "none" { allowed.insert(.amounts) }
        }
        if signOutOffered, settings?.familySharing == true { allowed.insert(.family) }
        if isAdmin { allowed.insert(.admin) }
        return allowed
    }

    /// Opens what was chosen in Search. A question goes into Ask McFly's box, for the person to send.
    func go(to item: SearchItem) {
        if let ask = item.ask { mcfly.draft = ask }
        open(item.route)
    }
}
