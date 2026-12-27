import SwiftUI

/// Nutrition's Log tab (Day in src/pages/Nutrition.tsx): one day, with the way to add to it, what was logged, what it
/// comes to and its water. On the open iPhone Duo what you do is on one side of the fold and what it comes to on the
/// other. The day's read, the dialogs and the voice note are up here, so opening or closing it loses nothing.
struct FoodDayView: View {
    let mode: NutritionMode
    let tabs: PageTabs
    let model: FoodDayModel
    /// A link asked for the composer (compose=1): it takes the keyboard once.
    @Binding var compose: Bool
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.nutritionReads) private var reads
    @Environment(\.scenePhase) private var scenePhase
    @State private var totals = Loaded<NutritionData?>()
    @State private var month = Loaded<FoodLog?>()
    @State private var voice: VoiceNote?
    @State private var pick: MealPhotoPick?

    var body: some View {
        @Bindable var model = model
        let units = dashboard.units
        // One of two lengths. The longer one loads a week before it's needed, so stepping back shows no empty day between.
        let days = Fmt.daysBetween(model.viewing, model.today) < 23 ? 30 : 366
        DuoPage { _ in
            FoodDayPage(mode: mode, tabs: tabs, model: model, totals: $totals, often: FoodAgain.often((month.data ?? nil)?.entries ?? []), voice: voice, pick: $pick) {
                Task { await model.read(dashboard, reads) }
            }
        }
        .keyboardDismissal()
        .refreshable { await dashboard.load() }
        .task(id: "\(dashboard.generation)|\(model.date ?? "today")") { await model.read(dashboard, reads) }
        .reads($totals, days) { try await reads.totals($0, days, false) }
        .reads($month) { mode.showsAll ? try await reads.log($0, 31) : nil }
        .onChange(of: model.viewing) { model.changedDay() }
        .onChange(of: compose, initial: true) { _, on in
            guard on else { return }
            compose = false
            model.focus = "composer"
        }
        .onAppear(perform: makeVoice)
        .onDisappear {
            voice?.cancel()
            model.focus = nil
        }
        // Only the background ends a note: the microphone's question makes the app inactive for a moment.
        .onChange(of: scenePhase) { _, phase in if phase == .background { voice?.cancel() } }
        // Health's question about writing food can't be over a sheet, so it waits for the sheet to close.
        .onChange(of: dashboard.foodHealthAskPending) { _, pending in if pending, model.sheet == nil { askHealth() } }
        .sheet(item: $model.sheet, onDismiss: askHealth) { what in
            FoodEntrySheet(what: what, mode: mode, units: units, when: { model.when(dashboard.timeZone) }) { if case .food = what { model.addedFood() } }
        }
        .mealPhotoPicker(pick: $pick) { photo in
            (model.photo, model.problem) = (photo, nil)
        } failed: {
            model.problem = "That photo couldn't be opened here. Try a JPEG or PNG, or describe it instead."
        }
    }

    private func askHealth() { Task { await dashboard.askFoodHealthIfPending() } }

    private func makeVoice() {
        if voice == nil { voice = VoiceNote(recorder: MicrophoneRecorder(), transcribe: { [dashboard] in try await dashboard.transcribe($0) }) }
        voice?.onText = { [model] words in
            model.speak(words)
            AccessibilityNotification.Announcement("Added to your message: \(words)").post()
        }
    }
}

