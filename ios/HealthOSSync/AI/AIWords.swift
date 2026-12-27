import Foundation

// The words and rules of the two key sheets, ported from src/components/ai/AiSheets.tsx so they can be tested against
// the web's own file: what Ask McFly uses now, where a question goes, what runs while no key is connected, what the
// server last saw of a stored key, and which button the "Who answers Ask McFly" sheet offers. No key ever passes through here: only
// a provider, its last four characters and the model the person typed.

/// One of the providers a person can connect a key for (shared/ai.ts AI_PROVIDERS), in the web's order.
enum AIProvider: String, CaseIterable, Identifiable {
    case openai, anthropic, gemini

    var id: String { rawValue }

    /// The name people know it by (LABEL in AiSheets.tsx).
    var label: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Claude"
        case .gemini: "Gemini"
        }
    }

    /// Who receives the questions (COMPANY in AiSheets.tsx).
    var company: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google"
        }
    }

    /// A provider's name for a provider id the server sent; the id as it is for one this app doesn't know.
    static func label(_ id: String?) -> String? {
        guard let id else { return nil }
        return AIProvider(rawValue: id)?.label ?? id
    }
}

/// Who answers Ask McFly, as the Chatbot sheet chooses it (shared/ai.ts ChatChoice): a provider on the person's own
/// key, or "shared", the server's Claude.
enum ChatChoice: Hashable, Identifiable {
    case shared
    case own(AIProvider)

    init?(_ raw: String) {
        if raw == "shared" { self = .shared }
        else if let p = AIProvider(rawValue: raw) { self = .own(p) }
        else { return nil }
    }

    var raw: String {
        switch self {
        case .shared: "shared"
        case .own(let p): p.rawValue
        }
    }

    var id: String { raw }

    var provider: AIProvider? {
        if case .own(let p) = self { return p }
        return nil
    }
}

enum AIWords {
    /// AiSheets.tsx NOT_HERE.
    static let notHere = ServerWords.keysNotHere
    static let ask = "Ask whoever runs this healthOS to set it up."

    /// What the server last saw of a stored key, by its kind (PROBLEM in AiSheets.tsx). nil for a kind this app
    /// doesn't know.
    static func problem(_ kind: String?) -> String? {
        switch kind {
        case "auth": "This key didn't work the last time it was used. Replace it, or check it with the provider."
        case "quota": "Its account was out of credit the last time it was used."
        case "unreadable": "This key can't be read any more, because the server's data key changed. Paste it again."
        default: nil
        }
    }

    /// What Ask McFly uses right now (usingLine).
    static func using(_ s: AiStatus) -> String {
        guard let chat = s.chat else { return s.byok ? ServerWords.mcflyNeedsKey : ServerWords.mcflyNotOnServer }
        if chat.source == "shared" { return "Using healthOS's shared Claude" }
        let last4 = s.key(chat.provider)?.last4
        return "Using your \(AIProvider.label(chat.provider) ?? chat.provider) key\(last4.map { " ending \($0)" } ?? "")"
    }

    /// Where a question goes on each choice (whereLine).
    static func whereQuestionsGo(_ pick: ChatChoice) -> String {
        switch pick {
        case .shared:
            "Your questions, and the data McFly reads to answer them, go to Anthropic on healthOS's key, within the daily question limit."
        case .own(let p):
            "Your questions, and the data McFly reads to answer them, go to \(p.company) on your key, under your own agreement with them. They don't count toward healthOS's daily limit."
        }
    }

    static let geminiTip = "Use a paid-tier key: Google may use free-tier content to improve its products."
    static let sharedAnswers = "Ask McFly answers with healthOS's shared Claude, within its daily question limit."

    /// What reads meals, and what voice notes and portraits run on, in a few words each (runsOn).
    static func runsOn(_ s: AiStatus) -> (meals: String, voice: String, portraits: String) {
        let openai = { (on: Bool) in !on ? (s.byok ? "Needs an OpenAI key" : "Not set up") : s.key("openai") != nil ? "Your OpenAI key" : "This server's OpenAI key" }
        let meals = s.estimate.map { $0.source == "shared" ? "healthOS's shared Claude" : "Your \(AIProvider.label($0.provider) ?? $0.provider) key" }
        return (meals ?? (s.byok ? "Needs an OpenAI or Claude key" : "Not set up"), openai(s.voice), openai(s.portraits))
    }

    /// Under a stored key: "Added Dec 3, last used yesterday".
    static func added(_ key: AiStatus.Key, today: String = Day.of(Date())) -> String? {
        func ago(_ ms: Double) -> String {
            let words = Fmt.relativeDay(Day.of(Date(timeIntervalSince1970: ms / 1000)), today: today)
            return ["Today", "Yesterday"].contains(words) ? words.lowercased() : words
        }
        return key.addedAt.map { "Added \(ago($0))\(key.lastUsedAt.map { ", last used \(ago($0))" } ?? "")" }
    }

    /// What removing a key does to Ask McFly, when that key answers it. `too` on the OpenAI sheet, whose key is first
    /// of all for meals, voice notes and portraits.
    static func removing(_ provider: AIProvider, _ s: AiStatus, too: Bool = false) -> String {
        let consequence: String = if s.inUse != .own(provider) { "" }
        else if s.shared { "Ask McFly goes back to healthOS's shared Claude\(too ? " too" : ""). " }
        else { "Ask McFly stops\(too ? " too," : "") until you connect a key. " }
        return consequence + "You can connect it again any time."
    }

