import SwiftUI

/// The Journal page (src/pages/Journal.tsx), under More: a new check-in (a few words, and a mood if you like), the moods
/// of the last 90 days, the earlier check-ins by day, each opened to change or delete, and the privacy line with "Delete
/// all check-ins". `new` is the web's ?new=1 (Home's "Write a check-in"), which puts the cursor in the box once.
/// Check-ins are the person's alone: held in memory for this page only, never kept on disk or logged.
///
/// On the open Duo in landscape it's two screens (decisions.md Q4(b), Q5): writing, moods and the privacy line on the
/// leading side of the fold, the check-ins on the trailing side, each scrolling on its own.
struct JournalScreen: View {
    var new = false
    @Environment(Dashboard.self) private var dashboard
    /// The links to the Journal already applied, kept above the page so a page made again (another person, another
    /// server) doesn't apply the last one again either.
    @State private var link = JournalLink()

    var body: some View {
        PhaseGate {
            // One person's, on one server: someone else signing in, or another server, gets a page of their own, with
            // nothing of the last person's in it. Signed out, PhaseGate shows sign-in and the page goes.
            JournalPage(new: new, link: $link).id(identity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
    }

    private var identity: String {
        "\(Config.serverURL()?.absoluteString ?? "")|\(dashboard.account?.id ?? dashboard.status?.user?.id ?? "")"
    }
}

private struct JournalCallsKey: EnvironmentKey {
    static let defaultValue: JournalModel.Calls? = nil
}

extension EnvironmentValues {
    /// The Journal page's calls to the server; nil (the app) means the live ones. Tests put their own in.
    var journalCalls: JournalModel.Calls? {
        get { self[JournalCallsKey.self] }
        set { self[JournalCallsKey.self] = newValue }
    }
}

/// The rows the panes hand between them when a fold swaps one column for two panes (DuoPanes' scroll handoff): the same
/// ids in the single column and in the panes.
enum JournalRow {
    static let composer = "journal.composer"
    static let moods = "journal.moods"
    static let history = "journal.history"
    static let privacy = "journal.privacy"
}

/// The page's state lives here, above the DuoPage (P4): the model with the draft, the check-ins being changed and what
/// was read, the link applied, and the composer's focus. A fold that rebuilds the panes keeps all of it.
private struct JournalPage: View {
    let new: Bool
    @Binding var link: JournalLink
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.journalCalls) private var injected
    @State private var model: JournalModel?
    /// A link asked for the composer; it's focused once the check-ins are here (the web's wantsNew && ready).
    @State private var wantsComposer = false
    @FocusState private var composerFocused: Bool

    var body: some View {
        Group {
            if let model {
                JournalContent(model: model, composerFocused: $composerFocused)
            } else {
                Color.clear
            }
        }
        .onAppear {
            if link.start(new: new, current: dashboard.request(for: .journal)) { wantsComposer = true }
        }
        .task {
            guard model == nil else { return }
            let made = JournalModel(calls: injected ?? .live(dashboard))
            model = made
            await made.load()
        }
        // Home's card tapped again while the page is up: the same link, a request of its own.
        .onChange(of: dashboard.request(for: .journal)?.id) {
            if link.take(dashboard.request(for: .journal)) { wantsComposer = true }
        }
        .onChange(of: wantsComposer && model?.data != nil, initial: true) { _, ready in
            guard ready else { return }
            wantsComposer = false
            Task {
                // After the push settles, or the field isn't there to take the focus.
                try? await Task.sleep(for: .milliseconds(400))
                composerFocused = true
            }
        }
    }
}

private struct JournalContent: View {
    let model: JournalModel
    var composerFocused: FocusState<Bool>.Binding
    @State private var editing: JournalEntry?

