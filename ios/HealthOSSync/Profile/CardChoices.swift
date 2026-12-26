import SwiftUI

/// What one page shows (src/components/CardChoices.tsx with `page`): a switch for each part of it, then the ones that
/// are off until you add them. In Profile, and in Home's "Choose what Home shows". Each switch shows at once and goes to
/// the server in order, one part's change at a time (`Dashboard.setCard`, which puts it back if the server says no).
struct CardChoices: View {
    let page: CardPage
    @Environment(Dashboard.self) private var dashboard
    @State private var error: String?

    /// The page's parts in the two groups: the ones it shows by default, then the extras. Nutrition's only with it on. A
    /// server older than optional cards has no extras, and knows only its own cards.
    static func groups(_ page: CardPage, nutrition: Bool, optionalCards: Bool) -> (onPage: [DashboardCard], more: [DashboardCard]) {
        let cards = (Cards.pages(nutrition: nutrition, optionalCards: optionalCards).first { $0.page == page }?.cards ?? []).filter { !Cards.gone.contains($0.id) }
        let extra = { (c: DashboardCard) in optionalCards && c.optional }
        return (cards.filter { !extra($0) }, cards.filter(extra))
    }

    var body: some View {
        let groups = Self.groups(page, nutrition: dashboard.status?.settings?.nutrition == true, optionalCards: dashboard.optionalCards)
        VStack(alignment: .leading, spacing: 16) {
            rows(groups.onPage)
            if !groups.more.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("More you can add").font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    rows(groups.more)
                }
            }
            if let error { Problem(error).accessibilityIdentifier("cardChoicesError") }
        }
    }

    private func rows(_ cards: [DashboardCard]) -> some View {
        VStack(spacing: 0) {
            ForEach(cards) { card in
                if card != cards.first { Hairline() }
                ProfileSwitch(Cards.label(card, optionalCards: dashboard.optionalCards),
                              isOn: Binding(get: { dashboard.cardShown(card.id) }, set: { set(card.id, shown: $0) }))
                    .accessibilityIdentifier("card-\(card.id)")
            }
        }
    }

    private func set(_ id: String, shown: Bool) {
        error = nil
        Task {
            do {
                try await dashboard.setCard(id, shown: shown)
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension Cards {
    /// Nothing on any page is behind these any more (CardChoices.tsx ON_THE_IPHONE), so they're no longer offered. "Show
    /// all" leaves them as they're stored.
    static let gone: Set<String> = ["home.food", "body.story", "body.metrics", "body.energy", "body.workout"]
}
