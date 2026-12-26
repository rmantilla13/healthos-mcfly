import Foundation
import Observation

// The Journal page's state (src/pages/Journal.tsx): the check-ins read, the draft and what a save or a delete did. It's
// all in memory, for the page on screen: never kept on disk, never logged, and gone with the page. The web keeps an
// unsaved draft in its tab (sessionStorage); the iPhone keeps it only while the page is open (privacy.html).

/// The page's words, as the web writes them (a test reads them in src/pages/Journal.tsx).
enum JournalWords {
    static let title = "How are you feeling today?"
    static let sub = "A few words, and a mood if you like. Only you can see your journal."
    static let moods = "How you feel, if you'd like to say"
    static let box = "Your check-in"
    static let placeholder = "A thought, a feeling, a little context."
    static let save = "Save check-in"
    static let saving = "Saving…"
    static let saved = "Saved. Only you can see this."
    static let stillHere = "Your check-in is still here."
    static let moodTitle = "Your mood, last \(JournalText.recentDays) days"
    static let noMoods = "Choose a mood when you write, and it shows here day by day."
    static let history = "Earlier check-ins"
    static let empty = "Your journal is empty. Write your first check-in above."
    /// The open Duo's split, where the composer is beside the check-ins (leading, so no "left" or "right" either).
    static let emptyBeside = "Your journal is empty. Write your first check-in."
    static let noneRecent = "No check-ins in the last \(JournalText.recentDays) days."
    static let showEarlier = "Show earlier check-ins"
    static let loading = "Loading…"
    static let moreFailed = "Couldn't load your earlier check-ins. Try again."
    static let privacy = "Your journal is private. It isn't shared on the Family board, in peer comparisons, or with Ask McFly."
    static let deleteAll = "Delete all check-ins"
    static let deleteAllAsk = "Delete every check-in in your journal?"
    static let noUndoAll = "This can't be undone."
    static let edit = "Edit"
    static let delete = "Delete check-in"
    static let noUndo = "It can't be undone."
    static let saveChanges = "Save changes"
    static let writeAFew = "Write a few words, or delete the check-in instead."
    static func editTitle(_ when: String) -> String { "Check-in from \(when)" }
    static func deleteAsk(_ when: String) -> String { "Delete the check-in from \(when)?" }
    static func editLabel(_ when: String) -> String { "Edit the check-in from \(when)" }
    static func moodFor(_ when: String) -> String { "Mood for the check-in from \(when)" }
    static func boxFor(_ when: String) -> String { "The check-in from \(when)" }
    /// The iPhone's own: a server older than the journal (its catch-all 404) has none to show.
    static let notHere = "This server doesn't have a journal yet."

    /// "Each mark is one check-in, most often Good and Okay." Three or more tied say nothing.
    static func marks(_ moods: [Mood]) -> String {
        let counts = Mood.allCases.map { mood in (mood, moods.filter { $0 == mood }.count) }
        let most = counts.map(\.1).max() ?? 0, top = counts.filter { $0.1 == most }.map(\.0.label)
        return "Each mark is one check-in\(most > 1 && top.count < 3 ? ", most often \(top.joined(separator: " and "))" : "")."
    }
}

/// The web's rules for the words and the times a check-in shows.
enum JournalText {
    /// Past this many characters, the box says how many are left (COUNT_FROM).
    static let countFrom = 3500
    /// The first read: the last 90 days. "Show earlier check-ins" reads the rest, ten years, the server's most.
    static let recentDays = 90
    static let allDays = 3650

    /// A check-in's length as the server counts it (JavaScript's `.length`: UTF-16 units), so an emoji counts two.
    static func length(_ text: String) -> Int { text.utf16.count }

    /// The words cut to the server's limit (the web's maxLength), never through the middle of a character.
    static func clamp(_ text: String, to limit: Int = JournalLimits.maxChars) -> String {
        guard length(text) > limit else { return text }
        var out = ""
        var used = 0
        for character in text {
            let units = character.utf16.count
            if used + units > limit { break }
            out.append(character)
            used += units
        }
        return out
    }

    /// "500 characters left", once fewer than 500 are (nil before).
    static func left(_ text: String, locale: Locale = .current) -> String? {
        let left = JournalLimits.maxChars - length(text)
        guard left <= JournalLimits.maxChars - countFrom else { return nil }
        return "\(left.formatted(.number.locale(locale))) \(left == 1 ? "character" : "characters") left"
    }

