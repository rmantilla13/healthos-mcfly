import Foundation
import Observation

// The rules behind the welcome (src/pages/onboardingFlow.ts, and the page's go() and skip() in Onboarding.tsx), kept
// apart from the views so they can be tested without a screen: where a person starts, what each step saves, and what a
// step tab that jumps ahead saves. OnboardingTests checks them against the web's own tests and its file.

/// How a person describes themselves (shared/types.ts Gender). Never used for health calculations (that's `sex`).
enum Gender: String, CaseIterable, Identifiable {
    case woman, man, nonbinary, unsaid
    var id: String { rawValue }

    /// Step 2's choices (GENDERS).
    var label: String {
        switch self {
        case .woman: "Woman"
        case .man: "Man"
        case .nonbinary: "Non-binary"
        case .unsaid: "Prefer not to say"
        }
    }
}

/// One of the three steps (shared/types.ts OnboardingStep).
enum OnboardingStep: Int, CaseIterable, Comparable, Identifiable {
    case perspective = 1, about = 2, community = 3
    var id: Int { rawValue }

    static func < (a: OnboardingStep, b: OnboardingStep) -> Bool { a.rawValue < b.rawValue }

    /// The step's name in the line at the top, its heading and its lede (STEPS in Onboarding.tsx).
    var label: String {
        switch self {
        case .perspective: "Your figure"
        case .about: "About you"
        case .community: "Comparisons"
        }
    }

    var title: String {
        switch self {
        case .perspective: "How would you like to see yourself?"
        case .about: "A little about you"
        case .community: "Compare with people your age"
        }
    }

    var lede: String {
        switch self {
        case .perspective: "This is what Home and Body show. You can change it anytime in Profile."
        case .about: "You can change these anytime in Profile."
        case .community: "Taking part is up to you. It's off until you turn it on."
        }
    }

    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }
}

/// Everything the three steps ask, held while the person moves between them (Answers).
struct OnboardingAnswers: Equatable {
    var perspective: Perspective = .portrait
    var gender: Gender?
    var figure: FigureVariant?
    /// As typed: digits only, up to three.
    var age = ""
    var peer = false
}

enum OnboardingFlow {
    /// A new account resumes at the step it reached (a relaunch keeps its place); editing always starts at the first.
    static func startStep(onboarding: Int?, mode: OnboardingMode) -> OnboardingStep {
        if mode == .edit { return .perspective }
        let step = onboarding ?? 1
        return step == 2 || step == 3 ? OnboardingStep(rawValue: step)! : .perspective
    }

    /// What the steps show first: the person's settings as they are (a new account has the server's defaults), and the
    /// defaults for anything an older server doesn't send.
    static func answers(from s: ServerStatus.Settings?) -> OnboardingAnswers {
        OnboardingAnswers(perspective: Perspective.of(s),
                          gender: s?.gender.flatMap(Gender.init(rawValue:)),
                          figure: s?.figure.flatMap(FigureVariant.init(rawValue:)),
                          age: s?.age.map(String.init) ?? "",
                          peer: s?.peerComparison == true)
    }

    /// The age as typed, when it's a whole number of years the server takes (1–120); otherwise nil. ASCII digits only,
    /// as the web's \d.
    static func parseAge(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard (1...3).contains(t.count), t.allSatisfy({ ("0"..."9").contains($0) }), let n = Int(t) else { return nil }
        return (1...120).contains(n) ? n : nil
    }

    /// What the age field keeps of what's typed or pasted: its ASCII digits, three at most.
    static func ageInput(_ text: String) -> String {
        String(text.filter { ("0"..."9").contains($0) }.prefix(3))
    }

    static func canJoinPeers(_ age: Int?) -> Bool { (age ?? 0) >= Peers.minAge }

    /// Woman and Man show their own digital human; anyone else picks one (the man until they do).
    static func choosesFigure(_ g: Gender?) -> Bool { g == .nonbinary || g == .unsaid }

    static func figureOf(gender: Gender?, figure: FigureVariant?) -> FigureVariant {
        switch gender {
        case .woman: .woman
        case .man: .man
        default: figure ?? .man
        }
    }

