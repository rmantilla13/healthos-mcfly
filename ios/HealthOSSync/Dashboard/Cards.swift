import SwiftUI

// The dashboard cards a person can hide (shared/cards.ts), and where this app shows each one. Cards are hidden in
// Profile → Cards, here or on the web, and the server keeps the lists for both (settings.hiddenCards in GET
// /api/status, and shownCards for the optional cards, which are off until turned on). Only layout: hiding a card
// changes what a screen shows, never what's stored.

/// The web dashboard's pages with cards to hide, named as its Profile names them.
enum CardPage: String, CaseIterable, Identifiable {
    case home, sleep, body, nutrition
    var id: String { rawValue }

    /// The app's page of the same name.
    var appPage: AppPage {
        switch self {
        case .home: .home
        case .sleep: .sleep
        case .body: .body
        case .nutrition: .nutrition
        }
    }

    var label: String {
        switch self {
        case .home: "Home"
        case .sleep: "Sleep"
        case .body: "Body and Vitals"
        case .nutrition: "Nutrition"
        }
    }
}

/// Where this app shows a card: a page, and the tab of it the card is on (the web's ?tab=), as AppRoute names them.
/// Each page says which of its cards it shows, in its own table (`Cards.place(of:)`).
struct CardPlace: Hashable {
    let page: AppPage
    /// The page's tab ("overview", "activity"); nil for a page without tabs, or its only view.
    var tab: String?

    init(_ page: AppPage, tab: String? = nil) {
        self.page = page
        self.tab = tab
    }

    static let home = CardPlace(.home)
    static let sleep = CardPlace(.sleep)
    static let bodyActivity = CardPlace(.body, tab: "activity")
    static let nutritionOverview = CardPlace(.nutrition, tab: "overview")

    /// Where Profile → Cards says it shows: "Home", "Sleep", "Body · Activity", "Nutrition".
    var label: String { tab.map { "\(page.title) · \($0.prefix(1).uppercased())\($0.dropFirst())" } ?? page.title }

    /// The link to it.
    var route: AppRoute { AppRoute(page, query: tab.map { ["tab": $0] } ?? [:]) }
}

/// One card from the registry.
struct DashboardCard: Identifiable, Equatable {
    let id: String
    let page: CardPage
    let label: String
    /// Offered only to people with Nutrition on.
    var nutrition = false
    /// Off until the person turns it on (defaultHidden in shared/cards.ts).
    var optional = false

    /// Where this app shows it, and hides it, from its page's table; nil when only the web dashboard shows it.
    var place: CardPlace? { Cards.place(of: id) }
}

/// One page's cards in Profile.
struct CardGroup: Identifiable {
    let page: CardPage
    let cards: [DashboardCard]
    var id: CardPage { page }
}