    /// Today, Yesterday, or "Mon, Oct 19" (with the year when it isn't this year), against the person's own today.
    static func day(_ date: String, today: String) -> String {
        switch Fmt.daysBetween(date, today) {
        case 0: "Today"
        case 1: "Yesterday"
        default: Fmt.longDate(date)
        }
    }

    /// A check-in inside a sentence: "today at 9:41 PM", "Mon, Oct 19 at 8:05 AM".
    static func when(_ entry: JournalEntry, today: String) -> String {
        let day = day(entry.date, today: today)
        return "\(day == "Today" || day == "Yesterday" ? day.lowercased() : day) at \(Fmt.clockTime(entry.time))"
    }

    /// The check-ins by day, in the order they came (newest first).
    static func days(_ entries: [JournalEntry]) -> [(date: String, entries: [JournalEntry])] {
        var out: [(date: String, entries: [JournalEntry])] = []
        for entry in entries {
            if out.last?.date == entry.date { out[out.count - 1].entries.append(entry) } else { out.append((entry.date, [entry])) }
        }
        return out
    }
}

/// A link to the Journal (Home's "Write a check-in": journal?new=1), applied once. The page is pushed with its route,
/// whose `new` asks for the composer the first time it shows; the last link stays on the dashboard after that, so a
/// Journal opened later from More (a route with no query) must not take it again. A link that comes while the page is
/// up (Home's card tapped again) is a request of its own, taken once by its id.
struct JournalLink {
    private(set) var handled: Int?
    private(set) var started = false

    /// The page's first showing: whether its route asks for the composer. The request already there is spent.
    mutating func start(new: Bool, current: RouteRequest?) -> Bool {
        guard !started else { return false }
        started = true
        handled = current?.id
        return new
    }

    /// A link to the Journal since: whether it asks for the composer, the first time it's seen.
    mutating func take(_ request: RouteRequest?) -> Bool {
        guard started, let request, request.id != handled else { return false }
        handled = request.id
        return request.route.page == .journal && request.route.query["new"] == "1"
    }
}

/// The check-ins on screen and what the page is doing with them. One person's, on one server: the page makes a new one
/// when either changes, and every answer goes through `fetchForThisSession`, so one that lands for someone else is
/// dropped.
@MainActor @Observable
final class JournalModel {
    /// The server's journal routes; tests put their own in.
    struct Calls {
        var read: @MainActor (Int) async throws -> JournalData?
        var add: @MainActor (String, Mood?) async throws -> JournalEntry
        var update: @MainActor (String, String, Mood?) async throws -> JournalEntry
        var delete: @MainActor (String) async throws -> Void
        var deleteAll: @MainActor () async throws -> Void

        @MainActor static func live(_ dashboard: Dashboard) -> Calls {
            Calls(
                read: { days in try await dashboard.fetchForThisSession { try await $0.journal(days: days) } },
                add: { text, mood in try await dashboard.fetchForThisSession { try await $0.addJournal(text: text, mood: mood) } },
                update: { id, text, mood in try await dashboard.fetchForThisSession { try await $0.updateJournal(id: id, text: text, mood: .some(mood)) } },
                delete: { id in try await dashboard.fetchForThisSession { try await $0.deleteJournal(id: id) } },
                deleteAll: { try await dashboard.fetchForThisSession { try await $0.deleteAllJournal() } })
        }
    }

    let calls: Calls

    /// What's read: kept on screen while earlier check-ins load, or if they fail to.
    private(set) var data: JournalData?
    /// The days asked for: 90, then 3650 after "Show earlier check-ins".
    private(set) var days = JournalText.recentDays
    /// `data` is the answer for `days` (false while earlier check-ins are asked for and not here yet).
    private(set) var current = false
    private(set) var loading = false
    /// Why the last read failed (a 500, offline): never "not on this server".
    private(set) var error: String?
    var failed: Bool { error != nil }
    /// The server has no journal (an older one's catch-all 404).
    private(set) var missing = false
    @ObservationIgnored private var reads = 0

    /// The draft: memory only, cut to the server's limit as it's typed.
    private(set) var text = ""
    private(set) var mood: Mood?
    private(set) var saving = false
    private(set) var saved = false
    private(set) var saveError: String?
    private(set) var deleteAllError: String?
    /// The check-ins with a mood in the last 90 days, oldest first: the chart's marks.
    var noted: [JournalEntry] {
        guard let data else { return [] }
        let from = Day.add(data.today, 1 - JournalText.recentDays)
        return data.entries.filter { $0.mood != nil && $0.date >= from }.reversed()
    }

