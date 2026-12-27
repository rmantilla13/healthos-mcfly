import SwiftUI

// Ask McFly as a page (src/pages/McFly.tsx), under More: questions to start with or the conversation, the turning mark
// while McFly works, and the box to ask in pinned at the bottom with the questions left today, whose key answers and
// New chat under it. Where McFly can't answer here, a panel says why. The conversation is McFlyChat's
// (Dashboard.mcfly), in memory only.
//
// On the open iPhone Duo in landscape (duo/decisions.md Q5) the page is two screens, one each side of the fold: the
// conversation on the leading side with its box pinned under it, and what the conversation showed (McFly's charts, or
// the questions to start with) on the trailing side, scrolling on its own. Everywhere else it's one column.

/// More → Ask McFly. Signed out it asks for sign-in (PhaseGate), never showing a conversation.
struct McFlyPage: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate {
            if dashboard.phase == .ready {
                McFlyScreen(chat: dashboard.mcfly)
            } else {
                Loading(error: { if case .unavailable(let message) = dashboard.phase { message } else { nil } }(), what: "Ask McFly") { Task { await dashboard.load() } }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Palette.page)
            }
        }
    }
}

private let threadSpace = "mcfly-thread"

/// The page while signed in. Its loaders, its sheet and the announcement of each answer sit here, above the Duo's page
/// block, so a fold or a turn, which lays the page out again, never reads anything again or closes the sheet (P4, P14).
struct McFlyScreen: View {
    let chat: McFlyChat
    @Environment(Dashboard.self) private var dashboard
    @State private var readings: Trends?
    @State private var chatbot = false

    var body: some View {
        DuoPage { _ in
            McFlyLayout(chat: chat, starters: Self.starters(readings)) { chatbot = true }
        }
        .background(Palette.page)
        .sheet(isPresented: $chatbot, onDismiss: {
            Task {
                await chat.refreshStatus()
                await dashboard.loadAI(force: true)
            }
        }) {
            ChatbotSheet { chatbot = false }
        }
        .task {
            chat.attach(to: dashboard)
            await chat.refreshStatus()
            await dashboard.loadAI()
        }
        .task(id: dashboard.generation) {
            readings = (try? await dashboard.trends(["sleep_hours", "resting_hr", "hrv_rmssd", "hrv_sdnn", "steps", "active_energy"], days: 30)) ?? readings
        }
        .onChange(of: chat.streaming) { was, now in
            // The answer is in: VoiceOver reads it.
            guard was, !now, let last = chat.messages.last, last.role == .assistant else { return }
            let words = last.error ?? last.content.trimmingCharacters(in: .whitespacesAndNewlines)
            AccessibilityNotification.Announcement(words.isEmpty ? last.note ?? "McFly has answered." : words).post()
        }
    }

    /// All of them until it's known what readings there are.
    static func starters(_ readings: Trends?) -> [String] {
        McFlyWords.starters.filter { s in readings == nil || s.about.contains { readings?[$0]?.isEmpty == false } }.map(\.ask)
    }

    /// One character was typed and it was a line break: Return. (A vertical text field takes Return as a new line.)
    static func returnPressed(old: String, new: String) -> Bool {
        guard new.count == old.count + 1 else { return false }
        let at = zip(old, new).prefix { $0 == $1 }.count
        let i = new.index(new.startIndex, offsetBy: at)
        return new[i] == "\n" && new[new.index(after: i)...] == old[old.index(old.startIndex, offsetBy: at)...]
    }
}