enum Cards {
    /// shared/cards.ts CARDS, in its order (a test checks them against that file). Where the app shows each is in its
    /// page's table (`place(of:)`); the rest still change the web dashboard.
    static let all: [DashboardCard] = [
        DashboardCard(id: "home.rhr", page: .home, label: "Resting heart rate"),
        DashboardCard(id: "home.spo2", page: .home, label: "Blood oxygen"),
        DashboardCard(id: "home.hrv", page: .home, label: "Heart rate variability"),
        DashboardCard(id: "home.sleep", page: .home, label: "Sleep"),
        // Recovery here, or VO₂ max without WHOOP; the id predates the card's name.
        DashboardCard(id: "home.readiness", page: .home, label: "Recovery"),
        DashboardCard(id: "home.resp", page: .home, label: "Breathing rate"),
        DashboardCard(id: "home.nutrition", page: .home, label: "Nutrition"),
        DashboardCard(id: "home.journal", page: .home, label: "Journal"),
        DashboardCard(id: "home.week", page: .home, label: "This week", optional: true),
        // Today's path, and with it the portrait's heart following its marker.
        DashboardCard(id: "home.timeline", page: .home, label: "Timeline", optional: true),
        DashboardCard(id: "home.insights", page: .home, label: "What changed lately", optional: true),
        DashboardCard(id: "home.load", page: .home, label: "Strain or active energy", optional: true),
        DashboardCard(id: "home.activity", page: .home, label: "Steps", optional: true),
        DashboardCard(id: "home.food", page: .home, label: "Food totals", nutrition: true, optional: true),
        DashboardCard(id: "sleep.total", page: .sleep, label: "How long you slept, and naps"),
        // WHOOP's sleep performance; efficiency has its own card.
        DashboardCard(id: "sleep.score", page: .sleep, label: "Sleep performance"),
        DashboardCard(id: "sleep.efficiency", page: .sleep, label: "Sleep efficiency"),
        DashboardCard(id: "sleep.rhr", page: .sleep, label: "Heart rate through the night"),
        DashboardCard(id: "sleep.stages", page: .sleep, label: "Time in each stage"),
        DashboardCard(id: "sleep.insights", page: .sleep, label: "Time to fall asleep"),
        DashboardCard(id: "sleep.timeline", page: .sleep, label: "The night as a chart"),
        DashboardCard(id: "body.figure", page: .body, label: "The 3D body"),
        DashboardCard(id: "body.composition", page: .body, label: "Weight, body fat and lean mass"),
        DashboardCard(id: "body.story", page: .body, label: "A picture of your progress"),
        DashboardCard(id: "body.rhr", page: .body, label: "Resting heart rate"),
        DashboardCard(id: "body.hrv", page: .body, label: "Heart rate variability"),
        DashboardCard(id: "body.strain", page: .body, label: "Strain"),
        DashboardCard(id: "body.recovery", page: .body, label: "Recovery"),
        DashboardCard(id: "body.heart", page: .body, label: "Heart rate through the day"),
        DashboardCard(id: "body.metrics", page: .body, label: "Body metrics"),
        DashboardCard(id: "body.energy", page: .body, label: "Active energy"),
        DashboardCard(id: "body.steps", page: .body, label: "Steps"),
        DashboardCard(id: "body.workout", page: .body, label: "Workouts"),
        DashboardCard(id: "body.glucose", page: .body, label: "Glucose"),
        DashboardCard(id: "body.biomarkers", page: .body, label: "Blood tests"),
        DashboardCard(id: "nutrition.energy", page: .nutrition, label: "Calories", nutrition: true),
        DashboardCard(id: "nutrition.protein", page: .nutrition, label: "Protein", nutrition: true),
        DashboardCard(id: "nutrition.water", page: .nutrition, label: "Water", nutrition: true),
        DashboardCard(id: "nutrition.logged", page: .nutrition, label: "Days logged", nutrition: true),
        DashboardCard(id: "nutrition.macros", page: .nutrition, label: "Protein, carbs and fat", nutrition: true),
        DashboardCard(id: "nutrition.insights", page: .nutrition, label: "What tends to go together", nutrition: true),
    ]

    /// The optional cards (shared/cards.ts OPTIONAL_CARDS): off until the person turns them on.
    static let optional: Set<String> = Set(all.filter(\.optional).map(\.id))

    /// The cards that came with the optional ones. A server older than optional cards (no shownCards, as on main)
    /// doesn't know these ids and refuses a change to them, so Profile doesn't offer them there.
    static let newerThanOlderServers: Set<String> = [
        "home.rhr", "home.resp", "home.nutrition", "home.journal", "home.week", "sleep.efficiency", "body.figure", "body.story",
    ]

    /// Whether a card shows (shared/cards.ts cardShown): an optional card only once it's turned on, any other unless
    /// it's hidden. `shown` is nil from a server older than optional cards: there every card shows unless it's hidden,
    /// and sleep efficiency, which that server doesn't know, hides with the sleep score, as before it had its own card.
    static func shows(_ id: String, hidden: [String], shown: [String]?) -> Bool {
        if let shown, optional.contains(id) { return shown.contains(id) }
        if shown == nil, id == "sleep.efficiency" { return !hidden.contains("sleep.score") }
        return !hidden.contains(id)
    }

    /// The cards that don't show, for the screens to leave out: the hidden ones, and the optional ones not turned on.
    /// An optional card turned on shows even while it's still in the hidden list, as on the web. Hidden ids this app
    /// doesn't know (a newer server's) are kept.
    static func off(hidden: [String], shown: [String]?) -> Set<String> {
        let ids = all.map(\.id)
        return Set(ids.filter { !shows($0, hidden: hidden, shown: shown) }).union(hidden.filter { !ids.contains($0) })
    }