    init(calls: Calls) { self.calls = calls }

    // MARK: Reading

    /// Earlier check-ins asked for and not here yet: the button stays (Loading… meanwhile) until they come.
    var awaiting: Bool { days == JournalText.allDays && !current && data?.older == true }
    var moreFailed: Bool { awaiting && failed && !loading }
    var busyMore: Bool { awaiting && loading }
    var showsMore: Bool { data?.older == true && (days < JournalText.allDays || awaiting) }
    var groups: [(date: String, entries: [JournalEntry])] { JournalText.days(data?.entries ?? []) }
    /// Delete all shows once there's anything to delete.
    var hasAny: Bool { !(data?.entries.isEmpty ?? true) || data?.older == true }
    var emptyLine: String { emptyLine(split: false) }

    /// The empty line, in the two panes without the web's "above" (the composer is beside it there).
    func emptyLine(split: Bool) -> String {
        if data?.older == true { return JournalWords.noneRecent }
        return split ? JournalWords.emptyBeside : JournalWords.empty
    }

    /// Reads the check-ins for `days`. Only the latest read's answer is kept.
    func load() async {
        reads += 1
        let mine = reads
        let asked = days
        loading = true
        do {
            let answer = try await calls.read(asked)
            guard mine == reads else { return }
            loading = false
            error = nil
            guard let answer else {
                missing = true
                return
            }
            missing = false
            data = answer
            current = asked == days
        } catch is CancellationError {
            // Someone else is here now: the page goes with the person.
            if mine == reads { loading = false }
        } catch {
            guard mine == reads else { return }
            loading = false
            self.error = Self.message(error)
        }
    }

    /// "Show earlier check-ins": the rest of the journal, or the same again after it failed.
    func showEarlier() async {
        guard !busyMore else { return }
        if days < JournalText.allDays {
            days = JournalText.allDays
            current = false
        }
        await load()
    }

    // MARK: Writing

    func setText(_ text: String) {
        let kept = JournalText.clamp(text)
        guard kept != self.text else { return }
        saved = false
        self.text = kept
    }

    func setMood(_ mood: Mood?) {
        saved = false
        self.mood = mood
    }

    var canSave: Bool { !saving && !Self.trimmed(text).isEmpty }

    /// Saves the draft as a new check-in, dated now in the person's time zone by the server. On a failure the draft
    /// stays, and the message says so. True when it was saved.
    @discardableResult
    func save() async -> Bool {
        let words = Self.trimmed(text)
        guard !words.isEmpty, !saving else { return false }
        saving = true
        saveError = nil
        saved = false
        do {
            _ = try await calls.add(words, mood)
        } catch is CancellationError {
            saving = false
            return false
        } catch {
            saving = false
            saveError = "\(Self.message(error)) \(JournalWords.stillHere)"
            return false
        }
        saving = false
        text = ""
        mood = nil
        saved = true
        await load()
        return true
    }

    // MARK: Changing a check-in

    /// Save changes (PATCH): the words and mood replace the kept ones, and show at once. What went wrong is thrown, so
    /// the sheet stays open with what was typed.
    func change(_ entry: JournalEntry, text: String, mood: Mood?) async throws {
        let saved = try await calls.update(entry.id, Self.trimmed(text), mood)
        if let i = data?.entries.firstIndex(where: { $0.id == saved.id }) { data?.entries[i] = saved }
        Task { await load() }
    }

    /// Deletes a check-in, after asking; one that's already gone (a 404) counts as deleted.
    func delete(_ entry: JournalEntry) async throws {
        do {
            try await calls.delete(entry.id)
        } catch APIError.server(404, _) {}
        data?.entries.removeAll { $0.id == entry.id }
        Task { await load() }
    }

    /// "Delete all check-ins", after asking.
    func deleteAll() async {
        deleteAllError = nil
        do {
            try await calls.deleteAll()
        } catch is CancellationError {
            return
        } catch {
            deleteAllError = Self.message(error)
            return
        }
        await load()
    }

    /// The server's own words for what went wrong, never the check-in's: the journal's refusals are written for people
    /// ("Write a few words first.", "No such check-in"), so they show as they are, as the web shows them.
    static func message(_ error: Error) -> String {
        if case .server(let code, let words)? = error as? APIError, (400..<500).contains(code), !words.isEmpty { return words }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// Line breaks kept, only the ends trimmed, as the server keeps it.
    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