    static func figureOf(_ a: OnboardingAnswers) -> FigureVariant { figureOf(gender: a.gender, figure: a.figure) }

    /// PUT /api/settings for leaving a step forward: that step's answers and, for a new account, the step it moves on
    /// to (null finishes). Editing from Profile never touches the onboarding marker. A JSON null is `NSNull()`.
    static func stepSave(_ step: OnboardingStep, _ a: OnboardingAnswers, mode: OnboardingMode, to: OnboardingStep?) -> [String: Any] {
        var body: [String: Any] = [:]
        switch step {
        case .perspective:
            body["perspective"] = a.perspective.rawValue
        case .about:
            // Woman and Man follow their gender, so a figure picked for another answer earlier doesn't stick. No
            // answer leaves both as they are.
            if let gender = a.gender {
                body["gender"] = gender.rawValue
                body["figure"] = choosesFigure(gender) ? a.figure.map { $0.rawValue as Any } ?? NSNull() : NSNull()
            }
            // The page asks again for an age it can't read. One left empty isn't sent: a null would delete the one
            // that's saved.
            if let age = parseAge(a.age) { body["age"] = age }
        case .community:
            // Only ever on with an adult age: someone who went back and changed it never sends a switch the server
            // refuses.
            body["peerComparison"] = a.peer && canJoinPeers(parseAge(a.age))
        }
        if mode == .new { body["onboarding"] = to.map { $0.rawValue as Any } ?? NSNull() }
        return body
    }

    /// The steps a move forward leaves behind: from the one open up to the one it opens (all of them, to finish).
    static func stepsLeft(from: OnboardingStep, to: OnboardingStep?) -> [OnboardingStep] {
        let end = to?.rawValue ?? 4
        return (from.rawValue..<max(from.rawValue, end)).compactMap(OnboardingStep.init(rawValue:))
    }

    /// The one PUT for moving forward, by Continue or a step tab: every step left behind, merged. A tab can jump past a
    /// step whose answers were changed and not saved (Back saves nothing), and they'd be lost, or a stale age would
    /// switch peer comparisons off. The page checks the age first whenever step 2 is among them.
    static func forwardSave(from: OnboardingStep, _ a: OnboardingAnswers, mode: OnboardingMode, to: OnboardingStep?) -> [String: Any] {
        stepsLeft(from: from, to: to).reduce(into: [:]) { body, step in
            body.merge(stepSave(step, a, mode: mode, to: to)) { _, new in new }
        }
    }

    /// Whether the status on hand is the signed-in person's, as far as the app can tell: the account /auth/me named
    /// and the status's user agree, or one of them isn't known (servers without accounts, older ones). A status left
    /// from someone signed out before (a save that answered after their Sign out) names them, not who's signed in now.
    static func statusIsTheirs(statusUser: String?, signedIn: String?) -> Bool {
        guard let statusUser, let signedIn else { return true }
        return statusUser == signedIn
    }

    /// The status now names someone else than the one the welcome was built for: build it again. A person the server
    /// didn't name before, or no longer names, isn't a change.
    static func personChanged(from before: String?, to now: String?) -> Bool {
        guard let before, let now else { return false }
        return before != now
    }
}

/// The welcome's state as the page holds it (Onboarding.tsx): the step open, the furthest reached, the answers, what's
/// saved, and the one request on its way. `save` is PUT /api/settings, answering with the settings as they are now (the
/// last one, finishing, reads the dashboard again); `finish` leaves the welcome. Tests pass their own.
@MainActor
@Observable
final class OnboardingModel {
    let mode: OnboardingMode
    private(set) var step: OnboardingStep
    /// The furthest step reached: every one up to it opens again. Editing has every answer already.
    private(set) var furthest: OnboardingStep
    /// The person's settings as last saved.
    private(set) var saved: ServerStatus.Settings?
    var answers: OnboardingAnswers
    private(set) var busy = false
    /// The server's refusal, in its words.
    private(set) var error: String?
    /// Step 2's age isn't a whole number of years, or one that was saved is now empty.
    private(set) var ageError = false
    /// The age field takes the focus.
    var focusAge = false
    /// This move opens step 2 only to ask for its age: VoiceOver goes to the age field, not the heading. Taken once by
    /// the page (`takeSentForAge`), so an age error left from before never stops a later step opening at its heading.
    private var sentForAge = false

