import SwiftUI
import UIKit

// What each source's button opens (src/pages/Integrations.tsx, ImportSheet.tsx): WHOOP's syncing, the WHOOP developer
// app's steps, Apple Health with the iPhone app's token, and the exports from NOOP and Fitbit.

/// A source's sheet, on the page (IntegrationsScreen), so it stays through a fold.
struct SourceSheet: View {
    let source: IntegrationsModel.Source
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let status = dashboard.status
        SheetScaffold(title: title) {
            VStack(alignment: .leading, spacing: 16) {
                switch source {
                case .whoop: if let whoop = status?.whoop { WhoopSheet(whoop: whoop, hosted: status?.hosted ?? true, model: model) }
                case .whoopSetup: WhoopSetup(redirect: status?.whoop?.redirectUri, model: model)
                case .apple: if let status { AppleSheet(status: status, model: model) }
                case .noop: if let noop = status?.noop { NoopSheet(noop: noop, model: model) }
                case .fitbit: if let fitbit = status?.fitbit { FitbitSheet(fitbit: fitbit, model: model) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        // Disconnected, here or on the web: there's nothing left to manage.
        .onChange(of: status?.whoop?.connected) { _, connected in if source == .whoop, connected != true { model.sheet = nil } }
    }

    private var title: String {
        switch source {
        case .whoop: "WHOOP"
        case .whoopSetup: IntegrationsWords.whoopDeveloperApp
        case .apple: IntegrationsWords.appleTitle
        case .noop: IntegrationsWords.noopTitle
        case .fitbit: IntegrationsWords.fitbitTitle
        }
    }
}

extension IntegrationsRules {
    /// Real Safari, not the app's own web view: connecting WHOOP and importing need the web's session, which Safari may
    /// have already, and its file picker reaches Files.
    @MainActor
    static func openInSafari() {
        guard let base = Config.serverURL(), let url = connectURL(server: base) else { return }
        UIApplication.shared.open(url)
    }
}

// MARK: - WHOOP

private struct WhoopSheet: View {
    let whoop: ServerStatus.Whoop
    let hosted: Bool
    let model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let busy = model.isBusy(.whoop), waiting = whoop.syncing == true || busy
        VStack(alignment: .leading, spacing: 4) {
            Text(IntegrationsRules.whoopSynced(whoop, hosted: hosted)).accessibilityAddTraits(.updatesFrequently)
            if let error = whoop.lastError, !error.isEmpty { Problem(IntegrationsWords.whoopLastError(error)) }
        }
        VStack(alignment: .leading, spacing: 0) {
            PanelRow("Get the latest readings") {
                Button("Sync now") { Task { await model.whoopSyncNow(dashboard) } }
                    .buttonStyle(.btn).disabled(waiting).accessibilityIdentifier("integrations.whoopSync")
            }
            Hairline()
            PanelRow("Get the last year again", note: "If days are missing or look wrong") {
                Button("Re-sync full year") { Task { await model.whoopFullYear(dashboard) } }
                    .buttonStyle(.btn).disabled(waiting).accessibilityIdentifier("integrations.whoopFull")
            }
            Hairline()
            PanelRow("Stop reading from WHOOP", note: "Measurements already imported stay in your records") {
                Button("Disconnect") { Task { await model.whoopDisconnect(dashboard) } }
                    .buttonStyle(.btn).disabled(busy).accessibilityIdentifier("integrations.whoopDisconnect")
            }
        }
        Problem(model.whoopError)
    }
}

private struct WhoopSetup: View {
    let redirect: String?
    let model: IntegrationsModel

    var body: some View {
        Step(1) { Text(.init("Sign in at [developer.whoop.com](https://developer.whoop.com) " + IntegrationsWords.whoopStepSignIn)) }
        Step(2) {
            Text(IntegrationsWords.whoopStepRedirect)
            if let redirect, !redirect.isEmpty { CopyField(value: redirect, copyLabel: "Copy redirect URL", field: "redirect", model: model) }
        }
        Step(3) { Text(IntegrationsWords.whoopStepScopes) }
        Step(4) { Text(IntegrationsWords.whoopStepEnv) }
    }
}

// MARK: - The exports

private struct NoopSheet: View {
    let noop: ServerStatus.Noop
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if let held = IntegrationsRules.noopHeld(noop) {
            HeldRow(held: held, label: "Remove NOOP data", ask: IntegrationsWords.noopRemoveAsk + (noop.lastSync != nil ? IntegrationsWords.noopRemoveSynced : ""),
                    question: .removeNoop, busy: model.isBusy(.noopRemove), model: model) { await model.removeNoop(dashboard) }
            Problem(model.noopError)
        }
        Text(.init("[NOOP](\(IntegrationsWords.noopLink)) " + IntegrationsWords.noopHow))
        Step(1) { Text(IntegrationsWords.noopStepExport) }
        Step(2) { Text(IntegrationsWords.noopStepSave) }
        ImportButton(sends: IntegrationsWords.noopSends)
    }
}

private struct FitbitSheet: View {
    let fitbit: ServerStatus.Fitbit
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if let held = IntegrationsRules.fitbitHeld(fitbit) {
            HeldRow(held: held, label: "Remove Fitbit data", ask: IntegrationsWords.fitbitRemoveAsk, question: .removeFitbit,
                    busy: model.isBusy(.fitbitRemove), model: model) { await model.removeFitbit(dashboard) }
            Problem(model.fitbitError)
        }
        Text(IntegrationsWords.fitbitHow)
        Step(1) { Text(.init("Ask for your Fitbit data at [takeout.google.com](https://takeout.google.com). " + IntegrationsWords.fitbitStepAsk)) }
        Step(2) { Text(IntegrationsWords.fitbitStepChoose) }
        ImportButton(sends: IntegrationsWords.fitbitSends)
    }
}

