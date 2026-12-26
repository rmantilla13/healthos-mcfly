import SwiftUI

/// What only the iPhone has, last on Profile's Data tab: the server it reads from, the Apple Health sync and its ingest
/// token, Health access and background sync, the weekly digest reminder, the simulator's sample data, and sending all
/// history again. It's the whole page while nobody's signed in, so the address can be changed from there. The two that
/// ask first ask from their own buttons, so on a wide screen the question points at what was tapped.
struct ThisIPhonePanel: View {
    @Binding var confirmSample: Bool
    @Binding var confirmReupload: Bool
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Panel("This iPhone") {
            ForEach(ProfileIPhoneItem.shown(dashboard), id: \.self) { item in
                if item != .server { Hairline() }
                ProfileIPhoneRow(item: item, confirmSample: $confirmSample, confirmReupload: $confirmReupload)
            }
        }
    }
}

/// The iPhone's rows, in order.
enum ProfileIPhoneItem: String, Hashable, CaseIterable {
    case server, sync, health, digest, simulator, upload

    /// The rows this iPhone shows now: the weekly digest while someone's signed in (or while it's on), the sample data
    /// only in the simulator.
    @MainActor
    static func shown(_ dashboard: Dashboard) -> [ProfileIPhoneItem] {
        var items: [ProfileIPhoneItem] = [.server, .sync, .health]
        if dashboard.phase == .ready || DigestNotifications.enabled { items.append(.digest) }
        #if targetEnvironment(simulator)
        items.append(.simulator)
        #endif
        items.append(.upload)
        return items
    }
}

/// One of the iPhone's rows.
private struct ProfileIPhoneRow: View {
    let item: ProfileIPhoneItem
    @Binding var confirmSample: Bool
    @Binding var confirmReupload: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        switch item {
        case .server: ProfileServerRow()
        case .sync: ProfileSyncRow()
        case .health: ProfileHealthRow()
        case .digest: ProfileDigestRow()
        case .simulator:
            #if targetEnvironment(simulator)
            ProfileBlock("Simulator") {
                ProfileFine("Fake data for testing. Use a scratch server only, never your real dashboard.")
                Button("Add sample Health data") { confirmSample = true }
                    .buttonStyle(.btn(small: true))
                    .disabled(model.working)
                    .accessibilityIdentifier("addSampleData")
                    .confirmationDialog("Add fake Health data?", isPresented: $confirmSample, titleVisibility: .visible) {
                        Button("Add sample data", role: .destructive) { Task { await model.addSampleData() } }
                    } message: {
                        Text(sampleWarning)
                    }
            }
            #else
            EmptyView()
            #endif
        case .upload:
            ProfileBlock("Upload all history again") {
                ProfileFine("Use this after clearing Apple Health data on the server, or after deleting old entries in Health.")
                Button("Upload all history again", role: .destructive) { confirmReupload = true }
                    .buttonStyle(.btnDanger(small: true))
                    .disabled(model.syncing)
                    .accessibilityIdentifier("uploadAgain")
                    .confirmationDialog("Upload all history again?", isPresented: $confirmReupload, titleVisibility: .visible) {
                        Button("Upload all history") { Task { await model.uploadAllHistory() } }
                    } message: {
                        Text("Every day back to \"\(model.history.label)\" is read from Health and sent again. Nothing is deleted.")
                    }
            }
        }
    }

    private var sampleWarning: String {
        let target = Config.serverURL(model.serverText)?.absoluteString ?? "the server you set"
        return "Two weeks of made-up data goes into this simulator's Health store, and the next sync uploads it to \(target) as real Apple Health data. Only continue if that's a scratch server."
    }
}

/// One of the iPhone's rows: its name, and what it holds under it.
private struct ProfileBlock<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelHeading(title)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ProfileServerRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var model = model
        ProfileBlock("Server") {
            TextField("https://health.mcfly.bot", text: $model.serverText)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await dashboard.start() } }
                .inputBox()
                .accessibilityLabel("Server address")
                .accessibilityIdentifier("serverURL")
            Text(accountText)
                .font(.app(.small))
                .foregroundStyle(Palette.muted)
                .accessibilityIdentifier("serverState")
            ProfileFine("The dashboard reads from your healthOS server, which merges Apple Health with WHOOP.")
            if dashboard.phase == .signIn {
                // The sign-in screen is on Home.
                Button("Sign in") { dashboard.open(.home) }
                    .buttonStyle(.btnPrimary(small: true))
                    .accessibilityIdentifier("profileSignIn")
            }
        }
    }

    private var accountText: String {
        switch dashboard.phase {
        case .starting: "Connecting…"
        case .noServer: "No server"
        case .signIn: "Signed out"
        case .misconfigured: "Sign-in isn't set up"
        case .unavailable(let message): message
        case .ready:
            // A server with sign-in off reports a placeholder owner with no email.
            if dashboard.authMode == "required", let email = dashboard.account?.email ?? dashboard.status?.user?.email, !email.isEmpty { "Signed in as \(email)" }
            else { dashboard.authMode == "required" ? "Signed in" : "Connected" }
        }
    }
}

