import Observation
import SwiftUI

/// Nutrition's Log tab: the day shown, and everything a person has typed, chosen or been told on it, kept while they look
/// at Over time or another page. Memory only: the words and
/// the photo go to McFly in a request's body and are kept nowhere (privacy.html).
@MainActor @Observable
final class FoodDayModel {
    /// The dialog that's open.
    enum Sheet: Identifiable {
        case entry(FoodEntry)
        case food(FoodResult, barcode: Bool)
        case typing

        var id: String {
            switch self {
            case .entry(let e): e.id
            case .food(let f, _): f.ref
            case .typing: "typing"
            }
        }
    }

    /// The day asked for; nil is today, whichever that is when the answer comes.
    var date: String?
    var day = Loaded<FoodLogDay>()
    /// The status was read again once for a 409 (Nutrition turned off elsewhere), so it never loops.
    @ObservationIgnored private var reloadedForOff = false

    var today: String { day.data?.today ?? Day.today() }
    var viewing: String { date ?? today }

    /// The date and time a new entry gets, worked out when it's added.
    func when(_ zone: TimeZone) -> FoodMoment { NutritionChat.when(viewing: viewing, today: today, zone: zone) }

    func read(_ dashboard: Dashboard, _ reads: NutritionReads) async {
        let asked = date
        day.loading = true
        defer { if asked == date { day.loading = false } }
        do {
            let answer = try await reads.day(dashboard, asked)
            // An answer about a day that's no longer the one shown is dropped.
            guard asked == date, !Task.isCancelled else { return }
            guard let answer else {
                day.error = "This healthOS server is too old for the food log."
                return
            }
            show(answer)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), !APIClient.isCancellation(error) else { return }
            day.error = error.foodMessage
            // Turned off on another device: the status here is out of date.
            if case .server(409, _)? = error as? APIError, !reloadedForOff {
                reloadedForOff = true
                await dashboard.load()
            }
        }
    }

    private func show(_ answer: FoodLogDay) {
        (day.data, day.error) = (answer, nil)
        guard let batch = answer.draftBatch, !answer.drafts.isEmpty else { return review = nil }
        // The same estimate read again keeps what's been changed about it.
        if review?.batch != batch {
            review = EstimateReview(drafts: answer.drafts, batch: batch)
            change = ""
        }
    }

    // MARK: Adding

    var sheet: Sheet?
    /// The composer's words, and the photo with them.
    var text = ""
    var photo: AttachedPhoto?
    var found: (search: FoodSearch, barcode: Bool)?
    /// The camera is reading barcodes.
    var scanning = false
    /// The databases are being searched.
    private(set) var searching = false
    /// Why the search, or the photo, didn't work.
    var problem: String?
    /// Which field has the keyboard.
    var focus: String?
    let water = OneTap()
    let again = OneTap()
    /// Another amount of water, as typed.
    var otherWater = ""
    /// The day's drinks are listed.
    var listsDrinks = false

    /// `scanned`: read by the camera, so it goes as a barcode and nothing else.
    func search(_ words: String, barcode: Bool, scanned: Bool = false, _ dashboard: Dashboard) async {
        guard !searching else { return }
        (searching, problem, found) = (true, nil, nil)
        defer { searching = false }
        do {
            let answer = try await scanned ? dashboard.barcode(words) : dashboard.searchFoods(words)
            found = (answer, barcode)
            scanning = false
            // One is the one: it opens at once.
            if answer.results.count == 1 { sheet = .food(answer.results[0], barcode: barcode) }
        } catch {
            if !APIClient.isCancellation(error) { problem = error.foodMessage }
        }
    }

    /// A voice note, written down: after what's typed, and never sent by itself.
    func speak(_ words: String) {
        let typed = text.replacing(/\s+$/, with: "")
        text = NutritionChat.prefix(typed.isEmpty ? words : "\(typed) \(words)", utf16: NutritionChat.maxDescription)
        found = nil
        focus = "composer"
    }

    /// A food from the databases was added: the way to log is empty again.
    func addedFood() { (found, text) = (nil, "") }

    /// Another day has its own drinks and its own Undo.
    func changedDay() {
        water.clear()
        again.clear()
        otherWater = ""
    }

    // MARK: McFly's estimate

    /// What the waiting estimate was made from, so a correction can send it again.
    struct Made {
        let batch: String
        let words: String
        let jpeg: Data?
        let note: String
    }

    private(set) var made: Made?
    /// The estimate being checked.
    private(set) var review: EstimateReview?
    /// What's wrong with it, as typed.
    var change = ""
    private(set) var estimating = false
    private(set) var estimateError: String?

    func estimate(_ words: String, _ jpeg: Data?, at when: FoodMoment, _ dashboard: Dashboard) async {
        guard !estimating else { return }
        (estimating, estimateError, problem) = (true, nil, nil)
        AccessibilityNotification.Announcement("McFly is working it out").post()
        defer { estimating = false }
        do {
            let r = try await dashboard.estimateFood(FoodBody.estimate(description: words, jpeg: jpeg, date: when.date, time: when.time))
            made = r.batch.map { Made(batch: $0, words: words, jpeg: jpeg, note: r.note ?? "") }
            // Shown at once; the day then loads again with the same estimate in it.
            if var d = day.data {
                (d.drafts, d.draftBatch) = (r.drafts, r.drafts.isEmpty ? nil : r.batch)
                show(d)
            }
            if r.drafts.isEmpty {
                estimateError = r.note
            } else {
                (text, photo, found) = ("", nil, nil)
                AccessibilityNotification.Announcement("Check this before it's saved: \(r.drafts.map(NutritionChat.itemText).joined(separator: ", "))").post()
            }
            await dashboard.estimated()
        } catch {
            if !APIClient.isCancellation(error) { estimateError = error.foodMessage }
        }
    }

    /// The estimate again, with what's wrong about it, on its own day and time.
    func correct(_ dashboard: Dashboard) async {
        guard let review, let first = review.drafts.first else { return }
        let mine = made?.batch == review.batch ? made : nil
        await estimate(NutritionChat.corrected(mine?.words ?? review.drafts.map(NutritionChat.itemText).joined(separator: "; "), NutritionChat.words(change)),
                       mine?.jpeg, at: FoodMoment(date: first.date, time: first.time), dashboard)
    }

    /// Saved or thrown away: the way to log is back.
    func reviewed() {
        (made, estimateError) = (nil, nil)
        if var d = day.data {
            (d.drafts, d.draftBatch) = ([], nil)
            show(d)
        }
    }
}

