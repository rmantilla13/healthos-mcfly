import SwiftUI

// What the two key sheets share (src/components/ai/AiSheets.tsx): the status they read and write (useKeys), the sheet
// itself (KeySheet), and a provider's key (KeyPart).

/// A line under a sheet's form: what went through, or what went wrong.
struct AINote: Equatable {
    let ok: Bool
    let text: String
}

/// One key sheet's AiStatus and its requests. The sheet reads GET /api/ai when it opens, as the web's does, and each
/// write answers with the status it shows next. Memory only: it goes with the sheet. Nothing here ever holds a key.
@MainActor
@Observable
final class AIKeysModel {
    var status: AiStatus?
    /// The server is older than own keys (GET /api/ai answered 404).
    var missing = false
    var loadError: String?
    var busy = false
    var note: AINote?

    /// GET /api/ai, fresh each time a sheet opens. Signed out, nothing is read.
    func load(_ dashboard: Dashboard) async {
        guard dashboard.phase == .ready else { return }
        #if targetEnvironment(simulator)
        switch UserDefaults.standard.string(forKey: "aiPreview") {
        case "older":
            missing = true
            return
        case let state?:
            if let preview = Self.preview(state) {
                status = preview
                return
            }
        case nil: break
        }
        #endif
        // The server and the person (`Dashboard.session`): the same account id on another server isn't the same person.
        let asked = dashboard.session
        do {
            let s = try await dashboard.fetchForThisSession { try await $0.aiStatus() }
            guard dashboard.phase == .ready, dashboard.stillCurrent(asked) else { return }
            if let s {
                status = s
                dashboard.availability.heard(ai: s)
            } else {
                missing = true
            }
        } catch {
            if APIClient.isCancellation(error) { return }
            loadError = error.aiMessage
        }
    }

    /// One save or removal: the status it answers with, and `done` once it went through; the server's words if not.
    /// The rest of the app hears the new status, and what it changed (Ask McFly's provider, what reads a meal) is read
    /// again, as the web's notifyDataChanged does.
    @discardableResult
    func run(_ dashboard: Dashboard, done: String, _ work: (APIClient) async throws -> AiStatus) async -> Bool {
        guard !busy, dashboard.phase == .ready else { return false }
        let asked = dashboard.session
        busy = true
        note = nil
        defer { busy = false }
        do {
            let s = try await dashboard.fetchForThisSession(work)
            // Signed out, someone else signed in, or another server set, while it was on its way: nothing of it lands.
            guard dashboard.phase == .ready, dashboard.stillCurrent(asked) else { return false }
            status = s
            note = AINote(ok: true, text: done)
            dashboard.availability.heard(ai: s)
            dashboard.mcfly.attach(to: dashboard)
            Task {
                await dashboard.mcfly.refreshStatus()
                await dashboard.refreshIfChanged(includeStatus: false)
            }
            return true
        } catch {
            // Answered for a session that's over: nothing to say to whoever is here now.
            guard dashboard.stillCurrent(asked) else { return false }
            // A key can be in even when the choice after it wasn't: show what's stored.
            if let stored = try? await dashboard.fetchForThisSession({ try await $0.aiStatus() }), dashboard.stillCurrent(asked) { status = stored }
            note = AINote(ok: false, text: APIClient.isCancellation(error) ? "Something went wrong. Try again in a moment." : error.aiMessage)
            return false
        }
    }
}

#if targetEnvironment(simulator)
extension AIKeysModel {
    /// Scripted runs in the Simulator only, for screenshots of states a local server can't reach with made-up keys:
    /// `-aiPreview keys` (an OpenAI key in use and a Claude key that needs attention, made up), `-aiPreview shared`
    /// (keys can't be stored; the shared Claude answers), `-aiPreview older` (a server without own keys). Writes still
    /// go to the server. Never in a device build.
    static func preview(_ state: String) -> AiStatus? {
        switch state {
        case "keys":
            return AiStatus(byok: true, shared: true,
                            keys: [AiStatus.Key(provider: "openai", last4: "Q7xa", model: nil, addedAt: 1, lastUsedAt: 2, lastError: nil),
                                   AiStatus.Key(provider: "anthropic", last4: "9fKe", model: "claude-sonnet-4-5", addedAt: 1, lastUsedAt: nil, lastError: "auth")],
                            chat: AiStatus.Use(provider: "openai", source: "own", model: "gpt-5.1"), chatChoice: "openai",
                            estimate: AiStatus.Use(provider: "openai", source: "own"), voice: true, portraits: true)
        case "shared":
            return AiStatus(byok: false, shared: true, chat: AiStatus.Use(provider: "anthropic", source: "shared", model: "claude-sonnet-4-5"),
                            estimate: AiStatus.Use(provider: "anthropic", source: "shared"))
        default:
            return nil
        }
    }
}
#endif

extension Dashboard {
    /// Who the server says is signed in, to tell a reply that lands after someone else signed in from one that didn't.
    var personID: String? { status?.user?.id ?? account?.id }
}