private struct ProfileSyncRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var model = model
        ProfileBlock("Sync") {
            // The token sends to one account (IngestTokenOwner): say why nothing goes up.
            if dashboard.ingestOwner.paused {
                ProfileIconLine("pause.circle", "Signed out. This iPhone's Health data isn't sent until someone signs in.")
                    .accessibilityIdentifier("syncPaused")
            } else if dashboard.ingestOwner.setUpAgain, model.token.isEmpty {
                ProfileIconLine("exclamationmark.triangle", "This iPhone's token may belong to another account, so it was removed and nothing more goes there. Set this iPhone up again for your account in Integrations on the dashboard (Integrations → iPhone app), then paste the new token below.")
                    .accessibilityIdentifier("setUpAgain")
            }
            HStack(spacing: 10) {
                Button("Sync now") { Task { await model.syncAll(force: true) } }
                    .buttonStyle(.btnPrimary(small: true))
                    .disabled(model.syncingSources || !model.serverValid)
                    .accessibilityIdentifier("syncNow")
                if model.syncingSources { ProgressView() }
            }
            if model.syncingSources, !model.progress.isEmpty {
                ProfileFine(model.progress)
            }
            ProfileLastSync(status: model.sources, report: model.last, server: dashboard.status, syncing: model.syncingSources || model.syncing)
            if model.backfillLeft > 0 {
                ProfileIconLine("clock.arrow.circlepath", "Sending older history: \(model.backfillLeft) day\(model.backfillLeft == 1 ? "" : "s") left. Continues while the app is open.")
            }
            ProfileField("Ingest token") {
                SecureField("Ingest token", text: $model.token, prompt: Text(""))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .inputBox()
                    .accessibilityIdentifier("token")
            }
            Button("Test connection") { Task { await model.testConnection() } }
                .buttonStyle(.btn(small: true))
                .disabled(!model.serverValid || model.token.isEmpty || model.working)
                .accessibilityIdentifier("testConnection")
            ProfileFine("One tap syncs both: this iPhone's Apple Health data goes to your account, and the server refreshes WHOOP. It also runs when you open the app. Get your ingest token on the dashboard under Integrations → iPhone app.")
        }
    }
}

/// When it last synced, as Home says it, then how the last Sync
/// went: the last Sync this launch, or before one, the last Apple Health push (maybe from the background).
private struct ProfileLastSync: View {
    let status: SourcesSyncStatus?
    let report: SyncReport?
    let server: ServerStatus?
    let syncing: Bool

    var body: some View {
        let last = SyncFreshness.lastSynced(report: report, sources: status, status: server)
        TimelineView(.periodic(from: .now, by: 60)) { context in
            SyncFreshnessLine(freshness: .of(syncing: syncing, last: last, now: context.date), now: context.date)
        }
        if let status {
            ProfileIconLine(status.ok ? "checkmark.circle" : "exclamationmark.triangle", status.summary, bad: !status.ok)
                .accessibilityIdentifier("lastResult")
            ForEach(status.notes, id: \.self) { ProfileFine($0) }
        } else if let report {
            ProfileIconLine(report.ok ? "checkmark.circle" : "exclamationmark.triangle", "Apple Health: \(report.message)", bad: !report.ok)
        }
    }
}

private struct ProfileHealthRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ProfileBlock("Health data") {
            if !model.healthRequested {
                Button("Allow Health access") { Task { await model.requestHealthAccess() } }
                    .buttonStyle(.btnPrimary(small: true))
                    .accessibilityIdentifier("allowHealth")
            }
            ProfileSwitch("Sync in the background", text: "Background sync runs when Health gets new data, as often as iOS allows (hourly for steps). Health data can't be read while the phone is locked.",
                          isOn: $model.backgroundSync)
                .accessibilityIdentifier("backgroundSync")
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("First upload covers")
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Menu {
                    Picker("First upload covers", selection: $model.history) {
                        ForEach(History.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(model.history.label)
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                    }
                    .font(.app(.text))
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("First upload covers")
                .accessibilityValue(model.history.label)
                .accessibilityIdentifier("firstUpload")
            }
        }
    }
}

/// The Monday reminder for McFly's weekly digest (Insights under More).
private struct ProfileDigestRow: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.openURL) private var openURL
    @State private var on = DigestNotifications.enabled
    /// Notifications are off for the app in iOS Settings.
    @State private var denied = false

    var body: some View {
        // Whether McFly answers on this server (Availability, read after every load); nil: not known yet.
        let mcfly: Bool? = switch dashboard.availability.mcflyState {
        case .unknown: nil
        case .available: true
        case .notSetUp, .off: false
        }
        ProfileBlock("Notifications") {
            ProfileSwitch("Weekly digest", text: footer(mcfly: mcfly), isOn: toggle)
                .disabled(mcfly == false && !on)
                .accessibilityIdentifier("weeklyDigest")
            if denied {
                Button("Open notification settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.btn(small: true))
            }
        }
        .task {
            // Turned off in iOS Settings since: show it off, with the way back.
            if on, await DigestNotifications.denied() {
                DigestNotifications.disable()
                on = false
                denied = true
            }
        }
    }

    private var toggle: Binding<Bool> {
        Binding(get: { on }, set: { wanted in
            on = wanted
            denied = false
            Task {
                if wanted {
                    // The permission prompt shows the first time; a no turns the switch back off.
                    let scheduled = await DigestNotifications.enable()
                    on = scheduled
                    denied = !scheduled
                } else {
                    DigestNotifications.disable()
                }
            }
        })
    }

    private func footer(mcfly: Bool?) -> String {
        if denied { return "Notifications are off for healthOS. Allow them in the Settings app, then turn this on again." }
        if mcfly == false, !on { return "The weekly digest needs McFly set up on your healthOS server." }
        return "A reminder every Monday at 9:00 to read McFly's short recap of last week in Insights, under More."
    }
}

/// A line with a small icon before it, muted, or in the critical colour for something that went wrong.
private struct ProfileIconLine: View {
    let systemImage: String
    let text: String
    var bad = false

    init(_ systemImage: String, _ text: String, bad: Bool = false) {
        self.systemImage = systemImage
        self.text = text
        self.bad = bad
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage).imageScale(.small).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.app(.small))
        .foregroundStyle(bad ? Palette.error : Palette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
