import PhotosUI
import SwiftUI

/// Profile's tabs, by the ids the web's links use (TABS in src/pages/Profile.tsx).
enum ProfileTab: String, CaseIterable {
    case you, show, sharing, ai, data

    var label: String {
        switch self {
        case .you: "You"
        case .show: "What shows"
        case .sharing: "Sharing"
        case .ai: "AI"
        case .data: "Data"
        }
    }

    static let pageTabs = allCases.map { PageTab(id: $0.rawValue, label: $0.label) }

    /// The tab a link asks for: ?tab=, or the AI keys' for ?connect=.
    static func of(_ query: [String: String]) -> ProfileTab {
        if ProfileSheet.linked(query) != nil { return .ai }
        return query["tab"].flatMap(ProfileTab.init) ?? .you
    }
}

/// Profile (src/pages/Profile.tsx, the web's #/profile and #/settings): you, what shows, sharing, AI and your data, a tab
/// each, with This iPhone last on Data. Shown in every phase, so the server address can be changed before sign-in; the
/// person's own parts only while someone's signed in. `query` is the web's: ?tab=show&page=body opens on that page's
/// parts, and ?connect=openai or ?connect=chatbot opens that key sheet once.
struct ProfileScreen: View {
    var query: [String: String] = [:]
    /// Everything typed or chosen here that isn't saved: above the open Duo's panes, so a fold never loses it.
    @State private var draft: ProfileDraft
    @State private var tab = ProfileTab.you

    @MainActor
    init(query: [String: String] = [:], draft: ProfileDraft? = nil) {
        self.query = query
        _draft = State(initialValue: draft ?? ProfileDraft())
    }
    @Environment(AppModel.self) private var model
    @Environment(Dashboard.self) private var dashboard
    @State private var confirmReupload = false
    @State private var confirmSample = false
    @State private var sheet: ProfileSheet?
    /// The sheet last shown, for what its closing does, and the one to open once it's gone.
    @State private var shown: ProfileSheet?
    @State private var next: ProfileSheet?
    /// The link acted on (`linkRequest`): its sheet opens once, not each time Profile shows again, and again only when
    /// the same link is opened anew.
    @State private var linkHandled: Int?

    var body: some View {
        // One column on every iPhone, the outer display and the inner display upright; the web's two columns on either
        // side of the open iPhone Duo's fold.
        DuoPage { _ in
            DuoPanes(leadScrolls: true) {
                column { tabs; left }
            } secondary: {
                column { right }
            } single: {
                column { tabs; left; right }
            }
        }
        .background(Palette.page)
        .keyboardDismissal()
        .environment(\.openURL, OpenURLAction { url in dashboard.open(url: url) ? .handled : .systemAction })
        .sheet(item: $sheet, onDismiss: closed) { sheet in
            Group {
                switch sheet {
                case .chatbot: ChatbotSheet(onClose: close)
                case .openai: OpenAIKeySheet(onClose: close)
                case .portraits:
                    PortraitStudioSheet(model: draft.portraits, close: close) {
                        next = .openai
                        close()
                    }
                }
            }
            .environment(model)
            .environment(dashboard)
        }
        .onChange(of: sheet) { _, now in
            if let now { shown = now }
        }
        .modifier(PhotoAsks(draft: draft))
        .modifier(DeletionAsk(draft: draft))
        // Signed out (Sign out, a 401), the server gone or someone else here: no sheet stays up on the last person's
        // settings, keys or pictures, and nothing typed or read here stays for whoever signs in next.
        // (An export on its way stops by itself, wherever the app is: ProfileExportJob.)
        .onChange(of: dashboard.signedInPerson) { _, person in
            if person == nil { sheet = nil }
            let fresh = ProfileDraft()
            fresh.page = draft.page
            draft = fresh
        }
        .task(id: dashboard.signedInPerson) {
            if let person = dashboard.signedInPerson, draft.photo == nil { draft.photo = PhotoAsIsModel(service: .live(dashboard, for: person)) }
        }
        .task(id: portraitsKey) { await readPortraits() }
        // Each time a link is opened, whatever was picked since.
        .onChange(of: linkRequest, initial: true) {
            tab = .of(query)
            if let page = query["page"].flatMap(CardPage.init) { draft.page = page }
        }
        // Again once the settings come (the status can land after the phase is ready) and once the server has said
        // whether it has keys at all.
        .task(id: "\(dashboard.phase == .ready)|\(dashboard.status?.settings != nil)|\(ProfileSheet.aiKnown(dashboard.availability.ai))|\(linkRequest)") {
            await openLinked()
        }
        .alert(model.notice ?? "", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        }
        .onDisappear {
            // Profile went (Back, another tab): the export's line goes with it, as the web's does. Not when a fold only
            // moves its row from the one column to a pane.
            ProfileExportJob.shared.rowGone()
            Task { await dashboard.startIfNeeded() }
        }
    }

