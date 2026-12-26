import SwiftUI

// Profile's What shows tab (src/pages/Profile.tsx): units and the step goal, cycle, nutrition, and the parts of each page.

struct UnitsAndGoalPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard
    @FocusState private var focused: Bool

    /// The goals the server keeps (server/app.ts).
    static let range = 500...100_000

    var body: some View {
        let units = draft.units.shown("units", settings.units) ?? "metric"
        let stored = Int((settings.stepGoal ?? 10_000).rounded())
        let typed = draft.goalTyped ?? String(stored)
        let goal = ProfileNumber.whole(typed).flatMap { Self.range.contains($0) ? $0 : nil }
        Panel("Units and step goal") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Units").font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).accessibilityHidden(true)
                Segmented("Units", value: Binding(get: { units }, set: { now in if now != units { Task { await draft.units.put(["units": now], dashboard) } } }),
                          options: [.init(value: "metric", label: "Metric"), .init(value: "imperial", label: "Imperial")])
                ProfileFine(units == "imperial" ? "Pounds, °F and miles." : "Kilograms, °C and kilometers.")
                Problem(draft.units.error)
            }
            ProfileField("Steps a day", hint: "Any \(ProfileNumber.between(Self.range)).", error: goal == nil ? "Choose a \(ProfileNumber.between(Self.range))." : nil) {
                TextField("Steps a day", text: Binding(get: { typed }, set: { now in
                    guard now != typed else { return }
                    draft.goalTyped = now
                    draft.goalDone = ""
                }), prompt: Text(""))
                    .keyboardType(.numberPad)
                    .focused($focused)
                    .inputBox(problem: goal == nil)
                    .duoFieldDone(focused)
                    .accessibilityIdentifier("stepGoal")
            }
            ProfileSave(label: "Save goal", ready: goal != nil && goal != stored, busy: draft.goal.busy, done: draft.goalDone, error: draft.goal.error, id: "saveGoal") {
                guard let goal else { return }
                hideKeyboard()
                Task {
                    guard await draft.goal.put(["stepGoal": goal], dashboard) else { return }
                    draft.goalTyped = nil
                    draft.goalDone = "Saved."
                }
            }
        }
    }
}

struct CycleTrackingPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let on = draft.cycle.shown("cycleTracking", settings.cycleTracking) == true
        Panel("Cycle") {
            ProfileSwitch("Track my cycle", text: ProfileWords.trackCycle, isOn: Binding(get: { on }, set: { now in Task { await draft.cycle.put(["cycleTracking": now], dashboard) } }))
                .accessibilityIdentifier("cycleTracking")
            ProfileFine(on ? ProfileWords.cycleOn : ProfileWords.cycleOff)
            Problem(draft.cycle.error)
        }
    }
}

struct NutritionTrackingPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let saver = draft.nutrition
        let on = saver.shown("nutrition", settings.nutrition) == true
        let numbers = saver.shown("nutritionNumbers", settings.nutritionNumbers)
        Panel("Nutrition") {
            ProfileSwitch("Show my nutrition", text: ProfileWords.nutritionAbout, isOn: Binding(get: { on || draft.choosing }, set: { now in
                draft.choosing = now
                if !now, on { Task { await saver.put(["nutrition": false], dashboard) } }
            }))
            .accessibilityIdentifier("nutritionOn")
            if on || draft.choosing {
                VStack(alignment: .leading, spacing: 8) {
                    PanelHeading(on ? "What you see" : "First, choose what you want to see")
                    ForEach(ProfileWords.numbersChoices, id: \.value) { choice in
                        ChoiceCard(choice.title, subtitle: choice.text, isOn: on && numbers == choice.value) {
                            guard !(on && numbers == choice.value) else { return }
                            Task {
                                let kept = await saver.put(on ? ["nutritionNumbers": choice.value] : ["nutrition": true, "nutritionNumbers": choice.value], dashboard)
                                if kept { draft.choosing = false }
                            }
                        }
                        .accessibilityIdentifier("numbers-\(choice.value)")
                    }
                }
            }
            Problem(saver.error)
            // Targets only once it's clear amounts are wanted: never beside an answer this app can't read.
            if on, let mode = numbers.flatMap(NutritionMode.init(rawValue:)), mode != .none {
                TargetsForm(settings: settings, draft: draft, mode: mode)
            }
            ProfileFine(!on ? ProfileWords.nutritionOff : dashboard.status?.hosted == true ? ProfileWords.nutritionHosted : ProfileWords.nutritionMac)
        }
    }
}

/// One target a person can set, with what the server takes (TARGET_RANGE in server/query.ts), shown in their own units.
struct NutritionTargetField: Identifiable {
    let key: String
    let label: String
    /// In the server's units: kcal, g and mL.
    let range: ClosedRange<Double>
    var id: String { key }

    static let all = [
        NutritionTargetField(key: "energy_kcal", label: "Calories", range: 500...10_000),
        NutritionTargetField(key: "protein_g", label: "Protein", range: 10...500),
        NutritionTargetField(key: "water_ml", label: "Water", range: 250...8_000),
    ]

