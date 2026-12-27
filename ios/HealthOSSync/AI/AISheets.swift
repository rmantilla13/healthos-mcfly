import SwiftUI

// The two key sheets (src/components/ai/AiSheets.tsx), opened from Profile's AI tab, by #/profile?connect=chatbot or
// ?connect=openai (Nutrition's setup line), and from Ask McFly. `onClose` is the presenter's own close, or the sheet's
// dismiss.
//
// A key is sent once, to be checked with its provider and stored encrypted by the server; nothing here keeps it after
// a save, and the server only ever sends back its last four characters. Each sheet reads GET /api/ai as it opens and
// shows the status each write answers with. Signed out, either sheet closes: nothing of the person stays on screen.

/// Who answers Ask McFly, and your own key for it: OpenAI, Claude or Gemini, or the server's shared Claude.
struct ChatbotSheet: View {
    var onClose: (() -> Void)?

    init(onClose: (() -> Void)? = nil) { self.onClose = onClose }

    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var model = AIKeysModel()
    @State private var form = ChatbotForm()

    var body: some View {
        let typed = model.status.map { form.keyTyped || form.modelChanged($0) } ?? false
        AIKeySheet(title: "Who answers Ask McFly", size: .md, model: model, typed: typed, instead: { $0.shared ? AIWords.sharedAnswers : AIWords.ask },
                   action: model.status.flatMap { form.primary($0, busy: model.busy) }.map { ($0.title, $0.enabled, save) }, close: close, forget: {
            form = ChatbotForm()
            model = AIKeysModel()
            leave()
        }) { status in
            choices(status)
            if let p = form.pick?.provider {
                AIKeyPart(provider: p, model: model, key: $form.key, replacing: $form.replacing, removing: AIWords.removing(p, status), save: save) { form.choose(.own(p), model.status) }
                    .id(p)
                AIField(label: "Model (optional)") {
                    TextField("", text: $form.model, prompt: Text("The default model").foregroundStyle(Palette.muted))
                        .onChange(of: form.model) { _, value in if value.count > 100 { form.model = String(value.prefix(100)) } }
                        .accessibilityIdentifier("aiModel")
                }
                .disabled(model.busy)
            }
            if let pick = form.pick {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AIWords.whereQuestionsGo(pick))
                    if pick == .own(.gemini) { Text(AIWords.geminiTip) }
                }
                .font(.app(.small))
                .fixedSize(horizontal: false, vertical: true)
                .inset()
            }
        }
        .accessibilityIdentifier("chatbotSheet")
        .onChange(of: model.status, initial: true) { _, s in if let s, form.pick == nil { form.choose(ChatbotForm.opening(s), s) } }
    }

    private func choices(_ status: AiStatus) -> some View {
        VStack(spacing: 8) {
            ForEach(AIProvider.allCases) { p in
                choice(.own(p), p.label, status.key(p.rawValue).map { "Your key ending \($0.last4)" } ?? "Needs your own key", status)
            }
            if status.shared { choice(.shared, "healthOS's shared Claude", "No key needed, with a daily question limit", status) }
        }
        .disabled(model.busy)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Who answers Ask McFly")
    }

    private func choice(_ c: ChatChoice, _ name: String, _ note: String, _ status: AiStatus) -> some View {
        ChoiceCard(name, subtitle: note, isOn: form.pick == c) {
            form.choose(c, status)
            model.note = nil
        } accessory: {
            if c == status.inUse { Chip("In use") }
        }
        .accessibilityIdentifier("choice-\(c.raw)")
    }

    private func save() {
        guard !model.busy, let status = model.status, form.primary(status, busy: false)?.enabled == true, let plan = form.save(status) else { return }
        Task {
            let asked = dashboard.session
            let ok = await model.run(dashboard, done: plan.done) { client in
                var last = status
                for step in plan.steps {
                    // The session ended while the step before was on its way: the next is never sent as whoever is here now.
                    guard dashboard.stillCurrent(asked) else { throw CancellationError() }
                    last = try await client.run(step)
                }
                return last
            }
            if ok { form.settle() }
        }
    }

    /// The typed key goes; the rest stays on screen while the sheet slides away, so it never flashes "Loading…".
    private func close() {
        form.key = ""
        leave()
    }

    private func leave() { if let onClose { onClose() } else { dismiss() } }
}

/// Your own OpenAI key, for meal photos and descriptions, voice notes and portraits.
struct OpenAIKeySheet: View {
    var onClose: (() -> Void)?

    init(onClose: (() -> Void)? = nil) { self.onClose = onClose }

    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var model = AIKeysModel()
    @State private var key = ""
    @State private var replacing = false

    var body: some View {
        let connected = model.status?.key("openai") != nil
        let typed = !ChatbotForm.trimmed(key).isEmpty
        AIKeySheet(title: "Your OpenAI key", size: .sm, model: model, typed: typed, instead: { AIWords.meanwhile($0) ?? AIWords.ask },
                   action: connected && !replacing ? nil : (model.busy ? "Checking with OpenAI…" : "Check and save key", !model.busy && typed, save), close: close, forget: {
            settle()
            model = AIKeysModel()
            leave()
        }) { status in
            Text(AIWords.openAILede).fixedSize(horizontal: false, vertical: true)
            AIKeyPart(provider: .openai, model: model, key: $key, replacing: $replacing, removing: AIWords.removing(.openai, status, too: true), save: save, removed: settle)
            if !connected, let meanwhile = AIWords.meanwhile(status) { Text(meanwhile).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 8) {
                Text(AIWords.openAIWhere)
                Text(AIWords.openAIPortraits(connected: connected, serverPortraits: status.portraits))
            }
            .font(.app(.small))
            .fixedSize(horizontal: false, vertical: true)
            .inset()
            if status.inUse != .own(.openai) {
                Text(AIWords.openAIForMcFly(connected: connected)).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("openAIKeySheet")
    }

    private func save() {
        let typed = ChatbotForm.trimmed(key)
        guard !model.busy, !typed.isEmpty, model.status?.byok == true else { return }
        Task { if await model.run(dashboard, done: AIWords.openAIConnected, { try await $0.saveOpenAIKey(typed) }) { settle() } }
    }

    private func settle() {
        key = ""
        replacing = false
    }

    private func close() {
        key = ""
        leave()
    }

    private func leave() { if let onClose { onClose() } else { dismiss() } }
}

#if targetEnvironment(simulator)
/// Scripted runs in the Simulator only: `-aiSheet chatbot` or `-aiSheet openai` opens that sheet over Home once
/// signed in, so the sheets can be seen before Profile (another slice) offers their rows. Never in a device build.
struct AISheetLaunchHook: ViewModifier {
    @Environment(Dashboard.self) private var dashboard
    @State private var sheet: String?
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .onChange(of: dashboard.phase == .ready, initial: true) { _, ready in
                guard ready, !shown, let asked = UserDefaults.standard.string(forKey: "aiSheet") else { return }
                shown = true
                sheet = asked
            }
            .sheet(item: Binding(get: { sheet.map(HookSheet.init) }, set: { sheet = $0?.id })) { s in
                if s.id == "openai" { OpenAIKeySheet { sheet = nil } } else { ChatbotSheet { sheet = nil } }
            }
    }

    private struct HookSheet: Identifiable { let id: String }
}
#endif
