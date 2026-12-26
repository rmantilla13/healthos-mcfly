import SwiftUI

/// A new check-in: the five optional moods, the words, and Save check-in. The draft is the model's, in memory only.
struct JournalComposer: View {
    let model: JournalModel
    var focused: FocusState<Bool>.Binding

    var body: some View {
        Panel(JournalWords.title) {
            Text(JournalWords.sub).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            JournalFields(text: Binding(get: { model.text }, set: { model.setText($0) }), mood: Binding(get: { model.mood }, set: { model.setMood($0) }),
                          moods: JournalWords.moods, box: JournalWords.box, id: "journal", focused: focused)
            WrapLayout(spacing: 12, lineSpacing: 8) {
                Button(model.saving ? JournalWords.saving : JournalWords.save) {
                    Task { if await model.save() { focused.wrappedValue = true } }
                }
                .buttonStyle(.btnPrimary)
                .disabled(!model.canSave)
                // ⌘↩ saves, as on the web; Return alone is a new line.
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("journal.save")
                if model.saved {
                    Text(JournalWords.saved).foregroundStyle(Palette.muted).frame(minHeight: 44)
                        .accessibilityIdentifier("journal.saved")
                        .onAppear { AccessibilityNotification.Announcement(JournalWords.saved).post() }
                }
            }
            Problem(model.saveError)
        }
        .font(.app(.text))
    }
}

/// A mood, if they like, and the words: for a new check-in and for changing one. `moods` and `box` name the two for
/// VoiceOver.
struct JournalFields: View {
    @Binding var text: String
    @Binding var mood: Mood?
    let moods: String
    let box: String
    let id: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        // Pressing the chosen one again takes it back.
        Segmented(moods, value: Binding(get: { mood }, set: { mood = $0 == mood ? nil : $0 }), options: Mood.allCases.map { .init(value: $0, label: $0.label) })
        TextField("", text: $text, prompt: Text(JournalWords.placeholder).foregroundStyle(Palette.muted), axis: .vertical)
            .lineLimit(5...14)
            .focused(focused)
            .inputBox()
            .accessibilityLabel(box)
            .accessibilityIdentifier("\(id).box")
        if let left = JournalText.left(text) {
            Text(left).font(.app(.small)).foregroundStyle(Palette.muted)
                .onAppear { AccessibilityNotification.Announcement(left).post() }
        }
    }
}

/// One check-in, to change or delete.
struct JournalEditSheet: View {
    let entry: JournalEntry
    let when: String
    let model: JournalModel
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var mood: Mood?
    @State private var saving = false
    @State private var error: String?
    @State private var deleting = false
    @FocusState private var focused: Bool

    init(entry: JournalEntry, when: String, model: JournalModel) {
        (self.entry, self.when, self.model) = (entry, when, model)
        _text = State(initialValue: entry.text)
        _mood = State(initialValue: entry.mood)
    }

    private var changed: Bool { text != entry.text || mood != entry.mood }

    var body: some View {
        SheetScaffold(title: JournalWords.editTitle(when), unsaved: .when(changed: changed, saving: saving)) {
            JournalFields(text: Binding(get: { text }, set: { text = JournalText.clamp($0) }), mood: $mood,
                          moods: JournalWords.moodFor(when), box: JournalWords.boxFor(when), id: "journal.edit", focused: $focused)
            Problem(error)
        } footer: {
            Button(JournalWords.delete) { deleting = true }
                .buttonStyle(.btnDanger)
                .disabled(saving)
                .accessibilityIdentifier("journal.edit.delete")
                .confirmationDialog(JournalWords.deleteAsk(when), isPresented: $deleting, titleVisibility: .visible) {
                    Button(JournalWords.delete, role: .destructive) { run { try await model.delete(entry) } }
                } message: {
                    Text(JournalWords.noUndo)
                }
            Button(saving ? JournalWords.saving : JournalWords.saveChanges) {
                guard !JournalModel.trimmed(text).isEmpty else { return error = JournalWords.writeAFew }
                run { try await model.change(entry, text: text, mood: mood) }
            }
            .buttonStyle(.btnPrimary)
            .disabled(saving || !changed)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("journal.edit.save")
        }
        .keyboardDismissal()
    }

    private func run(_ request: @escaping () async throws -> Void) {
        guard !saving else { return }
        (saving, error) = (true, nil)
        Task {
            defer { saving = false }
            do {
                try await request()
                dismiss()
            } catch {
                if !APIClient.isCancellation(error) { self.error = JournalModel.message(error) }
            }
        }
    }
}
