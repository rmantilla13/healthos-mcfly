import SwiftUI

/// Nutrition (src/pages/Nutrition.tsx), a tab: what a person logs here or in a food app, a day at a time and over time.
/// Nothing is read from Health or kept until they've turned it on, by choosing how much they want to see.
struct NutritionScreen: View {
    @Environment(Dashboard.self) private var dashboard
    /// The links to Nutrition already applied. Up here, so a page made again (another person, Nutrition turned off and on)
    /// doesn't apply the last one again either.
    @State private var link = NutritionLink()
    @State private var tab = NutritionTab.today

    var body: some View {
        PhaseGate {
            if dashboard.status == nil {
                // Whether Nutrition is on comes with the status: until it arrives there's nothing honest to show.
                if case .unavailable(let message) = dashboard.phase {
                    Unavailable("Can't load your dashboard", systemImage: "wifi.exclamationmark", description: message)
                } else {
                    ProgressView()
                }
            } else if let mode = dashboard.nutritionMode {
                // Someone else, another server or another choice of what to see starts it anew: nothing typed, and no
                // amount read for the last one, is left on screen.
                NutritionPage(mode: mode, tab: $tab, link: $link).id("\(identity)|\(mode.rawValue)")
            } else {
                TurnOnNutrition()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page.ignoresSafeArea())
    }

    private var identity: String {
        Self.identity(server: Config.serverURL(), user: dashboard.status?.user?.id ?? dashboard.account?.id)
    }

    /// Whose page this is: the server and the person.
    static func identity(server: URL?, user: String?) -> String { "\(server?.absoluteString ?? "")|\(user ?? "")" }
}

/// Nutrition's tabs, by the ids the web's links use.
enum NutritionTab: String, CaseIterable {
    case today, trends

    static let pageTabs = [PageTab(id: today.rawValue, label: "Log"), PageTab(id: trends.rawValue, label: "Over time")]

    /// Macros, hydration and the overview were views of their own, and old links still name them.
    static func of(_ query: String?) -> NutritionTab { ["trends", "macros", "hydration", "overview"].contains(query) ? .trends : .today }
}

/// A link to Nutrition (#/nutrition?tab=trends, Home's food row with compose=1), applied once. The page comes back every
/// time its tab is chosen again, and the last link stays on the dashboard until another comes, so without this the page
/// would jump back to that link's tab (and raise the keyboard) on every return.
struct NutritionLink {
    private(set) var handled: Int?

    /// The tab a link asks for, and whether it asks for the composer: the first time its request is seen, then nil.
    mutating func take(_ request: RouteRequest?) -> (tab: NutritionTab, compose: Bool)? {
        guard let request, request.id != handled else { return nil }
        handled = request.id
        let compose = request.route.query["compose"] == "1"
        return (compose ? .today : NutritionTab.of(request.route.query["tab"]), compose)
    }
}

private struct NutritionPage: View {
    let mode: NutritionMode
    @Binding var tab: NutritionTab
    @Binding var link: NutritionLink
    @Environment(Dashboard.self) private var dashboard
    @State private var model = FoodDayModel()
    @State private var compose = false

    var body: some View {
        let tabs = PageTabs(tabs: NutritionTab.pageTabs, selection: Binding(get: { tab.rawValue }, set: { tab = NutritionTab(rawValue: $0) ?? .today }), label: "Nutrition")
        Group {
            switch tab {
            case .today: FoodDayView(mode: mode, tabs: tabs, model: model, compose: $compose)
            case .trends:
                FoodOverTimeView(mode: mode, tabs: tabs) {
                    tab = .today
                    compose = true
                }
            }
        }
        .onChange(of: dashboard.request(for: .nutrition)?.id, initial: true) {
            guard let wanted = link.take(dashboard.request(for: .nutrition)) else { return }
            tab = wanted.tab
            if wanted.compose { compose = true }
        }
        // Health catches up with the log on opening.
        .task(id: "\(dashboard.generation)|\(dashboard.nutritionOn)") {
            await dashboard.probeFoodLog()
            await dashboard.reconcileFoodHealth()
        }
    }
}

/// What a person can choose to see, in the web's words (CHOICES in src/pages/Nutrition.tsx).
struct NutritionChoice: Identifiable {
    let mode: NutritionMode
    let title: String
    let text: String
    var id: String { mode.rawValue }

