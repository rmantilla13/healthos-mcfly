import SwiftUI

/// The page an invite code or a reset link opens (Login.tsx AccountLinkPage): "Checking your link…", then the form, or
/// the server's words for a link it doesn't know. An invite asks for an email (locked when the invite is for one), a
/// name and a password, and lands the new account on the welcome; a reset asks for a new password, which signs out
/// every other session, and lands on the dashboard.
struct AccountLinkView: View {
    let kind: AccountLinkKind
    let token: String
    let leave: () -> Void
    @Environment(Dashboard.self) private var dashboard
    /// nil while checking.
    @State private var check: LinkCheckResult?
    @State private var tries = 0

    var body: some View {
        Group {
            switch check {
            case nil:
                WelcomeCard { WelcomeHead(title: title, lede: SignInWords.checking).accessibilityIdentifier("checkingLink") }
            case .offline:
                // Look again rather than ask for a new link.
                WelcomeCard {
                    WelcomeHead(title: title)
                    Problem(SignInWords.offline).accessibilityIdentifier("linkError")
                    Button(SignInWords.tryAgain) {
                        check = nil
                        tries += 1
                    }
                    .buttonStyle(.btnPrimary)
                    .accessibilityIdentifier("tryAgain")
                }
            case .bad(let error):
                WelcomeCard {
                    WelcomeHead(title: title)
                    Problem(error).accessibilityIdentifier("linkError")
                    Text(SignInWords.newLink).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    Button(SignInWords.goToSignIn, action: leave)
                        .buttonStyle(.btnPrimary)
                        .accessibilityIdentifier("goToSignIn")
                }
            case .ok(let email):
                LinkForm(kind: kind, token: token, lockedEmail: email)
            case .unchecked:
                LinkForm(kind: kind, token: token, lockedEmail: nil)
            }
        }
        .task(id: tries) {
            guard check == nil else { return }
            guard let client = APIClient.current() else {
                check = .bad("Enter the server address in Profile.")
                return
            }
            check = await AccountLink.check(token, kind: kind) { try await client.checkLink($0) }
        }
    }

    private var title: String { kind == .invite ? SignInWords.createTitle : SignInWords.resetTitle }
}

/// Create your account, or Choose a new password.
private struct LinkForm: View {
    let kind: AccountLinkKind
    let token: String
    let lockedEmail: String?
    @Environment(Dashboard.self) private var dashboard
    @State private var email = ""
    @State private var name = ""
    @State private var password = ""
    @State private var confirm = ""
    /// Pressed once: from then on the fields say what's wrong with them.
    @State private var tried = false
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focus: Field?

    private enum Field { case email, name, password, confirm }

    var body: some View {
        WelcomeCard {
            WelcomeHead(title: kind == .invite ? SignInWords.createTitle : SignInWords.resetTitle,
                        lede: kind == .invite ? AccountLink.inviteLede(token) : SignInWords.resetLede)
            if kind == .invite {
                VStack(alignment: .leading, spacing: 14) {
                    WelcomeField("Email", text: $email, readOnly: lockedEmail != nil, focus: $focus, field: .email, id: "joinEmail")
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .onSubmit { focus = .name }
                    WelcomeField("Name", text: $name, focus: $focus, field: .name, id: "joinName")
                        .textContentType(.givenName)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .onChange(of: name) { _, now in
                            if now.count > AccountLink.maxName { name = String(now.prefix(AccountLink.maxName)) }
                        }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                WelcomeField("Password", text: $password, secure: true, focus: $focus, field: .password, invalid: tooShort, id: "newPassword") {
                    Text(SignInWords.passwordHint).font(.app(.small)).foregroundStyle(Palette.muted)
                    if tooShort { Problem(SignInWords.passwordTooShort) }
                }
                .textContentType(.newPassword)
                .submitLabel(.next)
                .onSubmit { focus = .confirm }
                WelcomeField("Confirm password", text: $confirm, secure: true, focus: $focus, field: .confirm, invalid: mismatch, id: "confirmPassword") {
                    if mismatch { Problem(SignInWords.passwordsDiffer) }
                }
                .textContentType(.newPassword)
                .submitLabel(kind == .invite ? .join : .done)
                .onSubmit(submit)
            }
            if let error { Problem(error).accessibilityIdentifier("formError") }
            WelcomeFoot {
                if kind == .invite {
                    Text(SignInWords.nextSteps).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            } main: {
                Button(action: submit) { Text(busy ? SignInWords.saving : kind == .invite ? SignInWords.createAccount : SignInWords.setPassword) }
                    .buttonStyle(.btnPrimary)
                    .disabled(busy || !hasEmail)
                    .accessibilityIdentifier(kind == .invite ? "createAccount" : "setPassword")
            }
        }
        .onAppear {
            if let lockedEmail { email = lockedEmail }
            focus = kind == .reset ? .password : lockedEmail != nil ? .name : .email
        }
        .keyboardDismissal()
    }

    private var tooShort: Bool { tried && AccountLink.tooShort(password) }
    private var mismatch: Bool { tried && !tooShort && confirm != password }
    private var hasEmail: Bool { kind == .reset || !email.trimmingCharacters(in: .whitespaces).isEmpty }

    private func submit() {
        guard !busy, hasEmail else { return }
        tried = true
        guard !tooShort, !mismatch else {
            focus = tooShort ? .password : .confirm
            return
        }
        focus = nil
        busy = true
        error = nil
        Task {
            do {
                if kind == .invite {
                    try await dashboard.join(code: token, name: name.trimmingCharacters(in: .whitespaces),
                                             email: email.trimmingCharacters(in: .whitespaces), password: password)
                } else {
                    try await dashboard.resetPassword(token: token, password: password)
                }
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