    // MARK: The OpenAI sheet's words

    static let openAILede = "For meal photos and descriptions, voice notes and portraits."
    static let openAIConnected = "Connected. Meals, voice notes and portraits now use your OpenAI key."
    static let openAIWhere = "Meal photos, descriptions and voice notes go to OpenAI on your key, for that one request, and aren't kept by healthOS. On your key they don't count toward healthOS's daily limits."

    /// What already works without this key, so nobody thinks they need it for that; nil when nothing does.
    static func meanwhile(_ s: AiStatus) -> String? {
        let on = runsOn(s)
        let now = [s.estimate == nil ? nil : "meals use \(on.meals)", s.voice ? "voice notes and portraits use \(on.voice)" : nil].compactMap { $0 }
        guard !now.isEmpty else { return nil }
        return "For now, \(now.joined(separator: ", and "))."
            .replacingOccurrences(of: "use Your ", with: "use your ").replacingOccurrences(of: "use This ", with: "use this ")
    }

    static func openAIPortraits(connected: Bool, serverPortraits: Bool) -> String {
        "Portrait photos stay in your account, where only you can see them. One goes to OpenAI only when you make a portrait"
            + (connected || !serverPortraits ? ", on your key." : ": on this server's key until you connect yours.")
    }

    static func openAIForMcFly(connected: Bool) -> String {
        connected ? "To use this key for Ask McFly too, choose OpenAI under \"Change who answers\"." : "You can use the same key for Ask McFly afterwards."
    }
}

extension AiStatus {
    /// The one that answers Ask McFly now, if any does (inUse).
    var inUse: ChatChoice? { chat?.source == "shared" ? .shared : chat.flatMap { ChatChoice($0.provider) } }
}

/// The Chatbot sheet's state, as ChatbotSheet keeps it on the web: the choice on screen, the key and model typed, and
/// whether a stored key is being replaced. Pure, so the web's rules are tested on their own. The key typed lives only
/// in the sheet's memory, and goes when a save succeeds or the sheet closes.
struct ChatbotForm: Equatable {
    var pick: ChatChoice?
    var key = ""
    var model = ""
    var replacing = false

    /// What the sheet opens on: what answers now, else the first provider.
    static func opening(_ s: AiStatus) -> ChatChoice { s.inUse ?? .own(.openai) }

    /// Choosing starts over: nothing typed, the stored key's model.
    mutating func choose(_ p: ChatChoice, _ s: AiStatus?) {
        pick = p
        settle()
        model = p.provider.flatMap { s?.key($0.rawValue)?.model } ?? ""
    }

    /// After a save or a removal went through, or "Keep the key you have".
    mutating func settle() {
        key = ""
        replacing = false
    }

    func stored(_ s: AiStatus) -> AiStatus.Key? { pick?.provider.flatMap { s.key($0.rawValue) } }
    /// A key is typed for this provider: none is stored yet, or it's being replaced.
    func entering(_ s: AiStatus) -> Bool { pick?.provider != nil && (stored(s) == nil || replacing) }
    func modelChanged(_ s: AiStatus) -> Bool { pick?.provider != nil && Self.trimmed(model) != (stored(s)?.model ?? "") }
    func isCurrent(_ s: AiStatus) -> Bool { pick == s.inUse }
    var keyTyped: Bool { !Self.trimmed(key).isEmpty }

    /// The button that saves: its words, and whether it can be pressed. nil when there's nothing it could do.
    func primary(_ s: AiStatus, busy: Bool) -> (title: String, enabled: Bool)? {
        guard let pick else { return nil }
        if entering(s), case .own(let p) = pick { return (busy ? "Checking with \(p.label)…" : "Check and save key", !busy && keyTyped) }
        guard isCurrent(s) else { return (pick.provider.map { "Use \($0.label)" } ?? "Use the shared Claude", !busy) }
        return pick == .shared ? nil : ("Save changes", !busy && modelChanged(s))
    }

    /// One request of a save, in order; the last one answers with the status the sheet shows.
    enum Step: Equatable {
        /// PUT /ai/keys/:provider. `key` nil changes only the stored key's model; `model` nil is the default.
        case putKey(AIProvider, key: String?, model: String?)
        /// PUT /ai/chat.
        case useChat(ChatChoice)
    }

    /// What pressing the main button sends, and the note shown once it went through; nil when there's nothing to send.
    func save(_ s: AiStatus) -> (steps: [Step], done: String)? {
        guard let pick else { return nil }
        guard case .own(let p) = pick else { return ([.useChat(.shared)], "Ask McFly now uses healthOS's shared Claude.") }
        let model = Self.trimmed(self.model).isEmpty ? nil : Self.trimmed(self.model)
        let uses = "Ask McFly now uses your \(p.label) key."
        if entering(s) { return keyTyped ? ([.putKey(p, key: Self.trimmed(key), model: model), .useChat(pick)], uses) : nil }
        return ((modelChanged(s) ? [.putKey(p, key: nil, model: model)] : []) + [.useChat(pick)], isCurrent(s) ? "Saved." : uses)
    }

    static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
}