    /// The hidden cards that are hidden from a default (shared/cards.ts hiddenDefaults). An optional card turned off is
    /// in the hidden list too (for older iPhone builds) without being hidden from a default. With `optionalCards`
    /// false (an older server, where no card is optional) every hidden card counts.
    static func hiddenDefaults(_ hidden: [String], optionalCards: Bool) -> [String] {
        optionalCards ? hidden.filter { !optional.contains($0) } : hidden
    }

    /// The hidden list Show all sends: every default card offered here back on; the optional ones, and those no page here
    /// shows any more, as they are. An optional card
    /// that's off can be in the list, and stays there; an older server has no optional cards, so it gets none.
    static func afterShowAll(_ hidden: [String], optionalCards: Bool) -> [String] {
        hidden.filter { id in optionalCards && optional.contains(id) || card(id).map { $0.place == nil } == true }
    }

    static func card(_ id: String) -> DashboardCard? { all.first { $0.id == id } }

    /// Where this app shows a card, from the table of the page it's on (shared/cards.ts `page`), each in that page's
    /// own folder, so a page's cards change only there: Home/HomeCards.swift, Sleep/SleepCards.swift,
    /// Body/BodyCards.swift and Nutrition/NutritionCards.swift. nil for a card in none, or one this app doesn't know.
    static func place(of id: String) -> CardPlace? {
        guard let card = card(id) else { return nil }
        let table: [String: CardPlace] = switch card.page {
        case .home: HomeCards.places
        case .sleep: SleepCards.places
        case .body: BodyCards.places
        case .nutrition: NutritionCards.places
        }
        return table[id]
    }

    /// The cards this app shows in one place, in the registry's order.
    static func ids(in place: CardPlace) -> [String] { all.filter { $0.place == place }.map(\.id) }

    /// The ids that show, in the order given: every one does except those off (`off(hidden:shown:)`).
    static func visible(_ ids: [String], hidden: Set<String>) -> [String] { ids.filter { !hidden.contains($0) } }

    /// Every card this app shows in `place` is off, so the screen says where to bring them back.
    static func allHidden(in place: CardPlace, hidden: Set<String>) -> Bool { allHidden(ids(in: place), hidden: hidden) }

    /// Every one of these cards is off (and there is one).
    static func allHidden(_ ids: [String], hidden: Set<String>) -> Bool { !ids.isEmpty && visible(ids, hidden: hidden).isEmpty }

    /// The cards Profile offers, by page: only those a page here still shows (CardChoices.tsx leaves the same ones out),
    /// and Nutrition's only to someone with it on. Without `optionalCards` (a server older than them) only the cards that
    /// server knows.
    static func pages(nutrition: Bool, optionalCards: Bool = true) -> [CardGroup] {
        CardPage.allCases.compactMap { page in
            let cards = all.filter { $0.page == page && $0.place != nil && (nutrition || !$0.nutrition) && (optionalCards || !newerThanOlderServers.contains($0.id)) }
            return cards.isEmpty ? nil : CardGroup(page: page, cards: cards)
        }
    }

    /// A card's name in Profile. On a server older than optional cards the sleep score hides sleep efficiency too,
    /// so it keeps the name it has there.
    static func label(_ card: DashboardCard, optionalCards: Bool) -> String {
        !optionalCards && card.id == "sleep.score" ? "Sleep score" : card.label
    }

    /// The hidden cards Profile offers now, in the registry's order: no Nutrition card while Nutrition is off, no id
    /// this app or the server doesn't know, and, with `optionalCards`, no optional card (off by default, not hidden).
    /// The Cards row counts these and Show all appears only for them, so the row never says "All shown" beside a
    /// Show all whose switches are all on.
    static func hiddenOffered(_ hidden: Set<String>, nutrition: Bool, optionalCards: Bool = true) -> [String] {
        pages(nutrition: nutrition, optionalCards: optionalCards).flatMap(\.cards).map(\.id)
            .filter { hidden.contains($0) && !(optionalCards && optional.contains($0)) }
    }

    /// The Nutrition overview's cards one setting shows (src/pages/Nutrition.tsx Overview), hidden ones left out.
    struct NutritionCardLayout: Equatable {
        /// The fill row: Energy (only while calories show), protein, water and days logged.
        var row: [String]
        /// Macro balance and food insights side by side.
        var pair: [String]
        /// Every card this setting would show is hidden. Energy doesn't count while calories are hidden (it never
        /// appears then), and with no amounts the page keeps its note, so it's never all hidden.
        var allHidden: Bool
    }