    var body: some View {
        Group {
            if model.missing {
                // An older server's catch-all 404, never a failed read. Left of the fold on the open Duo, as one screen.
                DuoPage(side: .leadingOfFold) { _ in
                    Unavailable(AppPage.journal.title, systemImage: AppPage.journal.symbol, description: JournalWords.notHere)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if let data = model.data {
                ScrollViewReader { proxy in
                    DuoPage { _ in
                        // With no check-ins to show, the trailing side would be one short panel: the privacy line goes
                        // under it there. Each row is in one pane only (its id).
                        let empty = model.groups.isEmpty
                        DuoPanes(anchor: .secondary, leadScrolls: true) {
                            JournalRows {
                                lead(data)
                                if !empty { privacy }
                            }
                        } secondary: {
                            JournalRows {
                                history(data, split: true)
                                if empty { privacy }
                            }
                        } single: {
                            JournalRows {
                                lead(data)
                                history(data, split: false)
                                privacy
                            }
                        }
                    }
                    .onChange(of: composerFocused.wrappedValue) { _, focused in
                        if focused { withAnimation { proxy.scrollTo(JournalRow.composer) } }
                    }
                }
                .sheet(item: $editing) { JournalEditSheet(entry: $0, when: JournalText.when($0, today: data.today), model: model) }
            } else {
                // Opening, or a failed read: one short column, left of the fold on the open Duo.
                DuoPage(side: .leadingOfFold) { _ in
                    DuoScroll {
                        Loading(error: model.error, what: "your journal") { Task { await model.load() } }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16)
                    }
                }
            }
        }
        // Above the DuoPage, so a fold never rebuilds them (P4): both panes pull to refresh.
        .refreshable { await model.load() }
        .scrollDismissesKeyboard(.interactively)
    }

    /// The leading side of the fold when it splits: writing, and the moods written.
    @ViewBuilder private func lead(_ data: JournalData) -> some View {
        JournalComposer(model: model, focused: composerFocused).id(JournalRow.composer)
        JournalMoods(noted: model.noted, today: data.today).id(JournalRow.moods)
    }

    private func history(_ data: JournalData, split: Bool) -> some View {
        JournalHistory(model: model, today: data.today, split: split) { editing = $0 }.id(JournalRow.history)
    }

    private var privacy: some View { JournalPrivacy(model: model).id(JournalRow.privacy) }
}

/// One pane's rows (or the single column's): a flat stack, each block a row with its id, as the fold's handoff reads
/// them. The page's content has no side padding of its own (DuoScroll's margins), only its top and bottom.
private struct JournalRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
    }
}

/// Earlier check-ins, by day.
private struct JournalHistory: View {
    let model: JournalModel
    let today: String
    /// Beside the composer on the open Duo, not under it: the empty line doesn't say "above".
    let split: Bool
    let edit: (JournalEntry) -> Void

    var body: some View {
        Panel(JournalWords.history) {
            if model.groups.isEmpty {
                Text(model.emptyLine(split: split)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("journal.empty")
            }
            ForEach(model.groups, id: \.date) { date, entries in
                VStack(alignment: .leading, spacing: 0) {
                    Text(JournalText.day(date, today: today)).font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    ForEach(entries) { entry in
                        if entry.id != entries.first?.id { Hairline() }
                        row(entry)
                    }
                }
            }
            if model.moreFailed { Problem(JournalWords.moreFailed) }
            if model.showsMore {
                // Not disabled while they load, as the web keeps its button's focus (aria-disabled).
                Button(model.busyMore ? JournalWords.loading : JournalWords.showEarlier) { Task { await model.showEarlier() } }
                    .buttonStyle(.btn)
                    .accessibilityIdentifier("journal.more")
            }
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
        .refreshing(model.loading)
    }

    private func row(_ entry: JournalEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text).fixedSize(horizontal: false, vertical: true)
                Text("\(Fmt.clockTime(entry.time))\(entry.mood.map { ", \($0.label)" } ?? "")").font(.app(.small)).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: 480, alignment: .leading)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(JournalWords.edit) { edit(entry) }
                .buttonStyle(.btnPlain(small: true))
                .accessibilityLabel(JournalWords.editLabel(JournalText.when(entry, today: today)))
                .accessibilityIdentifier("journal.entry.\(entry.id).edit")
        }
        .padding(.vertical, 10)
    }
}

/// The privacy line, and clearing the journal.
private struct JournalPrivacy: View {
    let model: JournalModel
    @State private var asking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.hasAny {
                Notice(JournalWords.privacy, icon: "checkmark.shield") {
                    Button(JournalWords.deleteAll) { asking = true }
                        .buttonStyle(.btnDanger)
                        .accessibilityIdentifier("journal.deleteAll")
                        // On its button, its anchor at regular width (P10).
                        .confirmationDialog(JournalWords.deleteAllAsk, isPresented: $asking, titleVisibility: .visible) {
                            Button(JournalWords.deleteAll, role: .destructive) { Task { await model.deleteAll() } }
                        } message: {
                            Text(JournalWords.noUndoAll)
                        }
                }
            } else {
                Notice(JournalWords.privacy, icon: "checkmark.shield")
            }
            Problem(model.deleteAllError)
        }
    }
}