/// The iPhone's: the website reads the export, in Safari.
private struct ImportButton: View {
    let sends: String

    var body: some View {
        Button(IntegrationsWords.importInSafari) { IntegrationsRules.openInSafari() }
            .buttonStyle(.btnPrimary)
            .accessibilityIdentifier("integrations.import")
        Text(IntegrationsWords.importStays(sends)).font(.app(.small)).foregroundStyle(Palette.muted)
    }
}

// MARK: - Apple Health

private struct AppleSheet: View {
    let status: ServerStatus
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let apple = status.apple, here = model.phoneIsTheirs(dashboard)
        if let held = IntegrationsRules.appleHeld(apple) {
            if IntegrationsRules.showsRemoveApple(apple) {
                HeldRow(held: held, label: "Remove Apple Health data",
                        ask: IntegrationsWords.appleRemoveAsk + (here ? IntegrationsWords.appleRemoveResends : apple?.lastSync != nil ? IntegrationsWords.appleRemoveElsewhere : ""),
                        question: .removeApple, busy: model.isBusy(.appleRemove), model: model) { await model.removeAppleHealth(dashboard) }
            } else {
                PanelRow(held.title, note: held.note)
            }
            Problem(model.appleError)
        }
        if IntegrationsRules.appleBusy(apple) {
            Text(IntegrationsRules.appleProgress(apple)).accessibilityAddTraits(.updatesFrequently)
        }
        if IntegrationsRules.showsPhoneSetup(authMode: dashboard.authMode, phase: dashboard.phase) {
            IphoneApp(status: status, here: here, model: model)
        } else if dashboard.authMode == "open" {
            Text(IntegrationsWords.appleOpenServer).font(.app(.small)).foregroundStyle(Palette.muted)
        }
        Text(IntegrationsWords.appleExportOnMac + (status.hosted == true && status.user?.role == "admin" ? IntegrationsWords.appleAdminImport : ""))
            .font(.app(.small)).foregroundStyle(Palette.muted)
    }
}

