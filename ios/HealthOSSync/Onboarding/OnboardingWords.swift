import Foundation

/// The welcome's words, quoted from src/pages/Onboarding.tsx, so the iPhone says what the web says. The steps' own
/// headings are `OnboardingStep` and the answers `Gender.label`. OnboardingTests checks them all against that file.
enum OnboardingWords {
    // Step 1.
    static let body = "3D body"
    static let bodyNote = "Your readings where they're taken"
    static let numbers = "Numbers only"
    static let numbersNote = "Your readings as a list"
    static let photoLater = "You can add a photo later, in Profile. It becomes your picture in the app."
    /// What "Numbers only" looks like, with made-up readings.
    static let example = "An example, not your readings"
    static let exampleRows = [("Sleep", "7 h 42 min"), ("Resting heart rate", "58 bpm"), ("Steps", "8,214")]

    // Step 2.
    static let genderQuestion = "How do you describe yourself?"
    static let genderNote = "Used for your profile and to pick the body you see. It never changes a reading."
    static let showMeAs = "Show me as"
    static let ageLabel = "Your age"
    static let ageError = "Enter your age in whole years."
    static let ageOptional = "You can leave this empty. "
    static var ageNote: String { "It's kept private, and only people aged \(Peers.minAge) and over can compare with people their age." }

    // Step 3.
    static var peersText: String {
        "Compare \(Peers.windowDays)-day averages within your age group, using the same measurement and source. In comparisons, your name, photo and individual readings are never shown to anyone else: others see only group figures."
    }
    static let consentTitle = "Compare me with people my age"
    static var consentText: String {
        "Your \(Peers.windowDays)-day averages count toward the group's median and quartiles. Results need at least \(Peers.minOthers) other participating people and \(Peers.minDays) recorded days per person. You can leave anytime in Profile."
    }
    static let consentNeedsAge = "Add your age on step 2 to take part."
    static var consentAdults: String { "This is for people aged \(Peers.minAge) and over." }
    static let peersNote = "You see which quarter of this healthOS group your average sits in. Sitting higher in the group does not necessarily mean better health. No public profiles or global health scores."
}
