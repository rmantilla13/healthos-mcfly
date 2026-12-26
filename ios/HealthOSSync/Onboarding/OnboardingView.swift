import SwiftUI

/// The welcome (src/pages/Onboarding.tsx): a new account's three steps, or the same steps again from Body's figure
/// (`.edit`). The shell shows it full screen whenever `dashboard.onboarding` says (Shell/Welcome.swift): for a new
/// account, after any sign-in, until it's done; it goes with a sign-out.
///
/// Each step forward saves the steps it leaves (OnboardingModel), so a relaunch resumes at the step reached. A new
/// account finishes by saving `onboarding: null` and lands on Home; an edit never sends `onboarding`, and goes back to
/// Profile (`dashboard.closeWelcome()`).
struct OnboardingView: View {
    let mode: OnboardingMode
    @Environment(Dashboard.self) private var dashboard
    @State private var model: OnboardingModel?

    var body: some View {
        // A navigation stack, hidden, for the keyboard's Done (the age field's number pad has no return key).
        NavigationStack {
            Group {
                // Only on the signed-in person's own status: one read before they signed in (a save of the last
                // person's that landed after their Sign out) shows nothing until theirs comes.
                if let model, statusIsTheirs {
                    OnboardingSteps(model: model)
                } else {
                    Palette.page.ignoresSafeArea()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        // Built from the person's settings, and again if the status turns out to be someone else's than the one it was
        // built from: never one person's answers on another's welcome, to be saved to their account.
        .onChange(of: person, initial: true) { before, now in
            if model == nil || OnboardingFlow.personChanged(from: before, to: now) { build() }
        }
        .font(.app(.text))
        .tint(Palette.accent)
        .toggleStyle(.appSwitch)
    }

    /// Whose status the welcome reads (nil from servers that don't say).
    private var person: String? { dashboard.status?.user?.id }

    private var statusIsTheirs: Bool { OnboardingFlow.statusIsTheirs(statusUser: person, signedIn: dashboard.account?.id) }

    private func build() {
        let dashboard = dashboard
        let mode = mode
        model = OnboardingModel(mode: mode, settings: dashboard.status?.settings, save: { body, finishing in
            // The last save reads the dashboard again (the web's reload and notifyDataChanged).
            try await dashboard.save(settings: body, reload: finishing).settings
        }, finish: {
            if mode == .edit { dashboard.closeWelcome() } else { dashboard.open(.home) }
        })
    }
}

/// The steps in a line, the figure, and the open step's form. The model is OnboardingView's, above the frame, and the
/// frame is never rebuilt by a fold (P4, P14). Tests draw it on its own, without OnboardingView's navigation stack.
struct OnboardingSteps: View {
    @Bindable var model: OnboardingModel
    @Environment(Dashboard.self) private var dashboard
    @AccessibilityFocusState private var headingFocused: Bool
    /// Goes up for each new step that starts at the top.
    @State private var toTop = 0

    var body: some View {
        WelcomeFrame(spacing: 8, scrollTop: toTop) {
            if model.mode == .edit {
                Button("Close") { dashboard.closeWelcome() }.buttonStyle(.btnPlain).accessibilityIdentifier("welcomeClose")
            } else if dashboard.signOutOffered {
                // Not while a step saves: its answer, landing after the sign-out, would put this person's settings
                // back in memory behind the sign-in screen.
                Button("Sign out") { Task { await dashboard.signOut() } }
                    .buttonStyle(.btnPlain)
                    .disabled(model.busy)
                    .accessibilityIdentifier("welcomeSignOut")
            }
        } content: {
            VStack(spacing: Space.gap) {
                StepLine(step: model.step, furthest: model.furthest, busy: model.busy) { target in Task { await model.go(target) } }
                // The last step is about a group of people, not your figure.
                if model.step != .community { OnboardingFigure(answers: model.answers) }
                WelcomeCard(narrow: false) {
                    WelcomeHead(title: model.step.title, lede: model.step.lede)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                        .accessibilityIdentifier("stepTitle")
                    switch model.step {
                    case .perspective: FigureStep(model: model)
                    case .about: AboutStep(model: model)
                    case .community: ComparisonsStep(model: model)
                    }
                    if let error = model.error { Problem(error).accessibilityIdentifier("stepError") }
                    buttons.disabled(model.busy)
                }
            }
            // A new step starts at the top, and VoiceOver moves to its heading. Sent back for the age by this very
            // move, the age field takes the focus instead (AboutStep), and the page follows it there.
            .onChange(of: model.step) { _, _ in
                toTop += 1
                if !model.takeSentForAge() { headingFocused = true }
            }
        }
        .keyboardDismissal()
    }

    /// Continue and Back together, Skip at the far end; under each other where they don't fit.
    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { forward; back; Spacer(minLength: 0); skip }.fixedSize(horizontal: false, vertical: true)
            WrapLayout(spacing: 12) { forward; back; skip }
        }
    }

    private var forward: some View {
        Button(model.nextTitle) { Task { await model.next() } }.buttonStyle(.btnPrimary).accessibilityIdentifier("stepNext")
    }

    @ViewBuilder private var back: some View {
        if let previous = model.step.previous {
            Button("Back") { Task { await model.go(previous) } }.buttonStyle(.btnPlain).accessibilityIdentifier("stepBack")
        }
    }

    @ViewBuilder private var skip: some View {
        if model.mode == .new {
            Button("Skip") { Task { await model.skip() } }.buttonStyle(.btnPlain).accessibilityIdentifier("stepSkip")
        }
    }
}

/// The three steps side by side under a line, the accent as far as this one; one that's been reached opens again.
private struct StepLine: View {
    let step: OnboardingStep
    let furthest: OnboardingStep
    let busy: Bool
    let open: (OnboardingStep) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(OnboardingStep.allCases) { tab in
                let current = tab == step
                let opens = tab <= furthest && !current
                Button { open(tab) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Rectangle().fill(current || opens ? Palette.accent : Palette.line).frame(height: 3)
                        Text(tab.label)
                            .font(.app(.small))
                            .foregroundStyle(current ? Palette.ink : Palette.muted)
                            .multilineTextAlignment(.leading)
                            .wholeWords(tab.label)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(opens && !busy)
                .accessibilityRemoveTraits(opens && !busy ? [] : .isButton)
                .accessibilityLabel("Step \(tab.rawValue) of 3, \(tab.label)")
                .accessibilityValue(current ? "Current step" : opens ? "" : "Not reached yet")
                .accessibilityAddTraits(current ? .isSelected : [])
                .accessibilityIdentifier("stepTab.\(tab.rawValue)")
            }
        }
        // They stop growing at the first accessibility size, so the three keep one line; VoiceOver reads each.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }
}
