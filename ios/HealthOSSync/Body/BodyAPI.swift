import Foundation

// The measurements a person adds themselves (shared/body.ts, server/body.ts): weight, body fat and lean mass from a
// scale, a scan or their records, stored in kg and %. The server mirrors each day's latest entry into `daily` as source
// 'manual', so the charts and sheets read a typed weigh-in like a scale's. GET /api/body/* is newer than main: on a
// server without it (its catch-all "Not found"), the cards show what /api/trends has and nothing can be added.

/// A metric a person can add (BODY_METRICS): its name, stored unit, the range the server takes and its card's wash.
enum BodyMetric: String, CaseIterable, Identifiable, Hashable {
    case weight, bodyFat = "body_fat", leanMass = "lean_mass"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weight: "Weight"
        case .bodyFat: "Body fat"
        case .leanMass: "Lean body mass"
        }
    }

    /// The range the server takes, in kg or %.
    var min: Double {
        switch self {
        case .weight: 20
        case .bodyFat: 2
        case .leanMass: 10
        }
    }

    var max: Double {
        switch self {
        case .weight: 400
        case .bodyFat: 75
        case .leanMass: 250
        }
    }

    /// The unit as the person reads it: kg or lb by their units, % for body fat (unitOf).
    func unit(_ units: Units) -> String { self == .bodyFat ? "%" : units.mass(0).unit }

    /// A stored value (kg or %) in the person's units (inUnits).
    func inUnits(_ value: Double, _ units: Units) -> Double { self == .bodyFat ? value : units.mass(value).value }

    /// The range in the units typed in (the server checks it again in kg): whole pounds inside the kg range.
    func range(unit: String) -> (low: Double, high: Double) {
        unit == "lb" ? ((min * BodyMath.lbPerKg).rounded(.up), (max * BodyMath.lbPerKg).rounded(.down)) : (min, max)
    }

}

/// Where an entry is from (BODY_METHODS); 'other' is what the server stores when none was chosen.
enum BodyMethod: String, CaseIterable {
    case scale, scan, records

    var label: String {
        switch self {
        case .scale: "Scale"
        case .scan: "Scan"
        case .records: "Records"
        }
    }
}

/// One entry (BodyEntry): kg for weight and lean mass, % for body fat.
struct BodyEntry: Codable, Identifiable, Equatable {
    let id: String
    let metric: String
    let value: Double
    let date: String
    /// HH:MM, or nil when not given.
    let time: String?
    let method: String
    let note: String

    private enum CodingKeys: String, CodingKey { case id, metric, value, date, time, method, note }

    init(id: String, metric: String, value: Double, date: String, time: String? = nil, method: String = "other", note: String = "") {
        self.id = id
        self.metric = metric
        self.value = value
        self.date = date
        self.time = time
        self.method = method
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        metric = try c.decode(String.self, forKey: .metric)
        value = try c.decode(Double.self, forKey: .value)
        date = try c.decode(String.self, forKey: .date)
        time = try? c.decodeIfPresent(String.self, forKey: .time)
        method = (try? c.decodeIfPresent(String.self, forKey: .method)) ?? "other"
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }
}

/// GET /api/body/entries: newest first. One entry the app can't read leaves out only itself.
struct BodyEntries: Codable {
    @LossyArray var entries: [BodyEntry]
}

/// The entry form's arithmetic, kept apart so it can be tested on its own.
enum BodyMath {
    static let lbPerKg = 1 / 0.45359237
    /// The longest note the server keeps.
    static let noteMax = 200

    /// What was typed, as a number: a comma works as the decimal point too ("72,4"); nil when it isn't one.
    static func value(_ typed: String) -> Double? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        var s = t
        if let comma = s.firstIndex(of: ",") { s.replaceSubrange(comma...comma, with: ".") }
        guard let n = Double(s), n.isFinite else { return nil }
        return n
    }

    /// The body POST /api/body/entries takes: the value in the units typed, its unit, the day, an optional time,
    /// where it's from and a note (left out when empty).
    static func entryBody(metric: BodyMetric, value: Double, unit: String, date: String, time: String?, method: BodyMethod?, note: String) -> [String: Any] {
        var body: [String: Any] = ["metric": metric.rawValue, "value": value, "unit": unit, "date": date, "time": time ?? NSNull()]
        if let method { body["method"] = method.rawValue }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["note"] = trimmed }
        return body
    }
}

extension APIClient {
    /// GET /api/body/entries, every entry back to 1900; nil on a server without it.
    func bodyEntries() async throws -> BodyEntries? { try await optional("/body/entries", query: [URLQueryItem(name: "days", value: "36500")]) }

    /// POST /api/body/entries. The server's words come back for a refusal (a value out of range, a future day, demo data).
    func addBodyEntry(_ body: [String: Any]) async throws {
        _ = try await request("/body/entries", method: "POST", body: try JSONSerialization.data(withJSONObject: body))
    }

    /// DELETE /api/body/entries/:id. Its 404 is "No such entry", not an older server.
    func deleteBodyEntry(id: String) async throws {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? id
        _ = try await request("/body/entries/\(safe)", method: "DELETE")
    }

    /// GET /api/workouts ending on `date` (nil is today), for a workout's earlier sessions.
    func bodyWorkouts(days: Int, date: String?) async throws -> [Workout] {
        var query = [URLQueryItem(name: "days", value: String(days))]
        if let date { query.append(URLQueryItem(name: "date", value: date)) }
        return try await get("/workouts", query: query)
    }
}