struct FoodDayPage: View {
    let mode: NutritionMode
    let tabs: PageTabs
    let model: FoodDayModel
    @Binding var totals: Loaded<NutritionData?>
    let often: [FoodEntry]
    let voice: VoiceNote?
    @Binding var pick: MealPhotoPick?
    let read: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.duoFold) private var fold
    @Environment(\.duoContentWidth) private var width

    /// The log goes to Apple Health too, in the amounts the person sees.
    static func healthWords(_ mode: NutritionMode) -> String {
        mode.showsAmounts ? "Food you log on this iPhone is saved to Apple Health too, with only the amounts you see. healthOS doesn't count it twice."
            : "You chose to see no amounts, so what you log here isn't saved to Apple Health."
    }

    var body: some View {
        let units = dashboard.units, viewing = model.viewing, today = model.today
        DuoScroll {
            VStack(alignment: .leading, spacing: 14) {
                DuoPair {
                    tabs
                } second: {
                    // A year back is as far as the totals go.
                    DayNav(today: today, date: Binding(get: { model.date }, set: { new in
                        if new.map({ Fmt.daysBetween($0, today) <= 365 }) ?? true { model.date = new }
                    }))
                }
                if let day = model.day.data, let data = totals.data ?? nil, model.day.error == nil || day.date == viewing {
                    let logged = Logged(day: day, units: units) { model.sheet = .entry($0) }
                    DuoPair {
                        VStack(alignment: .leading, spacing: 14) {
                            AddFood(model: model, day: day, mode: mode, units: units, voice: voice, pick: $pick, often: often)
                            if mode.showsAmounts { logged }
                        }
                    } second: {
                        VStack(alignment: .leading, spacing: 14) {
                            if mode.showsAmounts {
                                Totals(data: data, date: viewing, mode: mode, units: units)
                                Water(model: model, drinks: day.entries.filter(\.isWater), total: data.water.first { $0.date == viewing }?.value ?? 0, target: data.targets?["water_ml"], units: units)
                            } else {
                                logged
                            }
                        }
                    }
                    .refreshing(day.date != viewing || data.start > viewing)
                    Text(Self.healthWords(mode)).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true).duoOneSide()
                } else {
                    Loading(error: model.day.error ?? totals.error, what: "your food log") {
                        totals.again += 1
                        read()
                    }
                }
                NutritionFoot()
            }
            .padding(.vertical, 16)
        }
        // A fold mid-note: the recording goes, never sent.
        .onChange(of: fold.splits) { voice?.screenChanged() }
        .onChange(of: width) { voice?.screenChanged() }
    }
}

/// Who sees it, and the way to change what shows: under both tabs.
struct NutritionFoot: View {
    var body: some View {
        LinkedText("Only you can see what you log. [Change what shows, set your own targets, or turn Nutrition off](healthos://profile?tab=show)")
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .duoOneSide()
    }
}

/// Entries as rows. Choosing one opens it, to change or delete.
private struct Entries: View {
    let entries: [FoodEntry]
    let units: Units
    let open: (FoodEntry) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(entries) { e in
                if e.id != entries.first?.id { Hairline() }
                PanelRow(e.name, note: FoodText.note(e, units), open: { open(e) }) {
                    if let value = FoodText.value(e, units) { Text(value).monospacedDigit() }
                }
                .accessibilityIdentifier("entry-\(e.id)")
            }
        }
    }
}

/// What was logged here that day, except water, which has its own panel where it can be added to. For someone who sees no
/// amounts, a drink of water reads like any other entry.
private struct Logged: View {
    let day: FoodLogDay
    let units: Units
    let open: (FoodEntry) -> Void

    var body: some View {
        let food = day.entries.filter { !$0.isWater }
        Panel("What you logged", note: food.count > 1 ? "\(food.count) entries" : nil) {
            if food.isEmpty {
                Empty("Nothing logged here", day.countedApp.flatMap { $0 == "healthOS" ? nil : "This day's totals come from \($0)." } ?? "What you add shows here. Choose an entry to change or delete it.")
            } else {
                Entries(entries: food, units: units, open: open)
            }
        }
    }
}

