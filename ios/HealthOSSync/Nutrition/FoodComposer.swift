import SwiftUI
import VisionKit

/// The way to log (src/pages/NutritionChat.tsx): one field for what you had, typed or spoken, a photo of it, or a
/// barcode's digits, which this iPhone can read with its camera. McFly estimates the amounts, and nothing counts until
/// they've been checked; the food databases are searched instead on request, or when there's no AI key. While an estimate
/// waits to be checked, it takes this panel's place.
struct AddFood: View {
    let model: FoodDayModel
    let day: FoodLogDay
    let mode: NutritionMode
    let units: Units
    let voice: VoiceNote?
    @Binding var pick: MealPhotoPick?
    /// Logged most in the last month, to log again.
    let often: [FoodEntry]

    var body: some View {
        if let review = model.review {
            Reviewing(model: model, review: review, today: day.today, mode: mode, units: units)
        } else {
            Composer(model: model, day: day, mode: mode, units: units, voice: voice, pick: $pick, often: often)
        }
    }

    /// Said wherever something is about to be logged on another day than today.
    static func forDay(_ date: String, today: String) -> String? { date == today ? nil : "For \(Fmt.day(date, "EEEEMMMMd"))" }
}

private struct Composer: View {
    let model: FoodDayModel
    let day: FoodLogDay
    let mode: NutritionMode
    let units: Units
    let voice: VoiceNote?
    @Binding var pick: MealPhotoPick?
    let often: [FoodEntry]
    @Environment(Dashboard.self) private var dashboard
    @State private var choosing = false

