import SwiftUI

// What Profile's forms and switches save with, and the pieces they're drawn from (useSettings, Save, Said and Field in
// src/pages/Profile.tsx and src/ui/ui.tsx).

/// One panel's way to change the settings (useSettings): a choice shows at once, goes to the server in the order it was
/// made, and goes back if it couldn't be saved.
@MainActor
@Observable
final class ProfileSaver {
    /// What was changed and isn't in the stored settings yet, by the server's names. NSNull for a setting cleared.
    private(set) var mine: [String: Any] = [:]
    private(set) var error: String?
    private var saving = 0
    private var last: Task<Bool, Never>?
    var busy: Bool { saving > 0 }

    /// A setting as it's shown: as it was just changed, else as it's stored.
    func shown<T>(_ key: String, _ stored: T?) -> T? { mine[key].map { $0 as? T } ?? stored }

    /// Saves `fields`; whether they were kept. `send` is the request; tests pass their own.
    func put(_ fields: [String: Any], _ dashboard: Dashboard, send: (@MainActor ([String: Any]) async throws -> ServerStatus)? = nil) async -> Bool {
        saving += 1
        error = nil
        mine.merge(fields) { $1 }
        let before = last
        let task = Task { () -> Bool in
            _ = await before?.value
            do {
                try await dashboard.save(settings: fields, send: send)
                return true
            } catch {
                // Signed out meanwhile, or someone else is here: nothing to say to them.
                if !APIClient.isCancellation(error), dashboard.phase == .ready { self.error = error.localizedDescription }
                return false
            }
        }
        last = task
        let kept = await task.value
        saving -= 1
        if !kept || saving == 0 { mine = [:] }
        // What the pages show may follow from it, so they're read again (the web's notifyDataChanged).
        if kept { Task { await dashboard.load() } }
        return kept
    }
}

/// Everything typed or chosen on Profile that isn't saved, and what its panels are doing. It belongs to the page, above
/// the open iPhone Duo's panes, so a fold never loses it; a new one starts when someone else is here.
@MainActor
@Observable
final class ProfileDraft {
    let figure = ProfileSaver(), about = ProfileSaver(), units = ProfileSaver(), goal = ProfileSaver(), cycle = ProfileSaver()
    let nutrition = ProfileSaver(), targets = ProfileSaver(), family = ProfileSaver(), comparison = ProfileSaver()

    /// About you's fields as typed, by the settings' names; one that isn't here shows what's stored.
    var aboutTyped: [String: String] = [:]
    var aboutDone = ""
    var goalTyped: String?
    var goalDone = ""
    var targetsTyped: [String: String] = [:]
    var targetsDone = ""
    /// Nutrition is switched on, but it isn't until they've chosen how much to see.
    var choosing = false
    /// The page whose parts What shows lists.
    var page = CardPage.home
    var partsError: String?

    let peers = PeerReader()
    /// The setting and load the comparison was last read for (`AgeGroupPanel.readKey`), so a fold doesn't read it again.
    var peersReadFor: String?

    let password = ProfilePasswordDraft()
    /// Which kind of data they're asked about before it's deleted.
    var asking: ProfileDeletion?
    var deleting = false
    var deleteDone = ""
    var deleteError: String?

    /// The photo panel's own state, once there's someone to do it for.
    var photo: PhotoAsIsModel?
    var choosingPhoto = false
    var askingRemove = false
    let portraits = PortraitStudioModel()

    init() {}
}

enum ProfileNumber {
    /// A whole number, with or without a mark at its thousands (`whole` in Profile.tsx). nil for the rest, so "12.5" is
    /// asked about, not read as 125.
    static func whole(_ text: String) -> Int? {
        let marks = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"[.,\s](?=\d{3}(?!\d))"#, with: "", options: .regularExpression)
        guard let n = Double(marks), n == n.rounded(), abs(n) < 1e15 else { return nil }
        return Int(n)
    }

    /// "whole number between 500 and 100,000".
    static func between(_ range: ClosedRange<Int>) -> String { "whole number between \(Fmt.number(Double(range.lowerBound))) and \(Fmt.number(Double(range.upperBound)))" }
}

// MARK: Pieces

/// A heading inside a panel (h3).
struct PanelHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// A label over one control, with its hint or what's wrong with it underneath (Field).
struct ProfileField<Control: View>: View {
    let label: String
    var hint: String?
    var error: String?
    /// A number field with the keyboard up: its Done goes beside it, with its own words for VoiceOver.
    var focused = false
    @ViewBuilder var control: Control

    init(_ label: String, hint: String? = nil, error: String? = nil, focused: Bool = false, @ViewBuilder control: () -> Control) {
        self.label = label
        self.hint = hint
        self.error = error
        self.focused = focused
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            control
                .accessibilityLabel(label)
                .accessibilityHint(error ?? hint ?? "")
                .duoFieldDone(focused)
            if let error { Problem(error) } else if let hint { ProfileFine(hint).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of a short list, in a field's box (select): the system's menu opens from it. `value` is "" until one is chosen.
struct ProfilePick: View {
    let label: String
    @Binding var value: String
    let options: [(value: String, label: String)]

    var body: some View {
        let chosen = options.first { $0.value == value }?.label ?? "Choose one"
        Menu {
            Picker(label, selection: $value) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
        } label: {
            HStack(spacing: 8) {
                Text(chosen).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .inputBox()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(chosen)
    }
}

/// The end of a form (Save): its button, and how the last save went.
struct ProfileSave: View {
    var label = "Save changes"
    let ready: Bool
    let busy: Bool
    let done: String
    let error: String?
    let id: String
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(busy ? "Saving…" : label, action: save)
                .buttonStyle(.btn)
                .disabled(busy || !ready)
                .accessibilityIdentifier(id)
            ProfileSaid(done)
            Problem(error)
        }
    }
}

/// What was just done, read out as it appears (Said). It takes no room before that.
struct ProfileSaid: View {
    let text: String
    let quiet: Bool
    init(_ text: String, quiet: Bool = false) {
        self.text = text
        self.quiet = quiet
    }

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.app(.small))
                .foregroundStyle(quiet ? Palette.muted : Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: text, initial: true) { _, now in AccessibilityNotification.Announcement(now).post() }
        }
    }
}

/// A setting with a switch (SwitchRow in src/ui/ui.tsx): its name and a quiet line under it on the left, the switch at
/// the right. `strong` comes first in the line, in ink: why it can't be turned on.
struct ProfileSwitch: View {
    let title: String
    var strong: String?
    var text: String?
    @Binding var isOn: Bool

    init(_ title: String, strong: String? = nil, text: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.strong = strong
        self.text = text
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.text)).foregroundStyle(Palette.ink)
                if strong != nil || text != nil {
                    (Text(strong.map { "\($0) " } ?? "").foregroundStyle(Palette.ink).fontWeight(.medium) + Text(text ?? "").foregroundStyle(Palette.muted))
                        .font(.app(.small))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.appSwitch)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
    }
}

/// A quiet small line (.small.quiet).
struct ProfileFine: View {
    let text: AttributedString
    init(_ text: String) { self.text = AttributedString(text) }
    /// With links to the app's own pages, as Markdown: "[Journal](healthos://journal)".
    init(markdown: String) {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = .single
            text[run.range].foregroundColor = Palette.accent
        }
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