/// Adding with one tap: it says what was added, and the last one can be taken back.
@MainActor @Observable
final class OneTap {
    private(set) var last: (entry: FoodEntry, words: String)?
    private(set) var busy = false
    private(set) var error: String?

    func clear() { (last, error) = (nil, nil) }

    /// True once it's in the log.
    func add(_ body: [String: Any], _ words: String, _ dashboard: Dashboard) async -> Bool {
        await run {
            self.last = (try await dashboard.addFood(body), words)
            AccessibilityNotification.Announcement("Added \(words)").post()
        }
    }

    func undo(_ dashboard: Dashboard) async {
        guard let last else { return }
        _ = await run {
            try await dashboard.deleteFood(last.entry)
            self.last = nil
        }
    }

    private func run(_ work: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        (busy, error) = (true, nil)
        defer { busy = false }
        do {
            try await work()
            return true
        } catch {
            if !APIClient.isCancellation(error) { self.error = error.foodMessage }
            return false
        }
    }
}

extension View {
    /// This field's keyboard, known to the model as `key`, so a link, a spoken word or a save can raise it or put it away.
    func keepsFocus(_ key: String, in holder: FoodDayModel) -> some View { modifier(KeepsFocus(key: key, holder: holder)) }
}

private struct KeepsFocus: ViewModifier {
    let key: String
    let holder: FoodDayModel
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onAppear { if holder.focus == key { focused = true } }
            .onChange(of: focused) { _, on in
                if on { holder.focus = key } else if holder.focus == key { holder.focus = nil }
            }
            .onChange(of: holder.focus) { _, field in if focused != (field == key) { focused = field == key } }
    }
}

/// What the day comes to (Totals in src/pages/Nutrition.tsx), from the one app that counts for it.
struct FoodTotals {
    struct Part: Identifiable {
        let key: String
        let color: Color
        let amount: Double
        let share: Double
        var id: String { key }
    }

    /// Protein, carbs and fat, and the energy in a gram of each.
    static let split: [(key: String, color: Color, kcal: Double)] = [("protein_g", Palette.accent, 4), ("carbs_g", Palette.data2, 4), ("fat_g", Palette.data3, 9)]

    let day: FoodDay?
    let amounts: [String: Double]
    let main: [String]
    let also: [String]
    /// Shares of the energy, or of the weight for someone who hid calories.
    let parts: [Part]

    init(_ data: NutritionData, date: String, mode: NutritionMode) {
        day = data.days.first { $0.date == date }
        var amounts = day?.values ?? [:]
        amounts["caffeine_mg"] = data.caffeine.first { $0.date == date }?.value
        let seen = amounts.filter { mode.shows($0.key) }
        self.amounts = seen
        main = ["energy_kcal", "protein_g", "carbs_g", "fat_g"].filter { seen[$0] != nil }
        also = ["fiber_g", "sugar_g", "sat_fat_g", "sodium_mg", "caffeine_mg", "alcohol_drinks"].filter { (seen[$0] ?? 0) != 0 }
        let weighed = Self.split.map { (part: $0, amount: (seen[$0.key] ?? 0) * (mode.showsAll ? $0.kcal : 1)) }
        let whole = weighed.reduce(0) { $0 + $1.amount }
        parts = whole > 0 ? weighed.map { Part(key: $0.part.key, color: $0.part.color, amount: $0.amount, share: $0.amount / whole) } : []
    }

    static func shareTitle(_ mode: NutritionMode) -> String { mode.showsAll ? "Where the calories come from" : "Protein, carbs and fat by weight" }

    func alsoWords(_ units: Units) -> String? {
        guard !also.isEmpty else { return nil }
        let words = also.map { "\(FoodText.written($0, amounts[$0]!, units))\($0 == "alcohol_drinks" ? " of alcohol" : " \(FoodText.name($0).lowercased())")" }
        return "\(main.isEmpty ? "" : "Also ")\(FoodText.listed(words))."
    }
}

/// What was logged most in the last month (LogAgain in src/pages/FoodLog.tsx), to log again with one tap.
enum FoodAgain {
    static func often(_ entries: [FoodEntry]) -> [FoodEntry] {
        var seen: [String: (entry: FoodEntry, times: Int, last: Int)] = [:]
        for (i, e) in entries.enumerated() where !e.isWater && !e.values.isEmpty {
            let key = "\(e.name) \(e.portion)".lowercased()
            seen[key] = (e, (seen[key]?.times ?? 0) + 1, i)
        }
        // Of two logged as often, the one had last comes first.
        return seen.values.sorted { ($0.times, $0.last) > ($1.times, $1.last) }.prefix(5).map(\.entry)
    }
}