    var body: some View {
        // Availability keeps the last `can` heard, so a key added in Profile shows here at once.
        let can = dashboard.availability.foodCan ?? day.can
        let words = NutritionChat.words(model.text)
        let barcode = NutritionChat.isBarcode(words)
        let canEstimate = can?.estimate == true
        let estimates = canEstimate && !barcode
        let waiting = model.estimating || model.searching
        Panel("What did you have?", note: AddFood.forDay(day.date, today: day.today)) {
            VStack(alignment: .leading, spacing: 8) {
                let example = canEstimate ? "Two eggs on toast and a coffee" : "Greek yogurt, or the number under a barcode"
                // The example is a view of its own: a field's prompt is cut off at one line.
                ZStack(alignment: .topLeading) {
                    if model.text.isEmpty { Text(example).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false).accessibilityHidden(true) }
                    TextField("What did you have?", text: Binding(get: { model.text }, set: { new in
                        guard new != model.text else { return }
                        model.text = NutritionChat.prefix(new, utf16: NutritionChat.maxDescription)
                        model.found = nil
                    }), prompt: Text(""), axis: .vertical)
                        .lineLimit(2...8)
                        .keepsFocus("composer", in: model)
                        .accessibilityHint(example)
                        .accessibilityIdentifier("nutritionComposer")
                }
                .inputBox()
                .disabled(model.estimating)
                if let photo = model.photo {
                    HStack(spacing: 12) {
                        Image(uiImage: photo.preview).resizable().scaledToFill().frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                            .accessibilityLabel("The photo you chose")
                        Button("Remove the photo") { model.photo = nil }.buttonStyle(.btn(small: true)).disabled(model.estimating)
                    }
                }
                WrapLayout(spacing: 12, lineSpacing: 8) {
                    if canEstimate {
                        Button { choosing = true } label: { Label("Photo", systemImage: "camera") }
                            .buttonStyle(.btn)
                            .disabled(model.estimating)
                            .mealPhotoChoice(isPresented: $choosing, pick: $pick)
                    }
                    if DataScannerViewController.isSupported {
                        Button { model.scanning.toggle() } label: { Label(model.scanning ? "Stop scanning" : "Scan a barcode", systemImage: "barcode.viewfinder") }
                            .buttonStyle(.btn)
                            .disabled(model.estimating)
                    }
                    if can?.voice == true, let voice { VoiceButton(voice: voice, disabled: model.estimating) }
                }
                if model.scanning { scanner }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Spacer(minLength: 0)
                        send(words, barcode: barcode, estimates: estimates, waiting: waiting)
                    }
                    VStack(alignment: .leading, spacing: 8) { send(words, barcode: barcode, estimates: estimates, waiting: waiting) }
                }
                Problem(model.problem ?? voice?.error ?? model.estimateError)
            }
            if let found = model.found { Found(model: model, found: found.search, barcode: found.barcode, usda: can?.usda == true, mode: mode, units: units) }
            if let hint = NutritionChat.hint(can: can, mode: mode) { small(LinkedText(hint)) }
            if let line = NutritionChat.keyLine(can: can, byok: dashboard.availability.byok) { small(LinkedText(line)) }
            if mode.showsAll, !often.isEmpty { LogAgain(model: model, often: often, units: units) }
            if mode.showsAmounts {
                WrapLayout(spacing: 12, lineSpacing: 4) {
                    Text("Know the amounts?").frame(minHeight: 44)
                    Button("Type them in") { model.sheet = .typing }.buttonStyle(.btn(small: true)).frame(minHeight: 44).accessibilityIdentifier("typeAmounts")
                }
                .font(.app(.text))
                .foregroundStyle(Palette.ink)
            }
        }
    }

    private func small(_ text: some View) -> some View { text.font(.app(.small)).foregroundStyle(Palette.muted) }

    @ViewBuilder private func send(_ words: String, barcode: Bool, estimates: Bool, waiting: Bool) -> some View {
        if estimates {
            Button("Search foods") { search(words, barcode: false) }.buttonStyle(.btn).disabled(waiting || words.count < 2)
        }
        Button(estimates ? (model.estimating ? "Working it out" : mode.showsAmounts ? "Estimate" : "Make the list") : model.searching ? "Searching" : barcode ? "Look it up" : "Search foods") {
            if estimates {
                model.focus = nil
                voice?.clearError()
                Task { await model.estimate(words, model.photo?.jpeg, at: model.when(dashboard.timeZone), dashboard) }
            } else {
                search(words, barcode: barcode)
            }
        }
        .buttonStyle(.btnPrimary)
        .disabled(waiting || !(estimates ? !words.isEmpty || model.photo != nil : words.count > 1))
        .accessibilityIdentifier("nutritionSend")
    }

    private func search(_ words: String, barcode: Bool) {
        model.focus = nil
        voice?.clearError()
        Task { await model.search(words, barcode: barcode, dashboard) }
    }

    @ViewBuilder private var scanner: some View {
        if DataScannerViewController.isAvailable {
            BarcodeReader { code in
                // The same one stays in view while it's looked up, and after one that wasn't found.
                guard !model.searching, model.text != code else { return }
                model.text = code
                Task { await model.search(code, barcode: true, scanned: true, dashboard) }
            }
        } else {
            small(Text("Scanning needs the camera. Type the numbers under the barcode instead.").fixedSize(horizontal: false, vertical: true))
        }
    }
}

/// The iPhone's barcode reader: at most 480 wide, so a wide column never makes it a thin strip. It starts reading again
/// when its size changes (a fold) and when it comes back on screen: BarcodeScanner starts once, as it's made.
private struct BarcodeReader: View {
    let onCode: (String) -> Void
    @State private var size: CGSize?
    @State private var run = 0
    @State private var shown = false

    var body: some View {
        BarcodeScanner(onCode: onCode)
            .id(run)
            .frame(maxWidth: 480)
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { new in
                if let size, size != new { run += 1 }
                size = new
            }
            .onAppear {
                if shown { run += 1 }
                shown = true
            }
            .accessibilityLabel("Barcode reader")
    }
}

