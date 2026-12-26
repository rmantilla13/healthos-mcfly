import SwiftUI

extension APIClient {
    /// POST /api/auth/password {current, next}. The server signs every other device out (it moves the account's session
    /// version on) and answers with a new session cookie for this one, which `checked` keeps, so this phone stays
    /// signed in. Its refusals come in its own words ("Your current password is wrong.").
    func changePassword(current: String, next: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["current": current, "next": next])
        _ = try await request("/auth/password", method: "POST", body: body)
    }
}

/// Who's signed in, changing the password, and signing out. A server without accounts says so. While that isn't known
/// yet (offline at launch) there's only the email kept from the last status, and no panel without one.
struct AccountPanel: View {
    let draft: ProfilePasswordDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let user = dashboard.status?.user ?? dashboard.account
        let email = [user?.email, dashboard.account?.email].compactMap { $0 }.first { !$0.isEmpty }
        if dashboard.authMode == "open" {
            Panel("Account") { Text(ProfileWords.noAccounts).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
        } else if email != nil || dashboard.signOutOffered {
            Panel("Account") {
                VStack(alignment: .leading, spacing: 0) {
                    if let email {
                        PanelRow(email, note: user?.role == "admin" ? "You're an admin" : nil, icon: "person")
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("accountEmail")
                    }
                    if dashboard.signOutOffered {
                        if email != nil { Hairline() }
                        PanelRow("Password", icon: "lock") {
                            Button("Change password") { draft.toggle() }
                                .buttonStyle(.btn(small: true))
                                .accessibilityValue(draft.open ? "Expanded" : "Collapsed")
                                .accessibilityIdentifier("changePassword")
                        }
                        if draft.open { ProfilePasswordForm(draft: draft).padding(.vertical, 14) }
                        Hairline()
                        PanelRow("This device", icon: "rectangle.portrait.and.arrow.right") {
                            Button("Sign out") { Task { await dashboard.signOut() } }
                                .buttonStyle(.btn(small: true))
                                .accessibilityIdentifier("profileSignOut")
                        }
                    }
                }
            }
        }
    }
}

/// Change password's form as the page keeps it: open or not, the three fields, whether a change is on its way and what
/// came of it. The passwords live only here, in memory, while the form is open: closing it (`toggle()`) clears them and
/// its last line, as closing the form always has; `reset()` clears everything (signed out, someone else signed in), and
/// a change that went through clears them itself. Kept on the page only so a fold that swaps Profile's one column for
/// its two panes doesn't close the open form.
@MainActor
@Observable
final class ProfilePasswordDraft {
    var open = false
    var current = ""
    var next = ""
    var confirm = ""
    var busy = false
    var result: (ok: Bool, text: String)?

    /// Change password tapped: opens the form, or closes it and forgets what was typed and what came of it. A change on
    /// its way finishes on its own (and clears the fields when it goes through).
    func toggle() {
        if open {
            open = false
            current = ""
            next = ""
            confirm = ""
            result = nil
        } else {
            open = true
        }
    }

    func reset() {
        open = false
        current = ""
        next = ""
        confirm = ""
        busy = false
        result = nil
    }
}

/// The current password and the new one twice (the web's PasswordForm): Change password once the new one is at least 10
/// characters and typed the same twice. The fields are marked for passwords, so iOS offers to keep the new one. Then the web's
/// "Password changed. Other devices are signed out." or the server's words. The passwords live only in the page's
/// draft while the form is open, and are cleared once changed or when the form closes.
struct ProfilePasswordForm: View {
    @Bindable var draft: ProfilePasswordDraft
    @Environment(Dashboard.self) private var dashboard
    @FocusState private var focus: Field?

    private enum Field { case current, next, confirm }

    var body: some View {
        let ready = ProfileWords.passwordReady(current: draft.current, next: draft.next, confirm: draft.confirm)
        let done = draft.result?.ok == true
        VStack(alignment: .leading, spacing: 16) {
            ProfileField("Current password") {
                SecureField("Password", text: $draft.current, prompt: Text(""))
                    .textContentType(.password)
                    .focused($focus, equals: .current)
                    .submitLabel(.next)
                    .onSubmit { focus = .next }
                    .inputBox()
                    .accessibilityIdentifier("currentPassword")
            }
            ProfileField("New password", hint: ProfileWords.passwordHint) {
                SecureField("Password", text: $draft.next, prompt: Text(""))
                    .textContentType(.newPassword)
                    .focused($focus, equals: .next)
                    .submitLabel(.next)
                    .onSubmit { focus = .confirm }
                    .inputBox()
                    .accessibilityIdentifier("newPassword")
            }
            ProfileField("New password again", error: !draft.confirm.isEmpty && draft.confirm != draft.next ? ProfileWords.passwordsDiffer : nil) {
                SecureField("Password", text: $draft.confirm, prompt: Text(""))
                    .textContentType(.newPassword)
                    .focused($focus, equals: .confirm)
                    .submitLabel(.go)
                    .onSubmit { if ready { Task { await change() } } }
                    .inputBox()
                    .accessibilityIdentifier("confirmPassword")
            }
            ProfileSave(label: "Change password", ready: ready, busy: draft.busy, done: done ? ProfileWords.passwordChanged : "", error: done ? nil : draft.result?.text,
                        id: "submitPassword") { Task { await change() } }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private func change() async {
        guard ProfileWords.passwordReady(current: draft.current, next: draft.next, confirm: draft.confirm), !draft.busy else { return }
        draft.busy = true
        draft.result = nil
        defer { draft.busy = false }
        do {
            let (old, new) = (draft.current, draft.next)
            // Only for the session it was asked under: answered after a Sign out or someone else's sign-in, it says
            // nothing to whoever is here now (and its new session isn't kept, `APIClient.checked`).
            try await dashboard.fetchForThisSession { try await $0.changePassword(current: old, next: new) }
            draft.current = ""
            draft.next = ""
            draft.confirm = ""
            focus = nil
            draft.result = (true, ProfileWords.passwordChanged)
        } catch is CancellationError {
        } catch {
            // A 401 means the session had already gone: the sign-in screen takes over.
            if dashboard.phase == .ready { draft.result = (false, error.localizedDescription) }
        }
    }
}
