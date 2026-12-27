import SwiftUI

// Logging a day (src/components/cycle/LogDay.tsx): today in one tap on the page, and any day in full in a sheet.

/// The day as it's shown, and how to change it.
private struct CycleEdit {
    let of: CycleFields
    let set: (@escaping CycleModel.Change) -> Void

    /// Tapping one that's on takes it off.
    func one(_ field: WritableKeyPath<CycleFields, String?>, _ key: String) {
        let next = of[keyPath: field] == key ? nil : key
        set { $0[keyPath: field] = next }
    }

    func flag(_ field: WritableKeyPath<CycleFields, Bool?>) {
        let next: Bool? = of[keyPath: field] == true ? nil : true
        set { $0[keyPath: field] = next }
    }

    func symptom(_ key: String) {
        let on = of.symptoms?.contains(key) == true
        set { day in
            let others = (day.symptoms ?? []).filter { $0 != key }
            let symptoms = on ? others : (others + [key]).sorted()
            day.symptoms = symptoms.isEmpty ? nil : symptoms
        }
    }
}

/// A few things to tap, that wrap.
private struct Taps: View {
    let label: String
    var hint: String?
    let options: [CycleChoice]
    let on: (String) -> Bool
    let tap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            WrapLayout(spacing: 8, lineSpacing: 8) {
                ForEach(options, id: \.key) { option in
                    ChipToggle(option.label, isOn: Binding(get: { on(option.key) }, set: { _ in tap(option.key) }))
                }
            }
            if let hint { Text(hint).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

private struct One: View {
    let label: String
    var hint: String?
    let field: WritableKeyPath<CycleFields, String?>
    let options: [CycleChoice]
    let edit: CycleEdit

    var body: some View {
        Taps(label: label, hint: hint, options: options, on: { edit.of[keyPath: field] == $0 }, tap: { edit.one(field, $0) })
    }
}

/// What's logged most: bleeding and symptoms.
private struct Basics: View {
    let edit: CycleEdit

    var body: some View {
        One(label: "Flow", field: \.flow, options: CycleWords.flow.filter { $0.key != "unspecified" || edit.of.flow == "unspecified" }, edit: edit)
        Taps(label: "Period", options: [("periodStart", "First day of my period"), ("spotting", "Spotting")],
             on: { $0 == "spotting" ? edit.of.spotting == true : edit.of.periodStart == true }, tap: { edit.flag($0 == "spotting" ? \.spotting : \.periodStart) })
        Taps(label: "Symptoms", options: CycleWords.symptom, on: { edit.of.symptoms?.contains($0) == true }, tap: edit.symptom)
    }
}

private struct FromApple: View {
    let apple: CycleFields?
    let units: Units

    var body: some View {
        if let apple, case let words = CycleWords.describe(apple, units), !words.isEmpty {
            Text("From Apple Health: \(words). If you log the same thing here, yours counts instead.").font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CycleLogToday: View {
    let model: CycleModel
    let data: CycleData
    let units: Units
    let more: () -> Void

    var body: some View {
        Panel("Log today", note: Fmt.day(data.today, "EEEEMMMMd")) {
            VStack(alignment: .leading, spacing: 20) {
                FromApple(apple: model.today?.apple, units: units)
                Basics(edit: CycleEdit(of: model.todayShown, set: model.tap))
                Problem(model.saveError)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { status.fixedSize(); Spacer(minLength: 0); button }
                    VStack(alignment: .leading, spacing: 8) { status; button }
                }
            }
        }
        .onChange(of: model.status) { _, now in if now != "Saving…" { AccessibilityNotification.Announcement(now).post() } }
    }

    private var status: some View { Text(model.status).font(.app(.small)).foregroundStyle(Palette.muted) }
    private var button: some View { Button("Tests, temperature and more", action: more).buttonStyle(.btn(small: true)) }
}

/// Any day that's been, with everything that can be logged.
struct CycleDaySheet: View {
    let date: String
    let data: CycleData
    let units: Units
    let model: CycleModel
    @Environment(\.dismiss) private var dismiss
    @State private var edits: [CycleModel.Change] = []
    @State private var typed: String?
    @State private var clearing = false
    @State private var saving = false
    @State private var problem: String?

    /// A waking temperature as typed, in °C. nil for nothing typed; throws for one that can't be right.
    static func celsius(_ text: String, _ units: Units) throws -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        let v = Double(t.replacingOccurrences(of: ",", with: ".")) ?? .nan
        let celsius = units == .imperial ? (v - 32) * 5 / 9 : v
        guard celsius >= 34, celsius <= 40 else {
            throw APIError.server(400, "Write the temperature as a number between \(Fmt.number(units.temp(34).value)) and \(Fmt.number(units.temp(40).value))\(units.temp(0).unit).")
        }
        return celsius
    }

    var body: some View {
        let day = data.days.first { $0.day.date == date }
        let stored = day?.manual ?? CycleFields()
        let of = edits.reduce(into: stored) { day, change in change(&day) }
        let edit = CycleEdit(of: of, set: { edits.append($0) })
        let kept = of.bbt.map { Fmt.number(units.temp($0).value, 2) } ?? ""
        let unit = units.temp(0).unit
        SheetScaffold(title: title, unsaved: .when(changed: (typed ?? kept) != kept || of != stored, saving: saving)) {
            VStack(alignment: .leading, spacing: 20) {
                if case let what = CycleDayReader(data)(date), let n = what.day {
                    Text((["Day \(n) of \(data.current.map { date >= $0.start } == true ? "this" : "that") cycle"] + what.words).joined(separator: ". ") + ".").foregroundStyle(Palette.muted)
                }
                FromApple(apple: day?.apple, units: units)
                Basics(edit: edit)
                One(label: "Ovulation test", field: \.ovulationTest, options: CycleWords.test, edit: edit)
                One(label: "Cervical mucus", field: \.mucus, options: CycleWords.mucus, edit: edit)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Temperature on waking (\(unit))").font(.app(.text, weight: .medium)).accessibilityHidden(true)
                    TextField(units == .imperial ? "97.7" : "36.5", text: Binding(get: { typed ?? kept }, set: { typed = $0 }))
                        .keyboardType(.decimalPad)
                        .inputBox()
                        .accessibilityLabel("Temperature on waking (\(unit))")
                    Text("Taken with a thermometer, before getting up.").font(.app(.small)).foregroundStyle(Palette.muted)
                }
                One(label: "Temperature may be off", hint: "This leaves the morning’s readings, from your thermometer, Watch and WHOOP, out of the search for a rise.", field: \.tempDisturbed,
                    options: CycleWords.disturbed, edit: edit)
                One(label: "Sex", field: \.sexualActivity, options: CycleWords.sex, edit: edit)
                Problem(problem)
            }
        } footer: {
            if day?.manual != nil {
                Button("Clear what I logged") { clearing = true }
                    .buttonStyle(.btnDanger)
                    .disabled(saving)
                    .confirmationDialog("Clear what you logged on this day?", isPresented: $clearing, titleVisibility: .visible) {
                        Button("Clear what I logged", role: .destructive) { send { $0 = CycleFields() } }
                    } message: {
                        Text("It can't be undone. Anything from Apple Health stays.")
                    }
            }
            Button(saving ? "Saving…" : "Save changes") {
                do {
                    // One that wasn't changed stays exactly as it was stored.
                    let text = typed ?? kept, celsius = text == kept ? nil : try Self.celsius(text, units), edits = edits
                    send { day in
                        for change in edits { change(&day) }
                        if text != kept { day.bbt = celsius }
                    }
                } catch { problem = error.localizedDescription }
            }
            .buttonStyle(.btnPrimary)
            .disabled(saving)
        }
        .keyboardDismissal()
    }

    private var title: String { date == data.today ? "Today" : Fmt.day(date, "EEEEMMMMd" + (date.prefix(4) == data.today.prefix(4) ? "" : "yyyy")) }

    private func send(_ change: @escaping CycleModel.Change) {
        problem = nil
        saving = true
        Task {
            do {
                try await model.save(date, change)
                Task { await model.refresh() }
                dismiss()
            } catch {
                if !(error is CancellationError) { problem = error.localizedDescription }
            }
            saving = false
        }
    }
}