/// Held while you talk, so it isn't a Button. The finger lifting is the one way a held note is sent: a hold that ends any
/// other way (the microphone's question, a scroll that takes the touch, a fold) is thrown away, with a line saying so.
private struct VoiceButton: View {
    let voice: VoiceNote
    let disabled: Bool
    /// Goes back to false however the touch ends, so a recording never outlives the finger.
    @GestureState private var held = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        let recording = voice.state == .recording
        // As wide as its longest words, so it doesn't move under the finger.
        Label { ZStack(alignment: .leading) { Text("Let go to stop, 0:00").hidden(); Text(voice.label) } } icon: { Image(systemName: recording ? "mic.fill" : "mic") }
            .font(.app(.text, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(disabled ? Palette.muted : Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background(held || recording || disabled ? Palette.hover : Palette.surface, in: shape)
            .overlay(shape.strokeBorder(disabled ? Palette.line : Palette.mark))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, state, _ in state = true }
                .onEnded { _ in voice.release() }, including: disabled ? .none : .all)
            // Checked once this touch's events are all in, so a normal end has already sent it by then.
            .onChange(of: held) { _, down in if down { voice.press() } else { Task { @MainActor in voice.holdCancelled() } } }
            .sensoryFeedback(.impact(weight: .light), trigger: recording) { _, on in on }
            .accessibilityElement()
            .accessibilityLabel("Voice note")
            .accessibilityValue(voice.label)
            .accessibilityHint(recording ? "Activate again to stop." : "Activate to record, and again to stop.")
            .accessibilityAddTraits(recording ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { voice.toggle() }
            .disabled(disabled)
            .accessibilityIdentifier("nutritionVoice")
    }
}

/// An estimate to check: change a name or how many, leave something out, or tell McFly what's wrong. Then it's saved.
private struct Reviewing: View {
    let model: FoodDayModel
    @Bindable var review: EstimateReview
    let today: String
    let mode: NutritionMode
    let units: Units
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var model = model
        let waiting = model.estimating || review.busy
        Panel("Check this before it's saved", note: review.drafts.first.flatMap { AddFood.forDay($0.date, today: today) }) {
            if let made = model.made, made.batch == review.batch, !made.note.isEmpty { Text(made.note).fixedSize(horizontal: false, vertical: true) }
            if let rough = EstimateReview.rough(mode) { Text(rough).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(review.kept) { k in
                    if k.id != review.kept.first?.id { Hairline() }
                    item(k)
                }
            }
            let together = review.altogether(mode: mode, units: units)
            if !together.isEmpty { (Text("Together ").foregroundStyle(Palette.muted) + Text(together)).fixedSize(horizontal: false, vertical: true) }
            ProfileField("Something wrong?") {
                TextField("Something wrong?", text: $model.change, prompt: Text("The coffee had no milk").foregroundStyle(Palette.muted), axis: .vertical)
                    .onChange(of: model.change) { _, new in model.change = NutritionChat.prefix(new, utf16: 300) }
                    .keepsFocus("change", in: model)
                    .inputBox()
            }
            Button(model.estimating ? "Working it out" : "Estimate again") {
                model.focus = nil
                Task { await model.correct(dashboard) }
            }
            .buttonStyle(.btn)
            .disabled(waiting || NutritionChat.words(model.change).isEmpty)
            Problem(review.error ?? model.estimateError)
            FoodTimeField(time: $review.time)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    end(waiting)
                }
                VStack(alignment: .leading, spacing: 8) { end(waiting) }
            }
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
    }

    private func item(_ k: EstimateReview.Kept) -> some View {
        let portion = review.byID[k.id]?.portion ?? ""
        let line = review.line(k, mode: mode, units: units)
        let quantity = "quantity-\(k.id)"
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: review.binding(k.id, \.name), prompt: Text("")).keepsFocus("name-\(k.id)", in: model).inputBox()
            HStack(spacing: 12) {
                TextField("How many: \(k.name)", text: review.binding(k.id, \.quantity), prompt: Text("")).keyboardType(.decimalPad).keepsFocus(quantity, in: model).inputBox().frame(width: 72)
                VStack(alignment: .leading, spacing: 0) {
                    Text("× \(portion.isEmpty ? "portion" : portion)").foregroundStyle(Palette.ink)
                    if !line.isEmpty { Text(line).foregroundStyle(Palette.muted) }
                }
                .font(.app(.small))
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                IconButton("xmark", "Leave out \(k.name)") { review.leaveOut(k.id) }.padding(.trailing, -12)
            }
            .duoFieldDone(model.focus == quantity, under: true)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder private func end(_ waiting: Bool) -> some View {
        let writes = EstimateReview.Writes.dashboard(dashboard)
        Button("Discard") { Task { if await review.discard(writes) { model.reviewed() } } }.buttonStyle(.btn).disabled(waiting)
        Button(review.saveTitle) {
            model.focus = nil
            Task { if await review.save(writes) != nil { model.reviewed() } }
        }
        .buttonStyle(.btnPrimary)
        .disabled(waiting || review.kept.isEmpty)
        .accessibilityIdentifier("saveEstimate")
    }
}