    static func shown(_ mode: NutritionMode) -> [NutritionTargetField] { mode == .none ? [] : all.filter { $0.key != "energy_kcal" || mode == .all } }

    private func per(_ units: Units) -> Double { key == "water_ml" && units == .imperial ? FoodText.flOzML : 1 }
    func unit(_ units: Units) -> String { key == "energy_kcal" ? "kcal" : key == "protein_g" ? "g" : units == .imperial ? "fl oz" : "mL" }
    func range(_ units: Units) -> ClosedRange<Int> { Int((range.lowerBound / per(units)).rounded(.up))...Int((range.upperBound / per(units)).rounded(.down)) }

    func stored(_ targets: NutritionTargets?) -> Double? {
        switch key {
        case "energy_kcal": targets?.energy_kcal
        case "protein_g": targets?.protein_g
        default: targets?.water_ml
        }
    }

    /// The stored target as its field shows it: whole, in the person's units.
    func text(_ stored: Double?, _ units: Units) -> String { stored.map { String(Int(($0 / per(units)).rounded())) } ?? "" }

    /// What typing `text` over `stored` does.
    enum Change: Equatable {
        case none
        /// To this, in the server's units; nil clears it.
        case to(Double?)
        case bad
    }

    func change(_ text: String, from stored: Double?, _ units: Units) -> Change {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return stored == nil ? .none : .to(nil) }
        guard let n = ProfileNumber.whole(text) else { return .bad }
        // One that reads the same as it was stays exactly as it was, whatever the server keeps after the point.
        if String(n) == self.text(stored, units) { return .none }
        return range(units).contains(n) ? .to(Double(n) * per(units)) : .bad
    }
}

/// Your own targets, each left out unless you set one.
private struct TargetsForm: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    let mode: NutritionMode
    @Environment(Dashboard.self) private var dashboard
    @FocusState private var focused: String?

    var body: some View {
        let units = dashboard.units
        let fields = NutritionTargetField.shown(mode).map { field in
            let stored = field.stored(settings.nutritionTargets)
            let text = draft.targetsTyped[field.key] ?? field.text(stored, units)
            return (field: field, text: text, change: field.change(text, from: stored, units))
        }
        let changes = fields.compactMap { f in if case .to(let value) = f.change { (f.field.key, value.map { $0 as Any } ?? NSNull()) } else { nil } }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                PanelHeading("Your own targets")
                ProfileFine(ProfileWords.targetsNote)
            }
            ForEach(fields, id: \.field.key) { f in
                let label = "\(f.field.label) (\(f.field.unit(units)))"
                ProfileField(label, error: f.change == .bad ? "Choose a \(ProfileNumber.between(f.field.range(units))), or leave it blank." : nil) {
                    TextField(label, text: Binding(get: { f.text }, set: { now in
                        guard now != f.text else { return }
                        draft.targetsTyped[f.field.key] = now
                        draft.targetsDone = ""
                    }), prompt: Text("None").foregroundStyle(Palette.muted))
                        .keyboardType(.numberPad)
                        .focused($focused, equals: f.field.key)
                        .inputBox(problem: f.change == .bad)
                        .duoFieldDone(focused == f.field.key)
                        .accessibilityIdentifier("target-\(f.field.key)")
                }
            }
            ProfileSave(label: "Save targets", ready: !changes.isEmpty && !fields.contains { $0.change == .bad }, busy: draft.targets.busy, done: draft.targetsDone,
                        error: draft.targets.error, id: "saveTargets") {
                hideKeyboard()
                Task {
                    // Only the ones that changed: the server keeps the rest as they are.
                    guard await draft.targets.put(["nutritionTargets": Dictionary(uniqueKeysWithValues: changes)], dashboard) else { return }
                    draft.targetsTyped = [:]
                    draft.targetsDone = "Saved."
                }
            }
        }
    }
}

/// What each page shows: a page at a time.
struct PagePartsPanel: View {
    let settings: ServerStatus.Settings
    @Bindable var draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let nutrition = settings.nutrition == true
        let pages = Cards.pages(nutrition: nutrition, optionalCards: dashboard.optionalCards).map(\.page)
        let page = pages.contains(draft.page) ? draft.page : .home
        let hidden = Cards.hiddenOffered(Set(dashboard.hiddenCards), nutrition: nutrition, optionalCards: dashboard.optionalCards).filter { !Cards.gone.contains($0) }
        Panel("What each page shows") {
            ProfileFine("Turning a part off only hides it. Your data stays.")
            Segmented("Page", value: Binding(get: { page }, set: { draft.page = $0 }), options: pages.map { .init(value: $0, label: $0.label) })
            Problem(draft.partsError)
            CardChoices(page: page).id(page)
        } action: {
            if !hidden.isEmpty {
                Button("Show all") {
                    draft.partsError = nil
                    Task {
                        do {
                            try await dashboard.showAllCards()
                        } catch {
                            if !APIClient.isCancellation(error), dashboard.phase == .ready { draft.partsError = error.localizedDescription }
                        }
                    }
                }
                .buttonStyle(.btnPlain(small: true))
                .accessibilityIdentifier("showAllCards")
            }
        }
    }
}