/// What the day comes to, from the one app that counts for it, as everywhere else in Nutrition.
private struct Totals: View {
    let data: NutritionData
    let date: String
    let mode: NutritionMode
    let units: Units
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let t = FoodTotals(data, date: date, mode: mode)
        let today = date == data.today
        Panel(today ? "So far today" : "The whole day") {
            if !t.main.isEmpty {
                Stats(items: t.main.map { key in
                    let (value, unit) = FoodText.parts(key, t.amounts[key]!, units)
                    return .init(name: FoodText.name(key), value: value, unit: unit, note: data.targets?[key].map { "Your target is \(FoodText.number($0))" })
                })
            } else if t.also.isEmpty {
                quiet(t.day != nil ? "No amounts came with what was logged." : today ? "This adds up what you log. There's nothing yet." : "Nothing was logged that day.", .text)
            }
            if !t.parts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(FoodTotals.shareTitle(mode)).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    ShareBar(parts: t.parts)
                    ChartLegend(t.parts.map { .init(label: "\(FoodText.name($0.key)) \(Int(($0.share * 100).rounded()))%", color: $0.color) })
                }
            }
            if let also = t.alsoWords(units) { Text(also).font(.app(.small)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true) }
            if let day = t.day, day.app != "healthOS" || !day.otherApps.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    quiet("From \(day.app)." + (day.otherApps.isEmpty ? "" : " This day is in \(FoodText.listed(day.otherApps)) too, and only one counts."), .small)
                    if !day.otherApps.isEmpty {
                        Button("Choose which") { dashboard.open(AppRoute(.nutrition, query: ["tab": NutritionTab.trends.rawValue])) }
                            .buttonStyle(.plain).font(.app(.small)).underline().foregroundStyle(Palette.accent).frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func quiet(_ words: String, _ size: TypeSize) -> some View { Text(words).font(.app(size)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
}

/// Shares of a whole, side by side (.share). The legend under it says each in words.
private struct ShareBar: View {
    let parts: [FoodTotals.Part]

    var body: some View {
        GeometryReader { geo in
            let shown = parts.filter { $0.amount > 0 }
            let room = max(0, geo.size.width - 2 * CGFloat(shown.count - 1))
            HStack(spacing: 2) { ForEach(shown) { p in Rectangle().fill(p.color).frame(width: max(2, room * p.share)) } }
        }
        .frame(height: 14)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The day's water, wherever it was logged (`total`, in mL), and one tap to add more.
private struct Water: View {
    let model: FoodDayModel
    /// Those logged here.
    let drinks: [FoodEntry]
    let total: Double
    let target: Double?
    let units: Units
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var model = model
        let unit = FoodText.unit("water_ml", units)
        let other = Fmt.typed(model.otherWater).flatMap { $0 > 0 ? $0 : nil }
        Panel("Water", note: target.map { "Your target is \(FoodText.written("water_ml", $0, units))" }) {
            if total > 0 {
                let (value, unit) = FoodText.parts("water_ml", total, units)
                BigValue(value: value, unit: unit)
            } else {
                Text("None logged.").font(.app(.text)).foregroundStyle(Palette.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                WrapLayout(spacing: 12, lineSpacing: 0) {
                    ForEach(Self.amounts(units), id: \.self) { n in
                        Button { Task { _ = await add(n) } } label: { Label("\(Fmt.number(n)) \(unit)", systemImage: "plus") }
                            .buttonStyle(.btn(small: true))
                            .frame(minHeight: 44)
                            .disabled(model.water.busy)
                            .accessibilityLabel("Add \(Fmt.number(n)) \(unit)")
                    }
                }
                HStack(spacing: 12) {
                    TextField("Another amount, in \(unit)", text: $model.otherWater, prompt: Text("Other \(unit)").foregroundStyle(Palette.muted))
                        .keyboardType(.decimalPad).keepsFocus("water", in: model).inputBox().frame(maxWidth: 160)
                        .accessibilityLabel("Another amount, in \(unit)")
                    Button("Add") { Task { if let other, await add(other) { model.otherWater = "" } } }.buttonStyle(.btn).disabled(model.water.busy || other == nil)
                }
                .duoFieldDone(model.focus == "water", under: true)
                JustAdded(tap: model.water)
            }
            if !drinks.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Button { model.listsDrinks.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted).rotationEffect(.degrees(model.listsDrinks ? 90 : 0))
                            Text("\(drinks.count == 1 ? "1 drink" : "\(drinks.count) drinks") logged here, to change or delete").font(.app(.small)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(model.listsDrinks ? "Expanded" : "Collapsed")
                    if model.listsDrinks { Entries(entries: drinks, units: units) { model.sheet = .entry($0) } }
                }
            }
        }
    }

    static func amounts(_ units: Units) -> [Double] { units == .imperial ? [8, 12, 16] : [250, 500, 750] }

    private func add(_ amount: Double) async -> Bool {
        await model.water.add(FoodBody.water(amount, units: units, at: model.when(dashboard.timeZone)),
                              FoodText.written("water_ml", amount * FoodText.perUnit("water_ml", units), units), dashboard)
    }
}