/// What the food databases have for some words, or for a barcode's digits. Choosing one asks how much.
private struct Found: View {
    let model: FoodDayModel
    let found: FoodSearch
    let barcode: Bool
    let usda: Bool
    let mode: NutritionMode
    let units: Units

    var body: some View {
        let databases = FoodText.databases(usda: usda)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(found.notes, id: \.self) { Text($0).font(.app(.small)).foregroundStyle(Palette.muted) }
            VStack(spacing: 0) {
                ForEach(found.results) { f in
                    if f.id != found.results.first?.id { Hairline() }
                    let first = f.portions.first
                    PanelRow(f.name, note: [f.brand, first?.label, usda ? FoodText.database(f.ref) : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                             open: { model.sheet = .food(f, barcode: barcode) }) {
                        if let kcal = first?.values["energy_kcal"], mode.showsAll { Text(FoodText.written("energy_kcal", kcal, units)).monospacedDigit() }
                    }
                }
            }
            if found.results.isEmpty, found.notes.isEmpty {
                Text(!barcode ? "Nothing found. Try fewer words, or other ones."
                     : "That barcode isn't in \(databases). \(mode.showsAmounts ? "Type in the amounts from its label instead." : "Search for the food by name instead.")")
                    .font(.app(.text)).foregroundStyle(Palette.ink)
            }
            Text("Foods are from \(databases). healthOS's server sends them your search, never your name.").font(.app(.small)).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Foods found")
    }
}

/// What was logged most in the last month, to log again with one tap. Only for someone who sees every amount: the copy
/// is made from what this iPhone was sent, so an amount they hid would be missing from it.
private struct LogAgain: View {
    let model: FoodDayModel
    let often: [FoodEntry]
    let units: Units
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WrapLayout(spacing: 12, lineSpacing: 0) {
                Text("Log again").font(.app(.small)).foregroundStyle(Palette.muted).frame(minHeight: 44)
                ForEach(often) { e in
                    Button { Task { _ = await model.again.add(FoodBody.again(e, at: model.when(dashboard.timeZone)), e.name, dashboard) } } label: {
                        Label { Text(e.name).lineLimit(1) } icon: { Image(systemName: "plus") }
                    }
                    .buttonStyle(.btn(small: true))
                    .frame(minHeight: 44)
                    .disabled(model.again.busy)
                    .accessibilityHint([FoodText.portion(e), FoodText.inWords(e.values, units)].filter { !$0.isEmpty }.joined(separator: ", "))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Log again")
            JustAdded(tap: model.again)
        }
    }
}

/// "Added Greek yogurt", with a way to take it back.
struct JustAdded: View {
    let tap: OneTap
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if let last = tap.last {
            HStack(spacing: 12) {
                Text("Added \(last.words)").font(.app(.small)).foregroundStyle(Palette.ink)
                Button("Undo") { Task { await tap.undo(dashboard) } }.buttonStyle(.btn(small: true)).disabled(tap.busy)
            }
            .frame(minHeight: 44)
        }
        Problem(tap.error)
    }
}