    // MARK: Parts

    /// The person's settings, only while they're signed in (or a server without sign-in is connected): never the last
    /// person's.
    private var settings: ServerStatus.Settings? { dashboard.phase == .ready ? dashboard.status?.settings : nil }

    private func column(@ViewBuilder _ parts: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) { parts() }
            .scrollTargetLayout()
            .padding(.vertical, 16)
    }

    @ViewBuilder private var tabs: some View {
        if settings != nil {
            PageTabs(tabs: ProfileTab.pageTabs, selection: Binding(get: { tab.rawValue }, set: { tab = ProfileTab(rawValue: $0) ?? .you }), label: "Profile")
        }
    }

    private func open(_ sheet: ProfileSheet) { self.sheet = sheet }

    @ViewBuilder private var left: some View {
        if let settings {
            switch tab {
            case .you:
                // A server older than the choice has no figure to choose.
                if settings.perspective != nil { YourFigurePanel(settings: settings, draft: draft).id("figure") }
                AboutYouPanel(settings: settings, draft: draft).id("about")
            case .show:
                UnitsAndGoalPanel(settings: settings, draft: draft).id("units")
                if settings.cycleTracking != nil { CycleTrackingPanel(settings: settings, draft: draft).id("cycle") }
                if dashboard.nutritionAvailable { NutritionTrackingPanel(settings: settings, draft: draft).id("nutrition") }
            case .sharing:
                if settings.familySharing != nil { FamilySharingPanel(settings: settings, draft: draft).id("family") }
            case .ai:
                AskMcFlyPanel(open: open).id("mcfly")
            case .data:
                YourDataPanel().id("data")
                DeleteDataPanel(draft: draft).id("delete")
            }
        } else {
            ThisIPhonePanel(confirmSample: $confirmSample, confirmReupload: $confirmReupload).id("iPhone")
        }
    }

    @ViewBuilder private var right: some View {
        if let settings {
            switch tab {
            case .you:
                PhotoPanel(draft: draft, open: open).id("photo")
            case .show:
                if dashboard.cardsAvailable { PagePartsPanel(settings: settings, draft: draft).id("parts") }
            case .sharing:
                AgeGroupPanel(settings: settings, draft: draft) { tab = .you }.id("peers")
            case .ai:
                MealsAndVoicePanel(open: open).id("meals")
            case .data:
                AccountPanel(draft: draft.password).id("account")
                ThisIPhonePanel(confirmSample: $confirmSample, confirmReupload: $confirmReupload).id("iPhone")
            }
        }
    }

    // MARK: Your portrait photos

    /// When the list is read again: on showing Profile (for the count) and after every load; when the profile photo
    /// changes or goes; when the welcome closes (its first step adds and replaces reference photos without a load); and
    /// when the person connects or removes their own OpenAI key (whether a portrait can be made).
    static func portraitsKey(generation: Int, photo: String?, welcomeOpen: Bool, ownOpenAIKey: Bool) -> String {
        "\(generation)|\(photo ?? "none")|\(welcomeOpen ? "welcome" : "-")|\(ownOpenAIKey ? "key" : "-")"
    }

    private var portraitsKey: String {
        "\(dashboard.signedInPerson ?? "-")|" + Self.portraitsKey(generation: dashboard.generation, photo: dashboard.status?.photo?.versionKey,
                                                                  welcomeOpen: dashboard.onboarding != nil,
                                                                  ownOpenAIKey: dashboard.availability.ai.value?.key("openai") != nil)
    }

    private func readPortraits() async {
        guard dashboard.signedInPerson != nil else { return }
        if draft.portraits.service == nil { draft.portraits.service = .live(dashboard) }
        await draft.portraits.read()
    }

    // MARK: Sheets and links

    private func close() { sheet = nil }

    /// Which opening of this Profile's link this is: the link's own request (`Dashboard.open`), so the same link opened
    /// again while Profile is still up (its path doesn't change) is a new one; 0 when Profile wasn't opened by a link.
    private var linkRequest: Int {
        guard let request = dashboard.request(for: .profile), request.route.query == query else { return 0 }
        return request.id
    }

    /// A key sheet closed: what the person's AI uses is read again, as the web's closeAi.
    private func closed() {
        if shown == .chatbot || shown == .openai { Task { await dashboard.loadAI(force: true) } }
        shown = nil
        if let next {
            self.next = nil
            sheet = next
        }
    }

    /// ?connect=openai (Nutrition's setup line) or ?connect=chatbot: that sheet, once, as soon as someone's signed in
    /// and their settings are here, and not on a server too old for keys. Whether it has them is asked first
    /// (GET /api/ai); a read that fails says nothing either way, so the sheet opens and says what it can.
    private func openLinked() async {
        let request = linkRequest
        guard linkHandled != request, ProfileSheet.linked(query) != nil else { return }
        let ready = dashboard.phase == .ready
        let settings = dashboard.status?.settings != nil
        var asked = false
        if ready, settings, dashboard.availability.ai == .unknown {
            await dashboard.loadAI()
            // The answer changed what this task looks at: the next one decides.
            if Task.isCancelled { return }
            asked = true
        }
        switch ProfileSheet.link(query, ready: dashboard.phase == .ready, settings: dashboard.status?.settings != nil,
                                 ai: dashboard.availability.ai, asked: asked) {
        case .none, .wait: break
        case .drop: linkHandled = request
        case .open(let linked):
            linkHandled = request
            tab = .ai
            sheet = linked
        }
    }

    private var noticeShown: Binding<Bool> {
        Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
    }
}