    static func nutritionOverview(mode: NutritionMode, hidden: Set<String>) -> NutritionCardLayout {
        guard mode != .none else {
            return NutritionCardLayout(row: visible(["nutrition.logged"], hidden: hidden), pair: [], allHidden: false)
        }
        let row = (mode == .all ? ["nutrition.energy"] : []) + ["nutrition.protein", "nutrition.water", "nutrition.logged"]
        let pair = ["nutrition.macros", "nutrition.insights"]
        return NutritionCardLayout(row: visible(row, hidden: hidden), pair: visible(pair, hidden: hidden),
                                 allHidden: visible(row + pair, hidden: hidden).isEmpty)
    }

    /// One card shown or hidden, applied to a hidden list. Order and ids this app doesn't know are kept.
    static func toggled(_ hidden: [String], id: String, shown: Bool) -> [String] {
        if shown { return hidden.filter { $0 != id } }
        return hidden.contains(id) ? hidden : hidden + [id]
    }

    /// How many columns `n` cards take in a row of at most `max` (shared/cards.ts fillColumns): as few rows as fit,
    /// as even as they go, so 4 cards in a 3-up row are 2 × 2 rather than 3 + 1.
    static func fillColumns(_ n: Int, max: Int) -> Int {
        guard n > 1, max > 1 else { return 1 }
        let rows = (n + max - 1) / max
        return (n + rows - 1) / rows
    }

    /// The cards that show, in rows of `fillColumns` each. A short last row's cards share its whole width (the web's
    /// stretch rule), so hiding a card leaves no hole: an odd last card in a 2-up grid spans both columns.
    static func rows<T>(_ items: [T], max: Int) -> [[T]] {
        guard !items.isEmpty else { return [] }
        let columns = fillColumns(items.count, max: max)
        return stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<Swift.min($0 + columns, items.count)]) }
    }
}

/// The two lists a person's cards are kept in: settings.hiddenCards, and shownCards for the optional ones.
struct CardLists: Equatable {
    var hidden: [String]
    /// nil from a server older than optional cards.
    var shown: [String]?
}

/// A change to the hidden cards, as PUT /api/settings takes it.
enum CardChange: Equatable {
    /// One card shown or hidden. The server applies it to the list as stored then, so a change made elsewhere
    /// meanwhile (the web, another phone, an admin) isn't undone.
    case card(String, shown: Bool)
    /// The whole list: Show all, and servers from before one-card changes.
    case list([String])

    var body: [String: Any] {
        switch self {
        case .card(let id, let shown):
            let change: [String: Any] = ["id": id, "shown": shown]
            return ["cardShown": change]
        case .list(let ids):
            return ["hiddenCards": ids]
        }
    }

    func applied(to hidden: [String]) -> [String] {
        switch self {
        case .card(let id, let shown): Cards.toggled(hidden, id: id, shown: shown)
        case .list(let ids): ids
        }
    }

    /// Both lists after this change, as the server's withCardToggled makes them: any card moves in or out of `hidden`,
    /// and an optional one in or out of `shown` too (once the server has that list).
    func applied(to lists: CardLists) -> CardLists {
        var next = CardLists(hidden: applied(to: lists.hidden), shown: lists.shown)
        if case .card(let id, let on) = self, let shown = lists.shown, Cards.optional.contains(id) {
            next.shown = on ? (shown.contains(id) ? shown : shown + [id]) : shown.filter { $0 != id }
        }
        return next
    }

    /// What to send again after the server answered with `stored`, its hidden list after this change. A server from
    /// before one-card changes ignores `cardShown` and answers with the list as it was: send the same change again
    /// as a whole list, built on the one it just answered with. nil when the change took (or there's nothing to retry).
    func retry(stored: [String]?) -> CardChange? {
        guard case .card(let id, let shown) = self, let stored, stored.contains(id) == shown else { return nil }
        return .list(applied(to: stored))
    }
}

/// Every card a screen can hide is hidden: say where to choose them again (the web's AllHiddenNote).
struct AllCardsHiddenNote: View {
    /// Today keeps cards that can't be hidden (the portrait and the day), so it doesn't say "all the cards".
    var text = "You've hidden every card you can choose here."
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Button { dashboard.tab = .settings } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "rectangle.grid.2x2").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
                Text("\(text) Choose the ones to show with Edit widgets on Home, or in **your Profile**.")
                    .font(.app(.small))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Profile")
    }
}
