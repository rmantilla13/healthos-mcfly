import Foundation

/// Profile's longer words, as the web writes them (src/pages/Profile.tsx), in one place so a test can check each against
/// that file.
enum ProfileWords {
    // MARK: What shows

    static let trackCycle = "Adds a Cycle page for periods, ovulation tests, symptoms and temperature, with estimates of your next period and fertile window. It finds ovulation from the temperature your Apple Watch or WHOOP takes at night. Ask McFly can read it while this is on."
    static let cycleOn = "Only you can see it, except the phase if you choose to share it with family."
    static let cycleOff = "While this is off, cycle data from Apple Health is still saved, but hidden from every page and from Ask McFly."
    static let nutritionAbout = "Log food here, or read the daily totals a food app (MyFitnessPal, Cronometer, Lose It!, MacroFactor, Yazio) puts in Apple Health. Only you can see it, never your family or an admin. Ask McFly can read as much of it as you choose to see."
    /// What the person sees of their nutrition (NUMBERS).
    static let numbersChoices: [(value: String, title: String, text: String)] = [
        ("all", "Everything", "Calories, protein, carbs, fat, fiber, sugar, sodium and drinks"),
        ("no_energy", "Everything except calories", "The same, with no calories anywhere, Ask McFly included"),
        ("none", "No amounts", "Only what you logged, and when"),
    ]
    static let targetsNote = "Leave one blank for none. A target shows as a plain line on your charts, nothing more, and healthOS never suggests one."
    static let nutritionOff = "While this is off, healthOS doesn't read or keep your food logs."
    /// The web says "from the healthOS iPhone app": on the iPhone, that's this one.
    static let nutritionHosted = "What a food app logs comes in from this iPhone at its next sync."
    static let nutritionMac = "What a food app logs comes in with your next Health export, or from this iPhone at its next sync."

    // MARK: Sharing

    static let familyShare = "Everyone who shares sees each other. While it's off, you see no one and no one sees you."
    static let sharePhase = "One word on your tile (period, follicular or luteal), never dates or logs, and hidden as your next period approaches. They'll know you track your cycle, and looking day after day shows roughly when your period starts."
    static let familySees = "What family sees: last night's sleep, recovery or heart rate variability, today's steps, resting heart rate and training load, the last 30 days of each, and how they compare with your usual."
    static let familyNoAccounts = "Sharing needs an account for each person, and this healthOS runs on this Mac without accounts."

    /// "You share with Ana, Ben and Cleo."; nil when it's no one.
    static func sharingWith(_ names: [String]) -> String? {
        guard let last = names.last else { return nil }
        return "You share with \(names.count == 1 ? last : "\(names.dropLast().joined(separator: ", ")) and \(last)")."
    }

    // MARK: Data

    static let elsewhere = "Check-ins are deleted in [Journal](healthos://journal), results in [Blood records](healthos://labs), measurements in [Body](healthos://body?tab=metabolism), and what Apple Health, NOOP or Fitbit sent in [Integrations](healthos://integrations). WHOOP's readings stay until your account is deleted."
    static let askAdmin = " To delete it, ask your admin."
    static let noAccounts = "This healthOS runs on this Mac without accounts, so there's nothing to sign in to."

    // MARK: Password

    static let passwordMinimum = 10
    static let passwordHint = "At least 10 characters."
    static let passwordsDiffer = "The passwords don't match."
    static let passwordChanged = "Password changed. Other devices are signed out."

    /// When the web's PasswordForm can be sent: a current password, a new one of at least 10 characters, typed the same twice.
    static func passwordReady(current: String, next: String, confirm: String) -> Bool {
        !current.isEmpty && next.count >= passwordMinimum && next == confirm
    }

    // MARK: Export

    static let exportLine = "Your readings and everything you've logged, in one JSON file. Photos and reports are listed, not included."
    static let exportUnreachable = "Couldn't reach healthOS. Check your connection and try again."
    static let exportFailed = "Couldn't prepare your export. Try again in a moment."
    static let exportStopped = "The download stopped before it finished. Try again in a minute."
    /// Not the web's (its own server always has the route): an older server "Change server" points at.
    static let exportNotHere = "This server can't export your data yet. Update healthOS to download it."

    static func exportSaved(_ name: String) -> String { "Saved \(name)." }
}