/// Your photo's picker and its question, on the page: a fold that swaps the panes doesn't close them.
private struct PhotoAsks: ViewModifier {
    @Bindable var draft: ProfileDraft
    @State private var picked: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $draft.choosingPhoto, selection: $picked, matching: .images, photoLibrary: .shared())
            .onChange(of: picked) { _, item in
                guard let item else { return }
                picked = nil
                Task { await draft.photo?.process { try await item.loadTransferable(type: Data.self) } }
            }
            .alert(PhotoWords.askRemove, isPresented: $draft.askingRemove) {
                Button(PhotoWords.remove, role: .destructive) { Task { await draft.photo?.remove() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(PhotoWords.askRemoveMore)
            }
    }
}

/// The question before everything of one kind is deleted.
private struct DeletionAsk: ViewModifier {
    @Bindable var draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    func body(content: Content) -> some View {
        content.alert(draft.asking.map { "Delete all \($0.what)?" } ?? "", isPresented: Binding(get: { draft.asking != nil }, set: { if !$0 { draft.asking = nil } }),
                      presenting: draft.asking) { d in
            Button("Delete all \(d.what)", role: .destructive) { Task { await draft.delete(d, dashboard) } }
            Button("Cancel", role: .cancel) {}
        } message: { d in
            Text(d.more)
        }
    }
}

/// The sheets Profile opens.
enum ProfileSheet: String, Identifiable {
    case chatbot, openai, portraits
    var id: String { rawValue }

    /// The sheets other pages open by link (the web's LINKED): #/profile?connect=openai or ?connect=chatbot.
    static func linked(_ query: [String: String]) -> ProfileSheet? {
        switch query["connect"] {
        case "openai": .openai
        case "chatbot": .chatbot
        default: nil
        }
    }

    /// What a ?connect= link does now.
    enum Link: Equatable {
        /// No link.
        case none
        /// Not yet: nobody's signed in, the settings haven't come, or whether the server has keys hasn't been asked.
        case wait
        /// Open its sheet, once.
        case open(ProfileSheet)
        /// Never: the server is older than own keys.
        case drop
    }

    /// The link's sheet once someone's signed in with their settings here and the server has said it has keys, or a
    /// read of that has been tried and failed (unknown isn't "not there"). A server that answered it has no keys
    /// (GET /api/ai is a 404) never opens it.
    static func link(_ query: [String: String], ready: Bool, settings: Bool, ai: Availability.Read<AiStatus>, asked: Bool) -> Link {
        guard let linked = linked(query) else { return .none }
        guard ready, settings else { return .wait }
        switch ai {
        case .missing: return .drop
        case .known: return .open(linked)
        case .unknown: return asked ? .open(linked) : .wait
        }
    }

    /// For the task that decides: whether the server's answer about keys is in yet.
    static func aiKnown(_ ai: Availability.Read<AiStatus>) -> String {
        switch ai {
        case .unknown: "unknown"
        case .missing: "missing"
        case .known: "known"
        }
    }
}
