import Foundation

// The rules and words of the way to log (src/pages/NutritionChat.tsx), apart from the views so tests can check them against
// the web's. What's typed, spoken or photographed is in memory only (FoodDayModel), as privacy.html promises.

/// A date and time to log at ("2026-10-23", "12:00").
struct FoodMoment: Equatable {
    let date: String
    let time: String
}

enum NutritionChat {
    /// The server's limit on a description (server/estimate.ts MAX_DESCRIPTION), counted as the web counts it.
    static let maxDescription = 1000

    /// What a person typed, as one line: runs of spaces and line breaks become one space.
    static func words(_ text: String) -> String {
        text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The first `limit` UTF-16 units of `s` (JavaScript's slice), never splitting a character.
    static func prefix(_ s: String, utf16 limit: Int) -> String {
        guard s.utf16.count > limit else { return s }
        var count = 0
        var out = ""
        for ch in s {
            let n = String(ch).utf16.count
            if count + n > limit { break }
            count += n
            out.append(ch)
        }
        return out
    }

    /// A correction as one description: what the estimate was made from, then what to change, within the server's limit.
    static func corrected(_ previous: String, _ correction: String) -> String {
        if correction.isEmpty { return prefix(previous, utf16: maxDescription) }
        if previous.isEmpty { return prefix(correction, utf16: maxDescription) }
        let tail = ". Correction: \(correction)"
        let head = previous.replacing(/[\s.]+$/, with: "")
        return tail.utf16.count >= maxDescription ? prefix(correction, utf16: maxDescription) : prefix(head, utf16: maxDescription - tail.utf16.count) + tail
    }

    /// "Greek yogurt (1 cup (245 g))", or the name alone.
    static func itemText(_ d: FoodEntry) -> String { d.portion.isEmpty ? d.name : "\(d.name) (\(d.portion))" }

    /// Where something added goes: the day viewed, now on today, midday on a past day. Worked out when it's added,
    /// so a page left open since breakfast doesn't log lunch at breakfast time.
    static func when(viewing: String, today: String, now: Date = Date(), zone: TimeZone) -> FoodMoment {
        FoodMoment(date: viewing, time: viewing == today ? FoodBody.time(now, in: zone) : "12:00")
    }

    // MARK: Under the composer

    /// The company a photo and words go to for an estimate, and the name its key goes by in Profile (COMPANY, KEY
    /// in src/pages/NutritionChat.tsx). A provider this build doesn't know goes by its own name, never another's.
    static func company(_ provider: String) -> String { ["anthropic": "Anthropic", "openai": "OpenAI", "gemini": "Google"][provider] ?? provider }
    static func keyLabel(_ provider: String) -> String { ["anthropic": "Claude", "openai": "OpenAI", "gemini": "Gemini"][provider] ?? provider }

    /// Under the composer: what McFly does, who reads the words and photos, and whose key or question it takes. nil while
    /// it can't estimate here. A server that doesn't say who reads them had only Claude.
    static func hint(can: FoodLog.Can?, mode: NutritionMode) -> String? {
        guard let can, can.estimate else { return nil }
        let provider = can.estimateProvider ?? "anthropic"
        return "McFly \(mode.showsAmounts ? "works out the amounts" : "makes a list of what it was"), and nothing is saved until you check it."
            + (mode.showsAmounts ? " A few words about oil, sauces or portion size help most." : "")
            + " Your words and photos go to \(company(provider)) for that, and healthOS doesn't keep them. "
            + (can.estimateSource == "own" ? "It uses your own \(keyLabel(provider)) key." : "Each one counts as a McFly question.")
            // Hold to talk sends the recording to OpenAI to be written down, whoever reads the words after that.
            + (can.voice == true && provider != "openai" ? " OpenAI writes down what you say first." : "")
    }

    /// What an OpenAI key would add, its first words a link to Profile's sheet for it: only where a person can bring one, and
    /// something is missing. nil until both the food log's `can` and GET /api/ai are known.
    static func keyLine(can: FoodLog.Can?, byok: Bool?) -> String? {
        guard let can, byok == true, !(can.estimate && can.voice == true) else { return nil }
        return "[Add your OpenAI key](healthos://profile?connect=openai) "
            + (can.estimate ? "to say it out loud instead." : "and McFly can work out the amounts from your words, your voice or a photo.")
    }

    /// The words are a barcode's digits (Composer in NutritionChat.tsx).
    static func isBarcode(_ words: String) -> Bool { words.wholeMatch(of: /[\d\s-]{8,}/) != nil }
}
