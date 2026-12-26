import SwiftUI

// What each of the welcome's three steps asks (src/pages/Onboarding.tsx), and the picture beside it.

/// What the answers show: the 3D body, or for "Numbers only" an example of the list.
struct OnboardingFigure: View {
    let answers: OnboardingAnswers

    var body: some View {
        if answers.perspective == .stats {
            Panel {
                VStack(alignment: .leading, spacing: 0) {
                    Text(OnboardingWords.example).font(.app(.small)).foregroundStyle(Palette.muted)
                    ForEach(OnboardingWords.exampleRows, id: \.0) { name, value in
                        if name != OnboardingWords.exampleRows[0].0 { Hairline() }
                        PanelRow(name) { Text(value).font(.app(.text, weight: .medium)) }
                    }
                }
            }
        } else {
            // shortcut: 28% of the web's window height, 180 to 260, is one height here that suits every iPhone.
            BodyMap(variant: OnboardingFlow.figureOf(answers)).frame(height: 220)
        }
    }
}

/// Step 1: the 3D body, or numbers only.
struct FigureStep: View {
    let model: OnboardingModel

    var body: some View {
        FigureChoices(bodyOn: model.answers.perspective != .stats) { model.seeBody($0) }
        Text(OnboardingWords.photoLater).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// How the person sees themselves: here and in Profile.
struct FigureChoices: View {
    let bodyOn: Bool
    let choose: (_ body: Bool) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ChoiceCard(OnboardingWords.body, subtitle: OnboardingWords.bodyNote, icon: "figure.stand", isOn: bodyOn) { choose(true) }
                .accessibilityIdentifier("figure.body")
            ChoiceCard(OnboardingWords.numbers, subtitle: OnboardingWords.numbersNote, icon: "tablecells", isOn: !bodyOn) { choose(false) }
                .accessibilityIdentifier("figure.numbers")
        }
    }
}

/// Step 2: how you describe yourself, which body to show when that doesn't say, and your age.
struct AboutStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var ageFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let answers = model.answers
        VStack(alignment: .leading, spacing: 6) {
            Text(OnboardingWords.genderQuestion).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                ForEach(Gender.allCases) { gender in
                    ChoiceCard(gender.label, isOn: answers.gender == gender) { model.answers.gender = gender }
                        .accessibilityIdentifier("gender.\(gender.rawValue)")
                }
            }
            Text(OnboardingWords.genderNote).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        if OnboardingFlow.choosesFigure(answers.gender), answers.perspective != .stats {
            WrapLayout(spacing: 12) {
                Text(OnboardingWords.showMeAs).foregroundStyle(Palette.ink).accessibilityHidden(true)
                Segmented(OnboardingWords.showMeAs, value: Binding(get: { OnboardingFlow.figureOf(model.answers) }, set: { model.answers.figure = $0 }),
                          options: [.init(value: FigureVariant.woman, label: "Woman"), .init(value: .man, label: "Man")])
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            Text(OnboardingWords.ageLabel).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).accessibilityHidden(true)
            TextField(OnboardingWords.ageLabel, text: Binding(get: { model.answers.age }, set: { model.setAge($0) }), prompt: Text(""))
                .keyboardType(.numberPad)
                .focused($ageFocused)
                .inputBox(problem: model.ageError)
                .accessibilityHint(model.ageError ? OnboardingWords.ageError : ageHint)
                .accessibilityIdentifier("age")
                // The number pad has no return key: on iPhone Duo (iOS 27.1) its Done sits here, beside the field.
                .duoFieldDone(ageFocused)
            Text(ageHint).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            if model.ageError { Problem(OnboardingWords.ageError).accessibilityIdentifier("ageError") }
        }
        .onChange(of: model.focusAge, initial: true) { _, now in
            guard now else { return }
            model.focusAge = false
            // Once the step is on screen, so the field can take it.
            Task { @MainActor in ageFocused = true }
        }
    }

    private var ageHint: String { (model.saved?.age == nil ? OnboardingWords.ageOptional : "") + OnboardingWords.ageNote }
}

/// Step 3: what comparing with people your age is, and the switch. The numbers are the server's (`Peers`).
struct ComparisonsStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        let age = OnboardingFlow.parseAge(model.answers.age)
        let adult = OnboardingFlow.canJoinPeers(age)
        Text(OnboardingWords.peersText).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        // Off until the person turns it on: sharing in a comparison is their choice, never a default.
        ProfileSwitch(OnboardingWords.consentTitle, strong: adult ? nil : age == nil ? OnboardingWords.consentNeedsAge : OnboardingWords.consentAdults,
                      text: OnboardingWords.consentText, isOn: Binding(get: { adult && model.answers.peer }, set: { model.answers.peer = $0 }))
            .disabled(!adult)
            .accessibilityIdentifier("peerConsent")
        Text(OnboardingWords.peersNote).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }
}