/// A dialog about a key: how the last change went, and the one button that saves (KeySheet). Signed out underneath, it
/// forgets what it shows and closes: nothing of the person stays, not even while the sheet slides away.
struct AIKeySheet<Content: View>: View {
    let title: String
    let size: SheetSize
    let model: AIKeysModel
    /// Something typed that isn't saved.
    let typed: Bool
    /// What it says where keys can't be stored.
    let instead: (AiStatus) -> String
    let action: (title: String, enabled: Bool, run: () -> Void)?
    let close: () -> Void
    let forget: () -> Void
    @ViewBuilder var content: (AiStatus) -> Content
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SheetScaffold(title: title, size: size, unsaved: .when(changed: typed, saving: model.busy), onClose: close) {
            if model.missing {
                Notice("\(AIWords.notHere) \(AIWords.ask)", icon: "checkmark.shield")
            } else if let status = model.status {
                if status.byok { content(status) } else { Notice("\(AIWords.notHere) \(instead(status))", icon: "checkmark.shield") }
            } else {
                Loading(error: model.loadError, what: "your AI settings") { Task { await model.load(dashboard) } }
            }
            if let note = model.note {
                if note.ok {
                    Text(note.text).font(.app(.small)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("aiFeedback")
                } else {
                    Problem(note.text).accessibilityIdentifier("aiFeedback")
                }
            }
        } footer: {
            let save = model.status?.byok == true ? action : nil
            // One above the other at the accessibility text sizes, so neither is squeezed.
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                Button(save == nil ? "Done" : "Close", action: close).buttonStyle(.btn)
                if let save {
                    Button(save.title, action: save.run).buttonStyle(.btnPrimary).disabled(!save.enabled)
                        .accessibilityIdentifier("aiSave")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .task {
            guard dashboard.phase == .ready else { return forget() }
            await model.load(dashboard)
        }
        .onChange(of: dashboard.phase) { _, phase in if phase != .ready { forget() } }
        .onChange(of: model.note) { _, note in if let note, note.ok { AccessibilityNotification.Announcement(note.text).post() } }
    }
}

/// One provider's key: the one that's stored, or the field to paste one into (KeyPart).
struct AIKeyPart: View {
    let provider: AIProvider
    let model: AIKeysModel
    @Binding var key: String
    @Binding var replacing: Bool
    /// What removing it does.
    let removing: String
    let save: () -> Void
    /// It's gone: nothing typed for it stays.
    let removed: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @State private var asking = false
    @FocusState private var focused: Bool

    var body: some View {
        if let info = model.status?.key(provider.rawValue), !replacing {
            let problem = AIWords.problem(info.lastError)
            VStack(alignment: .leading, spacing: 0) {
                PanelRow("Your key ending \(info.last4)", note: problem == nil ? AIWords.added(info) : nil) {
                    HStack(spacing: 8) {
                        Button("Replace") {
                            replacing = true
                            // The field appears, focused, as the web's autoFocus does.
                            Task { @MainActor in focused = true }
                        }
                        .buttonStyle(.btn(small: true))
                        .accessibilityLabel("Replace your \(provider.label) key")
                        .accessibilityIdentifier("aiReplace")
                        Button("Remove") { asking = true }
                            .buttonStyle(.btnDanger(small: true))
                            .accessibilityLabel("Remove your \(provider.label) key")
                            .accessibilityIdentifier("aiRemove")
                    }
                    .disabled(model.busy)
                }
                Problem(problem)
            }
            .alert("Remove your \(provider.label) key?", isPresented: $asking) {
                Button("Cancel", role: .cancel) {}
                Button("Remove key", role: .destructive) {
                    Task { if await model.run(dashboard, done: "Your \(provider.label) key is removed.", { try await $0.removeAIKey(provider) }) { removed() } }
                }
            } message: {
                Text(removing)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                AIField(label: "Your \(provider.label) API key") {
                    // Never suggested by, or saved to, a password manager or the Keychain, and hidden where the system
                    // hides private things.
                    SecureField("", text: $key, prompt: Text("Paste your key").foregroundStyle(Palette.muted))
                        .textContentType(nil)
                        .submitLabel(.go)
                        .privacySensitive()
                        .focused($focused)
                        .onSubmit(save)
                        .accessibilityIdentifier("aiKey")
                }
                if replacing {
                    Button("Keep the key you have") {
                        key = ""
                        replacing = false
                        model.note = nil
                    }
                    .buttonStyle(.btnPlain(small: true))
                }
            }
            .disabled(model.busy)
        }
    }
}

/// A field with its name above it, for something copied from a provider: no capitals, spelling or correction.
struct AIField<Field: View>: View {
    let label: String
    @ViewBuilder var field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.app(.small, weight: .medium)).accessibilityHidden(true)
            field
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .inputBox()
                .accessibilityLabel(label)
        }
    }
}
