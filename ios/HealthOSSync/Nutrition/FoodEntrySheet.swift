import SwiftUI

/// A dialog for an entry to change, a food from the databases to add, or, with neither, one typed in from its label
/// (EntrySheet in src/pages/FoodLog.tsx).
struct FoodEntrySheet: View {
    let what: FoodDayModel.Sheet
    let mode: NutritionMode
    let units: Units
    /// The day a new one goes on.
    let when: () -> FoodMoment
    let added: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var start: (name: String, time: String, count: String)
    @State private var name: String
    @State private var time: String
    @State private var count: String
    @State private var portion = 0
    @State private var typed: [String: String] = [:]
    @State private var saving = false
    @State private var error: String?
    @State private var deleting = false
    @FocusState private var focus: String?
    @ScaledMetric(relativeTo: .body) private var column: CGFloat = 180

    init(what: FoodDayModel.Sheet, mode: NutritionMode, units: Units, when: @escaping () -> FoodMoment, added: @escaping () -> Void = {}) {
        (self.what, self.mode, self.units, self.when, self.added) = (what, mode, units, when, added)
        let start = if case .entry(let e) = what { (e.name, e.time, foodQuantityText(e.quantity)) } else { ("", when().time, "1") }
        _start = State(initialValue: start)
        _name = State(initialValue: start.0)
        _time = State(initialValue: start.1)
        _count = State(initialValue: start.2)
    }

    private var entry: FoodEntry? { if case .entry(let e) = what { e } else { nil } }
    private var food: FoodResult? { if case .food(let f, _) = what { f } else { nil } }
    private var many: Double? { foodQuantity(count) }

    /// What isn't typed over follows how many, as it does on the server.
    private func text(_ f: FoodField) -> String { typed[f.key] ?? f.text(entry, quantity: many, units: units) }

    private var changed: Bool {
        name != start.name || time != start.time || count != start.count || portion != 0
            || typed.contains { FoodField(key: $0.key).text(entry, quantity: many, units: units) != $0.value }
    }

    var body: some View {
        SheetScaffold(title: food?.name ?? (entry == nil ? "Type it in" : "Change this"), size: .sm, unsaved: .when(changed: changed, saving: saving)) {
            if let food {
                field("Portion") {
                    Picker("Portion", selection: $portion) { ForEach(Array(food.portions.enumerated()), id: \.offset) { Text($1.label).tag($0) } }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(minHeight: 44)
                }
            } else {
                field("What was it?", hint: entry == nil ? "You can leave this empty." : nil) {
                    TextField("What was it?", text: $name).inputBox().accessibilityIdentifier("foodName")
                        .onChange(of: name) { _, new in name = NutritionChat.prefix(new, utf16: 100) }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 16) {
                if entry != nil || food != nil {
                    let hint = entry.flatMap { $0.portion.isEmpty ? nil : "Each is \($0.portion)" }
                    field("How many", hint: hint) { number("How many", "quantity", $count) }
                }
                FoodTimeField(time: $time)
                if food == nil {
                    ForEach(FoodField.typed(mode)) { f in
                        field(f.label(units)) { number(f.label(units), f.key, Binding(get: { text(f) }, set: { typed[f.key] = $0 })) }
                    }
                }
            }
            if let food, let many, mode.showsAmounts, food.portions.indices.contains(portion) {
                let words = FoodText.inWords(FoodText.scaled(food.portions[portion].values, by: many), units)
                Text(words.isEmpty ? "The amounts for this food aren't known." : words).fixedSize(horizontal: false, vertical: true).inset()
            }
            Problem(error)
        } footer: {
            if let entry {
                Button("Delete entry") { deleting = true }
                    .buttonStyle(.btnDanger)
                    .disabled(saving)
                    .alert("Delete \(entry.name)?", isPresented: $deleting) {
                        Button("Delete entry", role: .destructive) { run { try await dashboard.deleteFood(entry) } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("It goes from this day's log and its totals. You can't undo this.")
                    }
            }
            Button(saving ? "Saving…" : entry == nil ? "Add to the log" : "Save changes") {
                focus = nil
                run(save)
            }
            .buttonStyle(.btnPrimary)
            .disabled(saving)
            .accessibilityIdentifier("saveFood")
        }
        .keyboardDismissal()
    }

    private func field(_ label: String, hint: String? = nil, @ViewBuilder _ control: () -> some View) -> some View { ProfileField(label, hint: hint, control: control) }

    private func number(_ label: String, _ key: String, _ text: Binding<String>) -> some View {
        TextField(label, text: text, prompt: Text("")).keyboardType(.decimalPad).focused($focus, equals: key).inputBox().accessibilityLabel(label).accessibilityIdentifier("food-\(key)")
            .duoFieldDone(focus == key)
    }

    private func save() async throws {
        if let entry {
            if let body = try FoodBody.patch(entry, name: name, time: time, quantity: many, typed: typed, units: units) { try await dashboard.changeFood(entry, body) }
            return
        }
        guard let many else { throw FoodError("Choose an amount above 0 and up to 50.") }
        let date = when().date
        if case .food(let food, let barcode) = what {
            try await dashboard.addFood(FoodBody.food(ref: food.ref, portionIndex: portion, quantity: many, barcode: barcode, date: date, time: time))
        } else {
            var values: [String: Double] = [:]
            for f in FoodField.typed(mode) { if let raw = typed[f.key], let v = try f.amount(raw, units: units) { values[f.key] = v } }
            try await dashboard.addFood(FoodBody.quick(name: name, values: values, date: date, time: time))
        }
        added()
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !saving else { return }
        (saving, error) = (true, nil)
        Task {
            do {
                try await work()
                dismiss()
            } catch {
                if !APIClient.isCancellation(error) { self.error = error.foodMessage }
            }
            saving = false
        }
    }
}

/// "Time", with "HH:MM" behind it.
struct FoodTimeField: View {
    @Binding var time: String

    var body: some View {
        DatePicker(selection: Binding(get: { FoodBody.date(forTime: time) }, set: { time = FoodBody.time($0) }), displayedComponents: .hourAndMinute) {
            Text("Time").font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
        }
        .frame(minHeight: 44)
    }
}