    static let all = [
        NutritionChoice(mode: .all, title: "Everything", text: "Calories, protein, carbs, fat, fiber, sugar, sodium and drinks."),
        NutritionChoice(mode: .noEnergy, title: "Everything except calories", text: "The same, with no calories anywhere, Ask McFly included."),
        NutritionChoice(mode: .none, title: "No amounts", text: "Only what you logged, and when."),
    ]
}

/// Nutrition is off (TurnOn in src/pages/Nutrition.tsx): choosing how much to see turns it on.
private struct TurnOnNutrition: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(AppModel.self) private var sync
    @State private var saving: NutritionMode?
    @State private var error: String?

    var body: some View {
        DuoPage { _ in
            DuoScroll {
                Group {
                    if dashboard.nutritionAvailable {
                        DuoPair { choose } second: { yours }
                    } else {
                        Notice("This healthOS server doesn't have Nutrition yet.").duoOneSide()
                    }
                }
                .padding(.vertical, 16)
            }
        }
        .refreshable { await dashboard.load() }
    }

    private var choose: some View {
        Panel("Keep track of what you eat and drink") {
            words("Type it, say it, take a photo or look up a barcode. Or bring in the totals from a food app such as MyFitnessPal, Cronometer, Lose It!, MacroFactor or Yazio, through Apple Health.")
            words("You'll see each day's amounts, water and caffeine, how they change, and what tends to go with better or worse sleep.")
            VStack(alignment: .leading, spacing: 8) {
                Text("How much do you want to see?").font(.app(.text, weight: .semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Choosing one turns Nutrition on. You can change it any time in your Profile.").font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) { ForEach(NutritionChoice.all, content: button) }
            Problem(error)
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
    }

    private var yours: some View {
        Panel("It stays yours") {
            VStack(spacing: 0) {
                PanelRow("Only you see it", note: "Never on the Family board, and never in the admin screens.", icon: "checkmark.shield")
                Hairline()
                PanelRow("Off until you choose", note: "Nothing about food is read or kept before that. You can turn it off again, or delete it all.", icon: "checkmark")
                Hairline()
                PanelRow("McFly sees what you see", note: "If you hide calories, Ask McFly never gets them either.", icon: "text.bubble")
                Hairline()
                PanelRow("No scores and no targets", note: "You can set a target of your own. healthOS never suggests one.", icon: "fork.knife")
            }
        }
    }

    private func words(_ text: String) -> some View { Text(text).fixedSize(horizontal: false, vertical: true) }

    private func button(_ choice: NutritionChoice) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return Button { turnOn(choice.mode) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(choice.title)
                    Text(choice.text).font(.app(.small)).foregroundStyle(Palette.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if saving == choice.mode { ProgressView() } else { Chevron() }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .overlay(shape.strokeBorder(Palette.mark))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving != nil)
        .accessibilityIdentifier("nutritionChoice-\(choice.mode.rawValue)")
    }

    private func turnOn(_ mode: NutritionMode) {
        saving = mode
        error = nil
        Task {
            do {
                try await dashboard.turnOnNutrition(mode)
                // The next sync hears it's on, asks Health about food and reads it: run that sync now, if this
                // iPhone sends its Health data.
                if Config.serverURL() != nil, !Config.token.isEmpty {
                    await sync.syncNow()
                    await dashboard.refreshIfChanged(includeStatus: false)
                }
            } catch {
                self.error = error.localizedDescription
            }
            saving = nil
        }
    }
}
