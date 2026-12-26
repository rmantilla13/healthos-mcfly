import SwiftUI

// The pieces every page is built from (the web's src/ui/ui.tsx). DESIGN.md says when to use which.

/// A titled block of a page. `note` is a short line under the title; `action` sits at the far end.
struct Panel<Action: View, Content: View>: View {
    var title: String?
    var note: String?
    /// The title opens more about it: a small chevron after it says so.
    var onOpen: (() -> Void)?
    /// Inside another panel: no surface of its own.
    var bare = false
    @ViewBuilder var action: Action
    @ViewBuilder var content: Content

    init(_ title: String? = nil, note: String? = nil, onOpen: (() -> Void)? = nil, bare: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder action: () -> Action) {
        self.bare = bare
        self.title = title
        self.note = note
        self.onOpen = onOpen
        self.action = action()
        self.content = content()
    }

    var body: some View {
        if bare { block } else { block.card() }
    }

    private var block: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let onOpen {
                            Button(action: onOpen) {
                                HStack(spacing: 4) {
                                    Text(title).multilineTextAlignment(.leading)
                                    Chevron()
                                }
                                .contentShape(Rectangle().inset(by: -10))
                            }
                            .buttonStyle(.plain)
                            .font(.app(.title))
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        } else {
                            PanelTitle(title)
                        }
                        if let note { Text(note).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                    action
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Panel where Action == EmptyView {
    init(_ title: String? = nil, note: String? = nil, onOpen: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, note: note, onOpen: onOpen, content: content) { EmptyView() }
    }
}

/// A panel's title (h2).
struct PanelTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.app(.title))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// What opens something ends in this.
struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }
}

/// The hairline between rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.line).frame(height: 1).accessibilityHidden(true) }
}

extension View {
    /// Fades while newer numbers are on their way (.is-refreshing).
    func refreshing(_ on: Bool) -> some View { opacity(on ? 0.6 : 1).animation(.easeOut(duration: 0.2).delay(on ? 0.15 : 0), value: on) }
}

/// One line of a list: a name with a note under it, and what's at its far end. With `open` the whole row opens
/// something and shows a chevron. Put a Hairline between two.
struct PanelRow<End: View>: View {
    var icon: String?
    let title: String
    var note: String?
    var open: (() -> Void)?
    @ViewBuilder var end: End

    init(_ title: String, note: String? = nil, icon: String? = nil, open: (() -> Void)? = nil, @ViewBuilder end: () -> End) {
        self.title = title
        self.note = note
        self.icon = icon
        self.open = open
        self.end = end()
    }

    var body: some View {
        if let open {
            Button(action: open) { line }.buttonStyle(RowPress())
        } else {
            line
        }
    }

    private var line: some View {
        HStack(spacing: 12) {
            if let icon { RowIcon(systemName: icon, color: Palette.muted) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    words
                    Spacer(minLength: 0)
                    end.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    words
                    end
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if open != nil { Chevron() }
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let note { Text(note).font(.app(.small)).foregroundStyle(Palette.muted) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension PanelRow where End == EmptyView {
    init(_ title: String, note: String? = nil, icon: String? = nil, open: (() -> Void)? = nil) {
        self.init(title, note: note, icon: icon, open: open) { EmptyView() }
    }
}

/// A row under a finger.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background { if configuration.isPressed { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Palette.hover).padding(.horizontal, -8) } }
    }
}

/// A message in the page: `tone` colours it, and the words always say what the colour means.
struct Notice<Action: View>: View {
    let text: Text
    var tone: Tone?
    var icon: String?
    @ViewBuilder var action: Action

    init(_ text: String, tone: Tone? = nil, icon: String? = nil, @ViewBuilder action: () -> Action) {
        self.init(Text(verbatim: text), tone: tone, icon: icon, action: action)
    }

    /// With links in its words, say.
    init(_ text: Text, tone: Tone? = nil, icon: String? = nil, @ViewBuilder action: () -> Action) {
        self.text = text
        self.tone = tone
        self.icon = icon
        self.action = action()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)).accessibilityHidden(true) }
            ViewThatFits(in: .horizontal) {
                if Action.self != EmptyView.self {
                    HStack(spacing: 12) {
                        text.fixedSize()
                        Spacer(minLength: 0)
                        action
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    text.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    action
                }
            }
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone?.ground ?? Palette.hover, in: shape)
        .overlay { if tone == nil || tone == .quiet { shape.strokeBorder(Palette.line) } }
    }
}

extension Notice where Action == EmptyView {
    init(_ text: String, tone: Tone? = nil, icon: String? = nil) { self.init(text, tone: tone, icon: icon) { EmptyView() } }
}

/// Nothing here yet: what will show, and the way to get it.
struct Empty<Action: View>: View {
    let title: String
    var text: String?
    @ViewBuilder var action: Action

    init(_ title: String, _ text: String? = nil, @ViewBuilder action: () -> Action) {
        self.title = title
        self.text = text
        self.action = action()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
            action
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Empty where Action == EmptyView {
    init(_ title: String, _ text: String? = nil) { self.init(title, text) { EmptyView() } }
}

/// While something loads, or when it couldn't. Every page uses this one line for both.
struct Loading: View {
    var error: String?
    var what = "this"
    var retry: (() -> Void)?

    var body: some View {
        if let error {
            Notice("Couldn't load \(what). \(error)", tone: .error, icon: "exclamationmark.circle") {
                if let retry { Button("Try again", action: retry).buttonStyle(.btn(small: true)) }
            }
        } else {
            Text("Loading…").font(.app(.text)).foregroundStyle(Palette.muted)
        }
    }
}

/// What went wrong with the thing just above it. Nothing when nothing did.
struct Problem: View {
    let text: String?
    init(_ text: String?) { self.text = text }

    var body: some View {
        if let text {
            Text(text).font(.app(.small)).foregroundStyle(Palette.error).fixedSize(horizontal: false, vertical: true)
                // VoiceOver says it when it appears, as the web's role="alert".
                .onAppear { AccessibilityNotification.Announcement(text).post() }
                .onChange(of: text) { _, new in AccessibilityNotification.Announcement(new).post() }
        }
    }
}

/// Numbers with their names (.stats): as many to a row as fit.
struct Stats: View {
    struct Item: Identifiable {
        let name: String
        let value: String
        var unit = ""
        var note: String?
        /// Where it sits against the usual, said when that's outside it.
        var at: Against?
        /// Its colour in the chart beside it.
        var color: Color?
        /// It opens more about it: its name ends in a chevron.
        var open: (() -> Void)?
        var id: String { name }
    }

    let items: [Item]
    var minimum: CGFloat = 118
    @ScaledMetric(relativeTo: .title2) private var scale: CGFloat = 1

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum * scale), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 16) {
            ForEach(items) { item in
                if let open = item.open {
                    Button(action: open) { figure(item) }.buttonStyle(RowPress())
                } else {
                    figure(item)
                }
            }
        }
    }

    private func figure(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let color = item.color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
                Text(item.name).font(.app(.small)).foregroundStyle(Palette.muted)
                if item.open != nil { Chevron() }
            }
            BigValue(value: item.value, unit: item.unit)
            if let note = item.note { Text(note).font(.app(.small)).foregroundStyle(Palette.muted) }
            UsualChip(at: item.at)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// How far along something is (progress).
struct Bar: View {
    /// From 0 to 1.
    let share: Double
    var color = Palette.accent

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.line)
                .overlay(alignment: .leading) { Capsule().fill(color).frame(width: geo.size.width * min(1, max(0, share))) }
                .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
