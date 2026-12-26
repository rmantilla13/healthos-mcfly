import Foundation
import UIKit

// The food log (GET/POST/PATCH/DELETE /api/nutrition/log, server/foodlog.ts): what a person logs in healthOS itself,
// on the web or here. Same rules as the rest of Nutrition: the server has already removed every number the person
// chose not to see, a database food is saved by its ref and portion (so the phone never needs hidden numbers), and
// nothing here judges an amount. Shapes mirror shared/types.ts (FoodEntry, FoodLog, FoodResult, FoodSearch, FoodEstimate).

/// One food or drink logged in healthOS.
struct FoodEntry: Codable, Identifiable, Equatable {
    let id: String
    let date: String
    /// Local time, HH:MM.
    let time: String
    let name: String
    /// What one portion is ("1 cup (245 g)"); quantity is how many.
    let portion: String
    let quantity: Double
    /// The whole entry (one portion × quantity), as the setting allows: never energy in "no_energy", empty in "none".
    let values: [String: Double]
    /// "quick" | "search" | "barcode" | "estimate"
    let method: String
    /// "fdc:<id>" or "off:<barcode>" when it came from a food database.
    let ref: String?
    /// Bumped on every edit, so this phone knows when its copy in Apple Health is out of date.
    let version: Int
    /// "web" | "iphone": the phone writes the ones made here to Apple Health.
    let origin: String
}

/// GET /api/nutrition/log: saved entries over the last few days, and McFly's estimate waiting for review.
struct FoodLog: Codable {
    /// What this person can do here (shared/types.ts FoodLog['can']), read field by field: newer servers add who reads
    /// an estimate and whether voice notes work, older ones send only the first two. The app's Availability keeps
    /// the last one heard.
    struct Can: Codable, Equatable {
        /// McFly estimates: the person's own OpenAI, Claude or Gemini key, else the shared Claude key with a limit above 0.
        var estimate = false
        /// USDA search (the server has its key).
        var usda = false
        /// Who reads an estimate: "anthropic" | "openai" | "gemini"; nil when nobody can, and from older servers.
        var estimateProvider: String?
        /// "own" | "shared"; nil as above.
        var estimateSource: String?
        /// Voice notes can be written down (an OpenAI key); nil from older servers, which have none.
        var voice: Bool?

        private enum CodingKeys: String, CodingKey { case estimate, usda, estimateProvider, estimateSource, voice }

        init(estimate: Bool = false, usda: Bool = false, estimateProvider: String? = nil, estimateSource: String? = nil, voice: Bool? = nil) {
            self.estimate = estimate
            self.usda = usda
            self.estimateProvider = estimateProvider
            self.estimateSource = estimateSource
            self.voice = voice
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func value<T: Decodable>(_ key: CodingKeys) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
            self.init(estimate: value(.estimate) ?? false, usda: value(.usda) ?? false, estimateProvider: value(.estimateProvider),
                      estimateSource: value(.estimateSource), voice: value(.voice))
        }
    }

    let enabled: Bool
    let numbers: String?
    let today: String
    let start: String
    let end: String
    @LossyArray var entries: [FoodEntry]
    @LossyArray var drafts: [FoodEntry]
    /// The estimate those drafts came from: saving or discarding names it, so a newer one (another device) is left alone.
    let draftBatch: String?
    let can: Can

    var mode: NutritionMode { NutritionMode(rawValue: numbers ?? "") ?? .none }
}

/// One day of the food log (POST /api/nutrition/log/day {date}, shared/foodday.ts FoodDay): the Nutrition page's Log
/// tab, for any day in the last year. Named apart from FoodDay, which is one day of GET /api/nutrition's totals. The
/// date goes in the body, never the address. nil from a server older than it (APIClient.foodLogDay), which
/// the page says.
struct FoodLogDay: Codable {
    /// "all" | "no_energy" | "none".
    let numbers: String?
    /// Today in the person's time zone: the latest day that can be viewed.
    let today: String
    /// The day shown.
    let date: String
    /// That day's saved entries, by time, each as the person's setting allows.
    @LossyArray var entries: [FoodEntry]
    /// McFly's estimate waiting for review, whichever day it's for (one waits at a time).
    @LossyArray var drafts: [FoodEntry]
    var draftBatch: String?
    /// The day's saved entries added up, filtered like each entry: never energy in "no_energy", empty in "none".
    @Lossy var balance: [String: Double]?
    /// The app whose totals count for this day ("healthOS" for this log, or a Health app such as MyFitnessPal); nil when
    /// nothing was logged anywhere. Apps are never added together.
    let countedApp: String?
    @Lossy var can: FoodLog.Can?

    var mode: NutritionMode { NutritionMode(rawValue: numbers ?? "") ?? .none }
}