/// The page inside the Duo's page block, where the fold and the margins are known (blocks.md: read them inside the
/// block). The conversation is always its first view, with the same modifiers, so a fold or a turn only changes its
/// width and margins and never makes it again: what's typed, the focus and the keyboard, the follow and the scroll all
/// stay. When the page splits on a vertical fold, the conversation keeps to the leading side, and what it showed
/// scrolls on the trailing side. The two sides are DuoPanes' own (`DuoPanes.paneSpans`: 20–463 | 488–867 at 847 pt with
/// the bar trailing), drawn here because DuoPanes scrolls each pane itself and has no place for a composer pinned under
/// a pane that scrolls on its own. Nothing shows beside a conversation McFly can't have here.
private struct McFlyLayout: View {
    let chat: McFlyChat
    /// The questions to start with this person has readings for.
    let starters: [String]
    let chooseAI: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.duoFold) private var fold
    @Environment(\.duoMargins) private var margins
    @Environment(\.duoBand) private var band
    @Environment(\.duoContentWidth) private var contentWidth
    @State private var follow = McFlyFollow()
    @FocusState private var focused: Bool

    var body: some View {
        let spans = fold.span.map { DuoPanes<EmptyView, EmptyView, EmptyView>.paneSpans(margins: margins, fold: $0) }
        let beside = spans != nil && chat.status != nil && chat.status?.unavailable == nil
        HStack(alignment: .top, spacing: 0) {
            McFlyConversation(chat: chat, starters: starters, follow: follow, focused: $focused, beside: beside, ask: ask, chooseAI: chooseAI)
                // The leading side keeps the fold's clearance on its trailing edge, as a pane does.
                .environment(\.duoMargins, spans == nil ? margins : DuoMargins(leading: margins.leading, trailing: DuoFold.clearance))
                .environment(\.duoBand, spans == nil ? band : .compact)
                .environment(\.duoFold, .none)
                .frame(width: spans?.primaryWidth)
            if let spans, beside {
                Color.clear
                    .frame(width: spans.gap)
                    .accessibilityHidden(true)
                McFlyShown(chat: chat, starters: starters, ask: ask)
                    .environment(\.duoMargins, DuoMargins(leading: DuoFold.clearance, trailing: margins.trailing))
                    .environment(\.duoBand, .compact)
                    .environment(\.duoFold, .none)
                    // Two columns as in one of DuoPanes' panes: DuoGrid(paneColumns:) reads these.
                    .environment(\.duoInPane, true)
                    .environment(\.duoContentWidth, trailingWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // On its own (nothing beside it), the leading side stays at the leading edge rather than centred on the fold.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The trailing side's content: from half the gap after the fold to the page's trailing margin.
    private var trailingWidth: CGFloat? {
        guard let width = contentWidth, let sides = fold.sides(width: width, spacing: 0) else { return nil }
        return sides.trailing.upperBound - sides.trailing.lowerBound
    }

    /// A typed question or a suggestion: the box empties either way, as the web's ask() does.
    private func ask(_ q: String) {
        guard !chat.streaming, chat.status?.questionsLeft != 0 else { return }
        chat.draft = ""
        // On a phone, the keyboard steps aside while the answer comes in.
        focused = false
        follow.sent()
        chat.attach(to: dashboard)
        chat.send(q)
    }
}

/// The conversation, and the box to ask in pinned under it; or, where McFly can't answer here, why not. On every iPhone
/// it's the whole page. Beside what it showed (`beside`, the open Duo in landscape), its answers' charts are on the
/// other side, so the thread names each one where it was.
private struct McFlyConversation: View {
    @Bindable var chat: McFlyChat
    let starters: [String]
    let follow: McFlyFollow
    let focused: FocusState<Bool>.Binding
    let beside: Bool
    let ask: (String) -> Void
    let chooseAI: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewport = CGSize.zero

    /// At the accessibility text sizes only the box is pinned, so the thread keeps its room.
    private var bigText: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let status = chat.status, status.unavailable == nil {
                thread(status)
                VStack(alignment: .leading, spacing: 4) {
                    askBox
                    if !bigText { line(status) }
                }
                .duoPagePadding()
                .padding(.vertical, 8)
            } else {
                DuoScroll {
                    Group {
                        if let why = chat.status?.unavailable {
                            unavailable(why)
                        } else {
                            Loading(error: chat.statusError, what: "Ask McFly") { Task { await chat.refreshStatus() } }
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(threadSpace))
    }

    private func unavailable(_ why: McFlyUnavailable) -> some View {
        let byok = dashboard.availability.byok == true
        return Panel(McFlyWords.title(why)) {
            Text(McFlyWords.text(why, admin: dashboard.status?.user?.role == "admin", byok: byok))
                .font(.app(.text))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if byok {
                Button(McFlyWords.connect, action: chooseAI)
                    .buttonStyle(.btnPrimary)
                    .accessibilityIdentifier("mcflyConnectKey")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mcflyUnavailable")
    }

    // MARK: Thread

    private func thread(_ status: McFlyStatus) -> some View {
        ScrollViewReader { proxy in
            DuoScroll {
                LazyVStack(alignment: .leading, spacing: 24) {
                    // Beside the conversation, the questions to start with are on the other side.
                    if chat.messages.isEmpty, !beside, status.questionsLeft != 0 { McFlyStarters(asks: starters, ask: ask) }
                    ForEach(chat.messages) { m in
                        Group {
                            if m.role == .user { McFlyQuestion(text: m.content) } else { McFlyReply(message: m, beside: beside) }
                        }
                        .id(m.id)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(McFlyWords.reads(food: dashboard.nutritionOn, cycle: dashboard.cycleTrackingOn))
                            .font(.app(.small))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        if bigText { line(status) }
                    }
                    .id("end")
                }
                .padding(.vertical, 16)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(threadSpace)) } action: { [follow] frame in
                    follow.contentMoved(top: frame.minY, bottom: frame.maxY)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(threadSpace)) } action: { [follow] frame in
                // A new width (a fold, a turn) flows the words again: that's not the reader scrolling.
                if McFlyFollow.reflows(from: viewport, to: frame.size) { follow.resized() }
                viewport = frame.size
                follow.viewportBottom = frame.maxY
            }
            .environment(\.mcflyChartTouched, { [follow] in follow.chartTouched() })
            // Opening on a conversation: its newest words.
            .onAppear {
                guard !chat.messages.isEmpty else { return }
                Task { @MainActor in proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: chat.messages.last) { _, _ in
                // Only while the reader is at the bottom: an earlier paragraph or chart stays put to be read.
                guard follow.following, !chat.messages.isEmpty else { return }
                if reduceMotion {
                    proxy.scrollTo("end", anchor: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            // Wider or narrower (the open Duo, a fold), the words flow again: a reader at the newest words stays there.
            .onChange(of: viewport.width) { old, _ in
                guard old > 0, follow.following, !chat.messages.isEmpty else { return }
                Task { @MainActor in proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    // MARK: The box

    private var left: Int? { chat.status?.questionsLeft }
    private var canSend: Bool { !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !chat.streaming && left != 0 }

    private var askBox: some View {
        // At the accessibility text sizes the button goes under the box, so neither is squeezed.
        let row = bigText ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
        return row {
            TextField("", text: $chat.draft, prompt: Text(McFlyWords.placeholder(chat.status)).foregroundStyle(Palette.muted), axis: .vertical)
                .lineLimit(bigText ? 1...3 : 2...8)
                .focused(focused)
                .submitLabel(.send)
                .onSubmit(send)
                .disabled(left == 0)
                .onChange(of: chat.draft) { old, value in
                    // Return sends, as the web's Enter does; the field keeps lines pasted into it.
                    if focused.wrappedValue, McFlyScreen.returnPressed(old: old, new: value) {
                        chat.draft = old
                        send()
                    } else if value.count > 4000 {
                        chat.draft = String(value.prefix(4000))
                    }
                }
                .inputBox()
                .accessibilityLabel("Your question")
                .accessibilityIdentifier("mcflyQuestion")
            if chat.streaming {
                Button("Stop") { chat.stop() }
                    .buttonStyle(.btn)
                    .accessibilityHint("Stops McFly's answer")
                    .accessibilityIdentifier("mcflyStop")
            } else {
                Button("Ask", action: send)
                    .buttonStyle(.btnPrimary)
                    .disabled(!canSend)
                    .accessibilityIdentifier("mcflyAsk")
            }
        }
    }

    private func line(_ status: McFlyStatus) -> some View {
        WrapLayout(spacing: 4, lineSpacing: 0) {
            Text(McFlyWords.leftLine(status))
                .font(.app(.small))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mcflyLeft")
            if status.own || dashboard.availability.byok == true {
                Button(status.own ? "Change AI" : "Use your own key", action: chooseAI).buttonStyle(.btnPlain(small: true))
            }
            if !chat.messages.isEmpty {
                Button {
                    chat.newChat()
                    focused.wrappedValue = true
                } label: {
                    Label("New chat", systemImage: "plus")
                }
                .buttonStyle(.btnPlain(small: true))
                .disabled(chat.streaming)
                .accessibilityIdentifier("mcflyNewChat")
            }
        }
    }

    private func send() {
        guard canSend else { return }
        ask(chat.draft)
    }
}

/// Questions to start with, or, with no readings to ask about, how to get some.
private struct McFlyStarters: View {
    let asks: [String]
    let ask: (String) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if asks.isEmpty {
            Panel("No sleep, heart or activity readings yet") {
                Text("McFly answers from your own data. Connect a watch, WHOOP or another source to ask about it.")
                    .font(.app(.text))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Connect a device") { dashboard.open(.integrations) }.buttonStyle(.btn)
            }
        } else {
            Panel(McFlyWords.tryThese) {
                VStack(spacing: 0) {
                    ForEach(asks, id: \.self) { q in
                        if q != asks.first { Hairline() }
                        PanelRow(q, open: { ask(q) })
                    }
                }
            }
        }
    }
}

// MARK: - Beside the conversation

/// What the conversation showed, on the trailing side of the open iPhone Duo (decisions.md Q5): McFly's charts, the
/// newest answer's first, each answer's under the question it answered, two to a row where they're small and across
/// both columns where they need the width (`McFlyVisual.wide`). Before anything's asked, the questions to start with;
/// after that, nothing until the first chart. A finger on a chart here never stops the conversation following new words.
private struct McFlyShown: View {
    let chat: McFlyChat
    let starters: [String]
    let ask: (String) -> Void

    var body: some View {
        DuoScroll {
            VStack(alignment: .leading, spacing: 24) {
                if chat.messages.isEmpty, chat.status?.questionsLeft != 0 { McFlyStarters(asks: starters, ask: ask) }
                ForEach(McFlyShownAnswer.all(chat.messages)) { answer in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(answer.question)
                            .font(.app(.small, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                        DuoGrid(Array(answer.visuals.enumerated()), id: \.offset, paneColumns: 2) { item in
                            // Each panel at its own height for its column's width, not the row's.
                            if item.element.wide {
                                McFlyVisualView(visual: item.element).fixedSize(horizontal: false, vertical: true).duoSpans()
                            } else {
                                McFlyVisualView(visual: item.element).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .accessibilityIdentifier("mcflyShown")
    }
}

/// One answer's charts, for the trailing side: the question it answered, and its charts in the order they came.
struct McFlyShownAnswer: Identifiable, Equatable {
    let id: UUID
    let question: String
    let visuals: [McFlyVisual]

    /// Every answer with a chart, the newest first, so what McFly just drew is at the top.
    static func all(_ messages: [McFlyMessage]) -> [McFlyShownAnswer] {
        let found = messages.indices.compactMap { i -> McFlyShownAnswer? in
            let m = messages[i]
            guard m.role == .assistant else { return nil }
            let visuals = m.parts.compactMap { part -> McFlyVisual? in
                if case .visual(let v) = part { v } else { nil }
            }
            guard !visuals.isEmpty else { return nil }
            let question = i > 0 && messages[i - 1].role == .user ? messages[i - 1].content : ""
            return McFlyShownAnswer(id: m.id, question: question, visuals: visuals)
        }
        return Array(found.reversed())
    }
}

// MARK: - Messages

/// Your question, on the right (.mcfly-q).
private struct McFlyQuestion: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.app(.text))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .panelSurface()
            .padding(.leading, 48)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You asked: \(text)")
    }
}

/// McFly's answer, plain (.mcfly-a): its words and charts in the order they came, the turning mark while it works, why
/// it ended early or what went wrong, and, once it's done, what it read.
private struct McFlyReply: View {
    let message: McFlyMessage
    /// Its charts are beside the conversation (the open Duo in landscape): each is named where it was.
    let beside: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // An answer from before charts has only its words.
            let parts = message.parts.isEmpty && !message.content.isEmpty ? [.text(message.content)] : message.parts
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .text(let t): McFlyAnswer(text: t)
                case .visual(let v):
                    if beside {
                        Label("\(v.title), beside the conversation", systemImage: "chart.bar.xaxis")
                            .font(.app(.small))
                            .foregroundStyle(Palette.muted)
                            .inset()
                    } else {
                        McFlyVisualView(visual: v)
                    }
                }
            }
            if message.pending {
                HStack(spacing: 10) {
                    BrandMark(busy: true).frame(width: 22, height: 22)
                    Text(message.working).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if let note = message.note { Text(note).font(.app(.text)).foregroundStyle(Palette.muted) }
            if let error = message.error { Notice(error, tone: .error, icon: "exclamationmark.circle") }
            if !message.pending, !message.steps.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(message.steps.enumerated()), id: \.offset) { _, step in Text(step).fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(McFlyWords.steps).frame(minHeight: 44)
                }
                .font(.app(.small))
                .foregroundStyle(Palette.muted)
                .tint(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The little Markdown McFly writes, in its answers and the weekly digest, as the web reads it (Answer in McFly.tsx):
/// paragraphs, "- " and "1. " lists, and **bold**. Drawn as text only: no links, no other formatting.
struct McFlyAnswer: View {
    let text: String

    var body: some View {
        let blocks = Self.blocks(text)
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .paragraph(let lines): Text(Self.inline(lines.joined(separator: "\n")))
                    case .bullets(let items): list(items.map { ("•", $0) })
                    case .numbered(let start, let items): list(items.enumerated().map { ("\(start + $0.offset).", $0.element) })
                    }
                }
            }
            .font(.app(.text))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
    }

    private func list(_ items: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.0).monospacedDigit().frame(minWidth: 14, alignment: .trailing).accessibilityHidden(item.0 == "•")
                    Text(Self.inline(item.1))
                }
            }
        }
    }

    enum Block: Equatable {
        case paragraph([String])
        case bullets([String])
        /// The number it starts at: a list cut in two by another list goes on counting.
        case numbered(Int, [String])
    }

    /// Line by line. A list goes on past an empty line, so its numbers do too; a paragraph ends there. A heading's "#"s
    /// are dropped.
    static func blocks(_ text: String) -> [Block] {
        var out: [Block] = []
        var gap = true
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                gap = true
                continue
            }
            if let bullet = line.prefixMatch(of: /\s*[-*•]\s+/) {
                let words = String(line[bullet.range.upperBound...])
                if case .bullets(let items)? = out.last { out[out.count - 1] = .bullets(items + [words]) } else { out.append(.bullets([words])) }
            } else if let number = line.prefixMatch(of: /\s*(\d+)[.)]\s+/) {
                let words = String(line[number.range.upperBound...])
                if case .numbered(let start, let items)? = out.last { out[out.count - 1] = .numbered(start, items + [words]) }
                else { out.append(.numbered(Int(number.output.1) ?? 1, [words])) }
            } else {
                let words = line.replacing(/^#+\s+/, with: "")
                if !gap, case .paragraph(let lines)? = out.last { out[out.count - 1] = .paragraph(lines + [words]) } else { out.append(.paragraph([words])) }
            }
            gap = false
        }
        return out
    }

    /// "**bold**" is bold; everything else is plain text, asterisks and all.
    static func inline(_ s: String) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(s)
        while let match = rest.firstMatch(of: #/\*\*([^*]+)\*\*/#) {
            out += AttributedString(String(rest[..<match.range.lowerBound]))
            var bold = AttributedString(String(match.output.1))
            bold.inlinePresentationIntent = .stronglyEmphasized
            out += bold
            rest = rest[match.range.upperBound...]
        }
        out += AttributedString(String(rest))
        return out
    }
}

#if targetEnvironment(simulator)
/// Scripted runs in the Simulator only, to see the conversation's states where no assistant can answer (a local server
/// has no AI key): `-mcflyPreview <state>` puts a made-up conversation and status in memory once signed in, and keeps
/// the server's status from replacing it. States: thread, streaming, own, ownlimit, limit, off, and charts (the thread
/// and a second answer with a comparison, a list of sports and two tiles, for the open Duo's two columns). Never in a
/// device build.
struct McFlyLaunchHook: ViewModifier {
    @Environment(Dashboard.self) private var dashboard
    @State private var done = false

    func body(content: Content) -> some View {
        content.onChange(of: dashboard.phase == .ready, initial: true) { _, ready in
            guard ready, !done, let state = UserDefaults.standard.string(forKey: "mcflyPreview") else { return }
            done = true
            McFlyPreview.apply(state, to: dashboard.mcfly)
            if UserDefaults.standard.bool(forKey: "mcflyOpen") { dashboard.open(.mcfly) }
        }
    }
}

enum McFlyPreview {
    @MainActor static func apply(_ state: String, to chat: McFlyChat) {
        let status: McFlyStatus
        switch state {
        case "own": status = McFlyStatus(configured: true, limit: 200, usedToday: 3, provider: "openai", source: "own", limited: false)
        case "ownlimit": status = McFlyStatus(configured: true, limit: 200, usedToday: 200, provider: "anthropic", source: "own", limited: false)
        case "limit": status = McFlyStatus(configured: true, limit: 30, usedToday: 30, provider: "anthropic", source: "shared", limited: true)
        case "off": status = McFlyStatus(configured: true, limit: 0, usedToday: 0, provider: "anthropic", source: "shared", limited: true)
        default: status = McFlyStatus(configured: true, limit: 30, usedToday: 4, provider: "anthropic", source: "shared", limited: true)
        }
        chat.preview = status
        chat.status = status
        guard ["thread", "streaming", "own", "charts"].contains(state) else { return }
        var answer = McFlyMessage(role: .assistant, content: "")
        answer.apply(.tool("Looking at your sleep"))
        answer.apply(.tool("Comparing with the week before"))
        answer.apply(.text("You slept about **7 h 10 min** a night this week, 20 minutes more than the week before.\n\n- Five nights were over 7 hours\n- Two short nights midweek"))
        let points = ["2026-10-19": 7.4, "2026-10-20": 6.2, "2026-10-21": 6.4, "2026-10-22": 7.5, "2026-10-23": 7.3, "2026-10-24": 7.8, "2026-10-25": 7.6]
        let json = #"{"visual":{"kind":"bars","title":"Sleep this week","unit":"h","resolution":"day","points":["#
            + points.sorted { $0.key < $1.key }.map { #"{"date":"\#($0.key)","value":\#($0.value)}"# }.joined(separator: ",") + #"],"mean":7.2}}"#
        func visual(_ json: String, into answer: inout McFlyMessage) {
            var lines = McFlySSELineSplitter()
            var parser = McFlySSEParser()
            for byte in Array("event: visual\ndata: \(json)\n\n".utf8) {
                if let line = lines.push(byte), let event = parser.feed(line) { answer.apply(event) }
            }
        }
        visual(json, into: &answer)
        answer.apply(.text("\n\nKeeping a steady bedtime would likely help most."))
        answer.finishAnswer()
        chat.messages = [McFlyMessage(role: .user, content: McFlyWords.starters[0].ask), answer]
        if state == "charts" {
            var more = McFlyMessage(role: .assistant, content: "")
            more.apply(.tool("Looking at your activity"))
            more.apply(.text("This month you averaged about **8,400 steps** a day, a little more than last month."))
            visual(#"{"visual":{"kind":"compare","title":"Steps a day","unit":"steps","periods":[{"label":"This month","from":"2026-10-01","to":"2026-10-25","mean":8412,"days":25},{"label":"Last month","from":"2026-09-01","to":"2026-09-30","mean":7930,"days":30}]}}"#, into: &more)
            visual(#"{"visual":{"kind":"sports","title":"Workouts this month","items":[{"sport":"Running","count":6,"minutes":214},{"sport":"Cycling","count":3,"minutes":160},{"sport":"Yoga","count":4,"minutes":120}]}}"#, into: &more)
            visual(#"{"visual":{"kind":"stats","title":"Your heart this week","items":[{"label":"Resting heart rate","value":58,"unit":"bpm","note":"average of 7 days"},{"label":"Heart rate variability","value":46,"unit":"ms","note":"average of 7 days"}]}}"#, into: &more)
            more.apply(.text("\n\nThe runs did most of it."))
            more.finishAnswer()
            chat.messages += [McFlyMessage(role: .user, content: McFlyWords.starters[3].ask), more]
        }
        if state == "streaming" {
            var pending = McFlyMessage(role: .assistant, content: "", pending: true)
            pending.apply(.tool("Looking at your heart rate"))
            chat.messages += [McFlyMessage(role: .user, content: "And my resting heart rate?"), pending]
            chat.streaming = true
        }
    }
}
#endif
