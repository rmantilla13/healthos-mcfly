import SwiftUI

/// The Integrations page (src/pages/Integrations.tsx), under More and in the account menu: where the readings come from,
/// a row a source (WHOOP, Apple Health, a WHOOP strap with NOOP, Fitbit / Google Health), each with one button that
/// opens its sheet (SourceSheets.swift); then, on a local server for its owner, the demo data. `query` is the web's
/// (?whoop= after WHOOP's sign-in), applied again when the same link opens the page while it's up.
///
/// Everything the page holds is in its model, above the DuoPage (P4): the open sheet, the token shown once, the
/// questions, what's running.
struct IntegrationsScreen: View {
    var query: [String: String] = [:]
    @Environment(Dashboard.self) private var dashboard
    @Environment(AppModel.self) private var sync: AppModel?
    @State private var model: IntegrationsModel
    /// Drawn tests pass their own model, whose phone and requests never reach this iPhone or a server.
    private let ownModel: Bool

    init(query: [String: String] = [:]) {
        self.query = query
        _model = State(initialValue: IntegrationsModel(query: query))
        ownModel = false
    }

    #if DEBUG
    init(model: IntegrationsModel) {
        query = model.query
        _model = State(initialValue: model)
        ownModel = true
    }
    #endif

    var body: some View {
        PhaseGate { page }
    }

    private var page: some View {
        DuoPage(side: .leadingOfFold) { _ in
            DuoScroll {
                VStack(alignment: .leading, spacing: 12) {
                    if let status = dashboard.status {
                        IntegrationsContent(status: status, model: model)
                    } else {
                        Loading(error: unavailable, what: "Integrations") { Task { await dashboard.start() } }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
            }
        }
        .background(Palette.page.ignoresSafeArea())
        // P4: the sheet, the loaders and pull to refresh live here, above what a fold swaps.
        .sheet(item: $model.sheet) { SourceSheet(source: $0, model: model) }
        .refreshable { await dashboard.load() }
        .task {
            if !ownModel, let sync { model.phone = .app(sync) }
            // The status may be older than WHOOP connected in Safari, or a sync on the web.
            await model.refresh(dashboard)
        }
        .task(id: dashboard.status?.whoop?.syncing == true) { await model.watchWhoopSync(dashboard) }
        .onChange(of: dashboard.session, initial: true) { _, now in model.follow(now) }
        // The same link again while the page is up: its query again (README, "A link opened again under More").
        .onChange(of: dashboard.request(for: .integrations)?.id) { _, _ in
            if let request = dashboard.request(for: .integrations), request.route.page == .integrations {
                model.query = request.route.query
            }
        }
    }

    private var unavailable: String? {
        if case .unavailable(let message) = dashboard.phase { message } else { nil }
    }
}

private struct IntegrationsContent: View {
    let status: ServerStatus
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    private var hosted: Bool { status.hosted ?? true }
    private var admin: Bool { status.user?.role == "admin" }

    var body: some View {
        if let banner = IntegrationsRules.banner(query: model.query, hosted: hosted, admin: admin) {
            Notice(banner.text, tone: banner.good ? nil : .error, icon: banner.good ? "checkmark" : "exclamationmark.triangle")
        }
        Panel(IntegrationsWords.title) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(sources, id: \.name) { source in
                    if source.name != sources.first?.name { Hairline() }
                    SourceRow(name: source.name, row: source.row) { open(source.sheet) }
                        .accessibilityIdentifier("integrations.\(source.sheet.rawValue)")
                }
            }
            Text(IntegrationsWords.note)
                .font(.app(.small)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if IntegrationsRules.showsDemo(status) { demo }
    }

    /// The web's order. WHOOP, NOOP and Fitbit only where the status names them: a server older than one of them would
    /// answer its routes 404.
    private var sources: [(name: String, sheet: IntegrationsModel.Source, row: IntegrationsRules.Row)] {
        var all: [(name: String, sheet: IntegrationsModel.Source, row: IntegrationsRules.Row)] = []
        if let whoop = status.whoop {
            all.append(("WHOOP", whoop.connected == true ? .whoop : .whoopSetup, IntegrationsRules.whoop(whoop, hosted: hosted, admin: admin)))
        }
        all.append((IntegrationsWords.appleTitle, .apple,
                    IntegrationsRules.apple(status.apple, accounts: dashboard.authMode == "required", here: model.phoneIsTheirs(dashboard))))
        if let noop = status.noop { all.append((IntegrationsWords.noopTitle, .noop, IntegrationsRules.noop(noop))) }
        if let fitbit = status.fitbit { all.append((IntegrationsWords.fitbitTitle, .fitbit, IntegrationsRules.fitbit(fitbit))) }
        return all
    }

    private func open(_ source: IntegrationsModel.Source) {
        // Connect has no sheet: WHOOP is connected in Safari.
        if source == .whoopSetup, status.whoop?.configured == true { IntegrationsRules.openInSafari() } else { model.open(source) }
    }

    /// Demo data (local, the owner only): saved at once and read again.
    private var demo: some View {
        Panel(IntegrationsWords.demoTitle) {
            Segmented(IntegrationsWords.demoTitle, value: Binding(get: { status.settings?.demo ?? "auto" }, set: { mode in
                Task { await model.setDemo(mode, dashboard) }
            }), options: IntegrationsWords.demoModes)
                .disabled(model.isBusy(.demo))
            Text(IntegrationsWords.demoLine(showing: status.demo == true))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Problem(model.demoError)
        }
        .font(.app(.text))
    }
}

/// One source (Source): its name, how it stands and when it last sent something beside its button, then what it brings.
private struct SourceRow: View {
    let name: String
    let row: IntegrationsRules.Row
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // At the accessibility sizes the button takes a line of its own, so no word is squeezed beside it.
            let top = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            top {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    if row.problem != nil {
                        Chip("Needs attention", tone: .error)
                    } else if row.state.hasPrefix("Not ") {
                        Text(row.state).foregroundStyle(Palette.muted)
                    } else {
                        Chip(row.state)
                    }
                    if let when = row.when { Text(when).font(.app(.small)).foregroundStyle(Palette.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let button = row.button {
                    Button(button, action: open)
                        .buttonStyle(.btn)
                        .fixedSize()
                        // Every row's button says the same, so its source is read out too.
                        .accessibilityLabel("\(button) \(name)")
                        .accessibilityHint(button == "Connect" ? "Opens healthOS in Safari" : "")
                }
            }
            Text(row.brings).foregroundStyle(Palette.muted)
            Problem(row.problem)
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
    }
}