/// A database food from a search or a barcode, with its portions' amounts for one of each (filtered by the setting).
struct FoodResult: Codable, Identifiable, Equatable {
    struct Portion: Codable, Equatable {
        let label: String
        let values: [String: Double]
    }

    let ref: String
    let name: String
    let brand: String?
    /// "usda" | "off"
    let source: String
    let portions: [Portion]
    var id: String { ref }
}

/// POST /api/nutrition/foods/search and /barcode. `notes` say which database couldn't be reached, if any.
struct FoodSearch: Codable {
    @LossyArray var results: [FoodResult]
    @LossyArray var notes: [String]
}

/// POST /api/nutrition/estimate: drafts to review, and McFly's note on what it assumed (not stored).
struct FoodEstimate: Codable {
    @LossyArray var drafts: [FoodEntry]
    let batch: String?
    let note: String?
}

// MARK: - Words and numbers

extension NutritionMode {
    /// Whether an amount shows for this person. The server has already taken out what they chose not to see; this is the
    /// one place the app says it too, for what it asks to be typed, adds up or draws.
    func shows(_ key: String) -> Bool { self == .all || (self == .noEnergy && key != "energy_kcal") }

    /// Totals, water, typed amounts and patterns: nothing with an amount in it for "none".
    var showsAmounts: Bool { self != .none }
    /// Everything, calories included: only then is an old entry's copy whole, so it can be logged again.
    var showsAll: Bool { self == .all }
}

/// How amounts and entries read, in the web's words and by its rules (the top of src/pages/FoodLog.tsx).
enum FoodText {
    static let flOzML = 29.5735

    /// Every amount a day can have, in the order a label lists them: one name and unit wherever it's shown (AMOUNTS).
    static let amounts: KeyValuePairs<String, (name: String, unit: String)> = [
        "energy_kcal": ("Calories", "kcal"), "protein_g": ("Protein", "g"), "carbs_g": ("Carbs", "g"), "fat_g": ("Fat", "g"),
        "fiber_g": ("Fiber", "g"), "sugar_g": ("Sugar", "g"), "sat_fat_g": ("Saturated fat", "g"), "sodium_mg": ("Sodium", "mg"),
        "caffeine_mg": ("Caffeine", "mg"), "alcohol_drinks": ("Alcohol", "drinks"), "water_ml": ("Water", "mL"),
    ]

    static func name(_ key: String) -> String { amounts.first { $0.key == key }?.value.name ?? key }

    static func unit(_ key: String, _ units: Units) -> String {
        key == "water_ml" && units == .imperial ? "fl oz" : amounts.first { $0.key == key }?.value.unit ?? ""
    }

    /// How many of the stored unit are in one of the person's: water is kept in mL.
    static func perUnit(_ key: String, _ units: Units) -> Double { key == "water_ml" && units == .imperial ? flOzML : 1 }

    /// A decimal only for a small amount that has one: 0.5, not 6.0. A trace, or one drink in a month, isn't 0.
    static func number(_ v: Double) -> String {
        v > 0 && v < 0.05 ? "<0.1" : Fmt.number(v, v < 10 && Int((v * 10).rounded()) % 10 != 0 ? 1 : 0)
    }

    /// A stored amount as the person reads it, its number and its unit: ("320", "kcal"), ("1", "drink").
    static func parts(_ key: String, _ v: Double, _ units: Units) -> (value: String, unit: String) {
        let n = number(v / perUnit(key, units))
        return (n, key == "alcohol_drinks" && n == "1" ? "drink" : unit(key, units))
    }

    /// "320 kcal", "17 g", "250 mL". A line never breaks between the two.
    static func written(_ key: String, _ v: Double, _ units: Units) -> String {
        let p = parts(key, v, units)
        return "\(p.value)\u{a0}\(p.unit)"
    }

    /// "320 kcal, 17 g protein, 9 g carbs, 8 g fat", from what the server sent, so what a person hid stays hidden.
    static func inWords(_ v: [String: Double], _ units: Units) -> String {
        ["energy_kcal", "protein_g", "carbs_g", "fat_g", "alcohol_drinks", "water_ml"].compactMap { key in
            guard let x = v[key], x != 0 || key == "energy_kcal" else { return nil }
            return written(key, x, units) + (key == "energy_kcal" || key == "alcohol_drinks" ? "" : " \(name(key).lowercased())")
        }.joined(separator: ", ")
    }

    static func scaled(_ v: [String: Double], by: Double) -> [String: Double] { v.mapValues { $0 * by } }