    @ObservationIgnored private let save: ([String: Any], _ finishing: Bool) async throws -> ServerStatus.Settings?
    @ObservationIgnored private let finish: () -> Void

    init(mode: OnboardingMode, settings: ServerStatus.Settings?,
         save: @escaping ([String: Any], _ finishing: Bool) async throws -> ServerStatus.Settings?, finish: @escaping () -> Void) {
        self.mode = mode
        let start = OnboardingFlow.startStep(onboarding: settings?.onboarding, mode: mode)
        step = start
        furthest = mode == .edit ? .community : start
        saved = settings
        answers = OnboardingFlow.answers(from: settings)
        self.save = save
        self.finish = finish
    }

    /// The main button's words.
    var nextTitle: String {
        if busy { return "Saving…" }
        if step != .community { return "Continue" }
        return mode == .edit ? "Save changes" : "Finish"
    }

    /// Continue, or finish on the last step.
    func next() async { await go(step.next) }

    /// Going back keeps what's chosen here (saved when the person moves forward again); going forward saves every step
    /// it leaves behind in one go, so one opened from the line at the top still saves step 2's answers. With an age that
    /// can't be read, or one that was saved and is now empty, it gets no further than step 2, which asks for it.
    func go(_ target: OnboardingStep?) async {
        guard !busy, target != step else { return }
        error = nil
        if let target, target < step {
            step = target
            return
        }
        var to = target
        if OnboardingFlow.stepsLeft(from: step, to: to).contains(.about), OnboardingFlow.parseAge(answers.age) == nil,
           !answers.age.isEmpty || saved?.age != nil {
            ageError = true
            if step == .about {
                focusAge = true
                return
            }
            sentForAge = true
            to = .about
        }
        await save(OnboardingFlow.forwardSave(from: step, answers, mode: mode, to: to), opening: to)
    }

    /// On without saving this step: what was chosen on it goes back to what's saved.
    func skip() async {
        guard !busy else { return }
        error = nil
        ageError = false
        let was = OnboardingFlow.answers(from: saved)
        let left = step
        guard await save(["onboarding": left.next.map { $0.rawValue as Any } ?? NSNull()], opening: left.next) else { return }
        switch left {
        case .perspective: answers.perspective = was.perspective
        case .about: (answers.gender, answers.figure, answers.age) = (was.gender, was.figure, was.age)
        case .community: answers.peer = was.peer
        }
    }

    /// Saves, then opens `to`, or finishes when there's no step left. Whether it was saved.
    @discardableResult
    private func save(_ body: [String: Any], opening to: OnboardingStep?) async -> Bool {
        busy = true
        do {
            if let now = try await save(body, to == nil) { saved = now }
        } catch {
            busy = false
            if !(error is CancellationError) { self.error = error.localizedDescription }
            return false
        }
        guard let to else {
            // A new account lands on Home; editing goes back to Profile. Busy stays on until the welcome has gone.
            finish()
            return true
        }
        busy = false
        focusAge = sentForAge
        step = to
        furthest = max(furthest, to)
        return true
    }

    /// Whether the step just opened was opened to ask for the age, once: the page reads it as each step opens.
    func takeSentForAge() -> Bool {
        defer { sentForAge = false }
        return sentForAge
    }

    /// Step 1's choice: numbers only, or the 3D body (which keeps the older "digital" for someone who had it).
    func seeBody(_ body: Bool) {
        answers.perspective = !body ? .stats : Perspective.of(saved) == .digital ? .digital : .portrait
    }

    /// The age as typed: under 18, taking part is off, so the switch on the next step starts off if the age goes back up.
    func setAge(_ text: String) {
        let age = OnboardingFlow.ageInput(text)
        let n = OnboardingFlow.parseAge(age)
        if n != nil || (age.isEmpty && saved?.age == nil) { ageError = false }
        answers.age = age
        if let n, n < Peers.minAge { answers.peer = false }
    }
}