/// Set up this iPhone (the web's IphoneApp, G55): a token for the signed-in account, made on a tap and kept straight in
/// this iPhone's Keychain as that account's (IngestTokenOwner), then shown once with the server's address, for another
/// device. Revoke stops the account's token. Shown only signed in on a server with accounts.
///
/// Each account has one token and making one replaces it, so with one already made (another iPhone's, maybe) it asks
/// first, in the web's words.
private struct IphoneApp: View {
    let status: ServerStatus
    let here: Bool
    @Bindable var model: IntegrationsModel
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        // nil from a server older than the field: whether one exists isn't known, so neither line shows.
        let has = status.apple?.iphoneToken
        VStack(alignment: .leading, spacing: 8) {
            Text(IntegrationsWords.phoneTitle).font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if model.shown == nil, here {
                Text(IntegrationsWords.thisPhoneSetUp).accessibilityIdentifier("integrations.phoneIsSetUp")
            } else if let has {
                Text(has ? IntegrationsWords.tokenSet : IntegrationsWords.noToken)
            }
            if let shown = model.shown {
                Text(IntegrationsWords.tokenSavedHere + IntegrationsWords.tokenShownOnce)
                VStack(alignment: .leading, spacing: 8) {
                    field("Server") { CopyField(value: shown.server, copyLabel: "Copy server address", field: "server", model: model) }
                    field("Token") { CopyField(value: shown.token, copyLabel: "Copy token", field: "token", secret: true, model: model) }
                }
                .inset()
            } else {
                Text(IntegrationsWords.tokenScope).foregroundStyle(Palette.muted)
            }
            WrapLayout(spacing: 8, lineSpacing: 8) {
                Button(IntegrationsWords.setUpPhone) {
                    if has == true { model.asking = .newToken } else { Task { await model.setUpThisPhone(dashboard) } }
                }
                .buttonStyle(.btn)
                .accessibilityIdentifier("integrations.setUpPhone")
                .confirmationDialog("Create a new token", isPresented: model.isAsking(.newToken), titleVisibility: .visible) {
                    Button("Create token") { Task { await model.setUpThisPhone(dashboard) } }
                    Button("Cancel", role: .cancel) {}
                } message: { Text(IntegrationsWords.newTokenAsk) }
                if has == true {
                    Button("Revoke") { model.asking = .revokeToken }
                        .buttonStyle(.btn)
                        .accessibilityIdentifier("integrations.revokeToken")
                        .confirmationDialog("Revoke the token", isPresented: model.isAsking(.revokeToken), titleVisibility: .visible) {
                            Button("Revoke", role: .destructive) { Task { await model.revoke(dashboard) } }
                            Button("Cancel", role: .cancel) {}
                        } message: { Text(IntegrationsWords.revokeAsk) }
                }
            }
            .disabled(model.isBusy(.token))
            Problem(model.tokenError)
        }
    }

    private func field(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.app(.small)).foregroundStyle(Palette.muted)
            value()
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Their parts

/// What's here from a source already, with the way to remove it (Held and Remove).
private struct HeldRow: View {
    let held: IntegrationsRules.Held
    let label: String
    let ask: String
    let question: IntegrationsModel.Question
    let busy: Bool
    let model: IntegrationsModel
    let remove: () async -> Void

    var body: some View {
        PanelRow(held.title, note: held.note) {
            Button("Remove") { model.asking = question }
                .buttonStyle(.btn)
                .disabled(busy)
                .accessibilityLabel(label)
                .accessibilityIdentifier("integrations.\(question)")
                // P10: on the button that opens it, its anchor at regular width.
                .confirmationDialog(label, isPresented: model.isAsking(question), titleVisibility: .visible) {
                    Button(label, role: .destructive) { Task { await remove() } }
                    Button("Cancel", role: .cancel) {}
                } message: { Text(ask) }
        }
    }
}

/// One of a list of numbered steps (.steps).
private struct Step<Content: View>: View {
    let number: Int
    @ViewBuilder var content: Content

    init(_ number: Int, @ViewBuilder content: () -> Content) {
        self.number = number
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").foregroundStyle(Palette.muted)
            VStack(alignment: .leading, spacing: 4) { content }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A value with a copy button beside it (CopyField): a redirect URL, the server's address, the token shown once.
private struct CopyField: View {
    let value: String
    let copyLabel: String
    let field: String
    var secret = false
    let model: IntegrationsModel

    var body: some View {
        let copied = model.copied == field
        HStack(spacing: 8) {
            Text(value)
                .textSelection(.enabled)
                // A secret isn't read out or written into the accessibility tree: Copy takes it.
                .accessibilityLabel(secret ? "Token, shown only now" : value)
                .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(copied ? "checkmark" : "doc.on.doc", copied ? "Copied" : copyLabel) { model.copy(value, field: field, secret: secret) }
                .accessibilityIdentifier("integrations.copy.\(field)")
        }
    }
}

extension IntegrationsModel {
    /// A confirmation dialog's binding to the model's one question: up while it's this one, and closing it forgets it.
    func isAsking(_ question: Question) -> Binding<Bool> {
        Binding(get: { self.asking == question }, set: { up in
            if up { self.asking = question } else if self.asking == question { self.asking = nil }
        })
    }
}