    static func addUp(_ all: [[String: Double]]) -> [String: Double] { all.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) } }

    /// "1 cup (245 g)", or "2 × 1 cup (245 g)".
    static func portion(_ e: FoodEntry) -> String {
        e.quantity == 1 ? e.portion : "\(number(e.quantity)) × \(e.portion.isEmpty ? "portion" : e.portion)"
    }

    static func database(_ ref: String) -> String { ref.hasPrefix("off:") ? "Open Food Facts" : "USDA" }

    /// The databases a search looks in; USDA's only where the server has its key.
    static func databases(usda: Bool) -> String { "\(usda ? "USDA FoodData Central and " : "")Open Food Facts" }

    /// "17 g protein, 9 g carbs, and 8 g fat".
    static func listed(_ words: [String]) -> String { words.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) }

    /// Where an entry's amounts are from, unless they were typed in.
    static func origin(_ e: FoodEntry) -> String? { e.method == "estimate" ? "McFly's estimate" : e.ref.map { "From \(database($0))" } }

    /// An entry's note: when and how much, its amounts (its energy has the row's end), and where they're from.
    static func note(_ e: FoodEntry, _ units: Units) -> String {
        [[clock(e.time), portion(e)].filter { !$0.isEmpty }.joined(separator: ", "),
         e.isWater ? "" : inWords(e.values.filter { $0.key != "energy_kcal" }, units), origin(e) ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    /// What an entry's row ends with: a drink of water's amount, else its energy when the person sees it.
    static func value(_ e: FoodEntry, _ units: Units) -> String? {
        let key = e.isWater ? "water_ml" : "energy_kcal"
        return e.values[key].map { written(key, $0, units) }
    }

    /// "17:57" the way this iPhone's own clock writes it.
    static func clock(_ time: String) -> String { time.isEmpty ? "" : Fmt.clockTime(time) }
}

extension FoodEntry {
    /// A drink of water: water and nothing else (isWater in src/lib.ts).
    var isWater: Bool { values.count == 1 && values["water_ml"] != nil }
}

/// The totals Home's food cards share with Nutrition: the days of a range, and an amount in the page's own words.
enum FoodMath {
    /// What GET /api/nutrition's days can hold (NUTRIENTS in server/nutrition.ts), in the order they're shown.
    static let order = FoodText.amounts.map(\.key).filter { $0 != "caffeine_mg" && $0 != "water_ml" }

    static func name(_ nutrient: String) -> String { FoodText.name(nutrient) }

    static func amount(_ nutrient: String, _ value: Double) -> String { FoodText.written(nutrient, value, .metric) }

    /// Every day from `start` to `end`.
    static func dates(from start: String, to end: String) -> [String] {
        let count = Fmt.daysBetween(start, end) + 1
        return count > 0 ? (0..<count).map { Day.add(start, $0) } : []
    }
}

/// An amount a person can type: never calories in "no_energy", none at all in "none" (typedKeys in FoodLog.tsx).
struct FoodField: Identifiable, Equatable {
    let key: String
    var id: String { key }

    /// "Calories (kcal)", "Water (fl oz)".
    func label(_ units: Units) -> String { "\(FoodText.name(key)) (\(FoodText.unit(key, units)))" }

    static func typed(_ mode: NutritionMode) -> [FoodField] {
        ["energy_kcal", "protein_g", "carbs_g", "fat_g", "water_ml"].filter(mode.shows).map(FoodField.init(key:))
    }

    /// Typed text to a stored amount (water from fl oz when imperial): nil for blank; throws for what isn't an amount.
    func amount(_ raw: String, units: Units) throws -> Double? {
        if raw.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        guard let n = Fmt.typed(raw), n >= 0 else { throw FoodError("\(FoodText.name(key)) should be a number.") }
        return n * FoodText.perUnit(key, units)
    }

    /// An entry's stored amount as text in the field's unit, to one decimal. It follows how many, as on the server.
    func text(_ e: FoodEntry?, quantity: Double?, units: Units) -> String {
        guard let e, let kept = e.values[key] else { return "" }
        let v = (kept * (quantity.map { $0 / e.quantity } ?? 1) / FoodText.perUnit(key, units) * 10).rounded() / 10
        return v == v.rounded() ? String(Int(v)) : String(v)
    }
}

/// A how-many field: nil when it isn't a usable amount (the server takes above 0 and up to 50).
func foodQuantity(_ raw: String) -> Double? { Fmt.typed(raw).flatMap { $0 > 0 && $0 <= 50 ? $0 : nil } }

/// How many, as its field starts: 2 -> "2", 1.5 -> "1.5".
func foodQuantityText(_ q: Double) -> String { q == q.rounded() ? String(Int(q)) : String(q) }

// MARK: - What the phone sends

/// Request bodies, as the server checks them: a lowercase UUID the phone makes (so a retry after a dropped reply changes
/// nothing), 24-hour local times, origin "iphone", and only the keys the person's setting shows.
enum FoodBody {
    /// The server's UUID check is lowercase only.
    static func newID() -> String { UUID().uuidString.lowercased() }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// "13:05" whatever the phone's 12/24-hour setting, in `zone`.
    static func time(_ date: Date, in zone: TimeZone = .current) -> String {
        timeFormat.timeZone = zone
        return timeFormat.string(from: date)
    }

    /// A Date for an "HH:MM" on today's calendar, for a time picker.
    static func date(forTime time: String, in zone: TimeZone = .current) -> Date {
        let p = time.split(separator: ":").compactMap { Int($0) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let base = cal.startOfDay(for: Date())
        return cal.date(byAdding: .minute, value: (p.first ?? 12) * 60 + (p.count > 1 ? p[1] : 0), to: base) ?? Date()
    }

    static func quick(id: String = newID(), name: String, portion: String? = nil, quantity: Double? = nil, values: [String: Double], date: String, time: String) -> [String: Any] {
        var b: [String: Any] = ["id": id, "method": "quick", "origin": "iphone", "values": values, "date": date, "time": time]
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { b["name"] = trimmed }
        if let portion { b["portion"] = portion }
        if let quantity { b["quantity"] = quantity }
        return b
    }

    /// An entry from before, logged again as it was: `values` are for one portion.
    static func again(_ e: FoodEntry, at when: FoodMoment) -> [String: Any] {
        quick(name: e.name, portion: e.portion, quantity: e.quantity, values: FoodText.scaled(e.values, by: 1 / e.quantity), date: when.date, time: when.time)
    }

    /// Water in one tap: `amount` in the person's own unit.
    static func water(_ amount: Double, units: Units, at when: FoodMoment) -> [String: Any] {
        quick(name: "Water", values: ["water_ml": amount * FoodText.perUnit("water_ml", units)], date: when.date, time: when.time)
    }

    /// A database food: its ref and the portion's index; the server works out the amounts from its own copy.
    static func food(id: String = newID(), ref: String, portionIndex: Int, quantity: Double, barcode: Bool, date: String, time: String) -> [String: Any] {
        ["id": id, "method": barcode ? "barcode" : "search", "origin": "iphone", "ref": ref, "portionIndex": portionIndex,
         "quantity": quantity, "date": date, "time": time]
    }

    /// Only what changed. `typed` holds the amounts typed over, for the new quantity; a quantity change alone scales every
    /// amount on the server, hidden ones included, so unchanged amounts are never sent back. nil when nothing changed.
    static func patch(_ e: FoodEntry, name: String, time: String, quantity: Double?, typed: [String: String], units: Units) throws -> [String: Any]? {
        var b: [String: Any] = [:]
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw FoodError("Give it a name.") }
        if n != e.name { b["name"] = n }
        if time != e.time { b["time"] = time }
        guard let quantity else { throw FoodError("Choose an amount above 0 and up to 50.") }
        if quantity != e.quantity { b["quantity"] = quantity }
        var values: [String: Any] = [:]
        for f in typed.keys.sorted().map(FoodField.init(key:)) {
            let raw = typed[f.key]!
            // Null takes an amount away.
            if raw != f.text(e, quantity: quantity, units: units) { values[f.key] = try f.amount(raw, units: units) ?? NSNull() }
        }
        if !values.isEmpty { b["values"] = values }
        return b.isEmpty ? nil : b
    }

    /// POST /api/nutrition/estimate. The photo is already a small JPEG (FoodPhoto).
    static func estimate(description: String, jpeg: Data?, date: String, time: String) -> [String: Any] {
        var b: [String: Any] = ["description": description, "origin": "iphone", "date": date, "time": time]
        if let jpeg { b["image"] = ["mediaType": "image/jpeg", "data": jpeg.base64EncodedString()] }
        return b
    }

    /// POST /log/save: those drafts of that estimate count from now on; its others are discarded.
    static func save(batch: String, ids: [String]) -> [String: Any] { ["batch": batch, "ids": ids] }

    /// POST /log/discard: that estimate only.
    static func discard(batch: String) -> [String: Any] { ["batch": batch] }
}

/// A message written for the person, shown as it is.
struct FoodError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Error {
    /// The server's own words for a refused request ("Turn on Nutrition to log food."), else the usual description.
    var foodMessage: String {
        switch self as? APIError {
        case .server(_, let message)? where !message.isEmpty: message
        case .misconfigured(let message)?: message
        default: localizedDescription
        }
    }
}

// MARK: - Photos

/// A meal photo for McFly: shrunk on the phone to a 1,280 px long edge and re-encoded as JPEG, which leaves out the
/// camera and location data a photo carries, keeps the upload small and the estimate near 1,600 tokens.
enum FoodPhoto {
    static let longEdge: CGFloat = 1280

    /// Drawn upright, as every photo the app sends (PhotoPipeline).
    static func jpeg(from image: UIImage, quality: CGFloat = 0.85) -> Data? {
        PhotoPipeline.prepare(image, longEdge: Int(longEdge), quality: quality)?.jpeg
    }
}
