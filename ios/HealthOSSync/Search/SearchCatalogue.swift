import Foundation

/// Search's catalogue and ranking, from shared/search.ts (SearchTests checks every entry against it). The catalogue is
/// only places in the app: pages, their tabs, where each reading is shown, and a few actions. It holds no data. What's
/// typed is matched here and goes nowhere, but into Ask McFly's box when that's what was chosen.
struct SearchItem: Identifiable, Hashable {
    /// In the order ties go (GROUPS).
    enum Group: Int, CaseIterable {
        case pages, tabs, metrics, actions

        var label: String {
            switch self {
            case .pages: "Pages"
            case .tabs: "Tabs"
            case .metrics: "Readings"
            case .actions: "Actions"
            }
        }
    }

    enum Need { case cycle, nutrition, amounts, family, admin }

    let id: String
    let group: Group
    let label: String
    /// Where it is, shown beside the label ("Body, Activity"). Matched too, but weighs less.
    var hint: String?
    /// The web's address for it.
    let to: String
    /// Other words people use for it.
    var keywords: [String] = []
    var needs: Need?
    /// For "Ask McFly about …": the question to hand over.
    var ask: String?

    init(_ id: String, _ group: Group, _ label: String, hint: String? = nil, to: String, keywords: [String] = [], needs: Need? = nil, ask: String? = nil) {
        self.id = id
        self.group = group
        self.label = label
        self.hint = hint
        self.to = to
        self.keywords = keywords
        self.needs = needs
        self.ask = ask
    }

    /// The same place in the app.
    var route: AppRoute { URL(string: "healthos://" + (to == "#/" ? "home" : to.dropFirst(2))).flatMap(AppRoute.init(url:)) ?? .home }
}

enum SearchCatalogue {
    /// The names in shared/labs.ts, and what people call them.
    static let markers = [
        "total cholesterol", "ldl cholesterol", "hdl cholesterol", "triglycerides", "non-hdl cholesterol", "apolipoprotein b", "apob", "lipoprotein(a)",
        "lp(a)", "hba1c", "a1c", "fasting glucose", "insulin", "vitamin d (25-oh)", "vitamin b12", "b12", "folate", "ferritin", "iron", "magnesium", "tsh",
        "free t4", "free t3", "testosterone (total)", "estradiol", "cortisol (morning)", "hs-crp", "crp", "hemoglobin", "hematocrit", "white blood cells",
        "red blood cells", "platelets", "alt", "ast", "creatinine", "egfr", "urea nitrogen (bun)", "bun", "uric acid", "sodium", "potassium", "calcium",
    ]

    static let all: [SearchItem] = [
        // pages, in the menu's order, then the account menu's
        .init("page.home", .pages, "Home", to: "#/", keywords: ["today", "dashboard", "overview", "timeline"]),
        .init("page.family", .pages, "Family", to: "#/family", keywords: ["family board", "members", "shared"], needs: .family),
        .init("page.vitals", .pages, "Vitals", to: "#/vitals", keywords: ["heart", "vital signs", "trends", "compare"]),
        .init("page.body", .pages, "Body", to: "#/body", keywords: ["3d body", "body map", "where readings come from", "what it means", "doctor", "learn"]),
        .init("page.cycle", .pages, "Cycle", to: "#/cycle", keywords: ["period", "menstrual", "cycle tracking"], needs: .cycle),
        .init("page.sleep", .pages, "Sleep", to: "#/sleep", keywords: ["night", "bed", "rest"]),
        .init("page.nutrition", .pages, "Nutrition", to: "#/nutrition", keywords: ["food", "diet", "meals", "eating"]),
        .init("page.labs", .pages, "Blood records", to: "#/labs", keywords: ["lab tests", "labs", "blood test", "blood work", "bloodwork", "panel", "results", "reports"]),
        .init("page.journal", .pages, "Journal", to: "#/journal", keywords: ["health journal", "check-in", "diary", "notes", "feelings", "mood"]),
        .init("page.mcfly", .pages, "Ask McFly", to: "#/mcfly", keywords: ["mcfly", "chat", "assistant", "ai", "question"]),
        .init("page.integrations", .pages, "Integrations", to: "#/integrations", keywords: ["connect", "whoop", "noop", "apple health", "iphone app", "fitbit", "google health", "takeout", "import", "sync", "sources"]),
        .init("page.profile", .pages, "Profile", to: "#/profile", keywords: ["settings", "preferences", "account", "photo", "figure", "portraits", "name"]),
        .init("page.admin", .pages, "Admin", to: "#/admin", keywords: ["people", "users", "invite", "accounts"], needs: .admin),

        // tabs
        .init("tab.body.activity", .tabs, "Activity", hint: "Body", to: "#/body?tab=activity", keywords: ["movement", "steps", "workouts", "exercise", "active energy", "strain"]),
        .init("tab.body.metabolism", .tabs, "Measurements", hint: "Body", to: "#/body?tab=metabolism", keywords: ["weight", "body fat", "composition", "metabolism"]),
        .init("tab.sleep.trends", .tabs, "Over time", hint: "Sleep", to: "#/sleep?tab=trends", keywords: ["sleep trends", "bedtime", "better nights", "sleep consistency", "time in bed"]),
        .init("tab.nutrition.trends", .tabs, "Over time", hint: "Nutrition", to: "#/nutrition?tab=trends", keywords: ["nutrition trends", "days logged"], needs: .nutrition),
        .init("tab.nutrition.log", .tabs, "Log food", hint: "Nutrition", to: "#/nutrition?compose=1", keywords: ["add food", "barcode", "scan", "photo", "meal", "estimate"], needs: .nutrition),
        .init("tab.profile.show", .tabs, "What shows", hint: "Profile", to: "#/profile?tab=show", keywords: ["settings", "preferences", "step goal", "cycle tracking", "nutrition settings", "cards"]),
        .init("tab.profile.sharing", .tabs, "Sharing", hint: "Profile", to: "#/profile?tab=sharing", keywords: ["settings", "privacy", "family sharing", "people your age", "comparison"]),
        .init("tab.profile.ai", .tabs, "AI", hint: "Profile", to: "#/profile?tab=ai", keywords: ["settings", "api key", "openai key", "claude", "chatbot"]),
        .init("tab.profile.data", .tabs, "Data", hint: "Profile", to: "#/profile?tab=data", keywords: ["settings", "privacy", "export", "download", "delete", "sign out"]),

        // readings, each where it's shown
        .init("metric.rhr", .metrics, "Resting heart rate", hint: "Vitals", to: "#/vitals", keywords: ["rhr", "heart rate", "pulse", "bpm"]),
        .init("metric.hr", .metrics, "Heart rate by the hour", hint: "Vitals", to: "#/vitals", keywords: ["heart rate", "pulse", "bpm", "heart rate today"]),
        .init("metric.hrv", .metrics, "Heart rate variability", hint: "Vitals", to: "#/vitals", keywords: ["hrv", "rmssd", "sdnn"]),
        .init("metric.recovery", .metrics, "Recovery", hint: "Vitals", to: "#/vitals", keywords: ["whoop recovery", "readiness"]),
        .init("metric.strain", .metrics, "Strain", hint: "Body, Activity", to: "#/body?tab=activity", keywords: ["day strain", "whoop strain", "load"]),
        .init("metric.energy", .metrics, "Active energy", hint: "Body, Activity", to: "#/body?tab=activity", keywords: ["calories burned", "kcal", "energy burned", "move"]),
        .init("metric.exercise", .metrics, "Exercise minutes", hint: "Body, Activity", to: "#/body?tab=activity", keywords: ["exercise", "active minutes"]),
        .init("metric.steps", .metrics, "Steps", hint: "Body, Activity", to: "#/body?tab=activity", keywords: ["step count", "walking", "activity level"]),
        .init("metric.workouts", .metrics, "Workouts", hint: "Body, Activity", to: "#/body?tab=activity", keywords: ["workout", "exercise", "training", "run", "ride", "latest workout"]),
        .init("metric.sleep", .metrics, "Time asleep", hint: "Sleep", to: "#/sleep", keywords: ["sleep", "sleep duration", "hours slept", "last night"]),
        .init("metric.sleep_score", .metrics, "Sleep performance and efficiency", hint: "Sleep", to: "#/sleep", keywords: ["sleep score"]),
        .init("metric.stages", .metrics, "Sleep stages", hint: "Sleep", to: "#/sleep", keywords: ["deep sleep", "rem sleep", "light sleep", "awake"]),
        .init("metric.spo2", .metrics, "Blood oxygen", hint: "Vitals", to: "#/vitals", keywords: ["spo2", "oxygen saturation", "o2"]),
        .init("metric.breathing", .metrics, "Breathing rate", hint: "Vitals", to: "#/vitals", keywords: ["respiratory rate", "breaths", "rpm", "respiration"]),
        .init("metric.temp", .metrics, "Temperature", hint: "Vitals", to: "#/vitals", keywords: ["body temperature", "wrist temperature", "skin temperature", "temp"]),
        .init("metric.weight", .metrics, "Weight", hint: "Body, Measurements", to: "#/body?tab=metabolism", keywords: ["body weight", "mass", "kg", "lb"]),
        .init("metric.body_fat", .metrics, "Body fat", hint: "Body, Measurements", to: "#/body?tab=metabolism", keywords: ["fat percentage", "body composition"]),
        .init("metric.lean", .metrics, "Lean body mass", hint: "Body, Measurements", to: "#/body?tab=metabolism", keywords: ["lean mass", "muscle", "body composition"]),
        .init("metric.vo2", .metrics, "Cardio fitness", hint: "Body, Measurements", to: "#/body?tab=metabolism", keywords: ["vo2 max", "vo2max", "aerobic fitness"]),
        .init("metric.glucose", .metrics, "Glucose", hint: "Vitals", to: "#/vitals", keywords: ["blood glucose", "blood sugar", "sugar", "cgm"]),
        .init("metric.labs", .metrics, "Blood results", hint: "Blood records", to: "#/labs", keywords: ["lab results", "lab tests", "biomarkers", "cholesterol", "blood test", "bloodwork", "panel", "thyroid"] + markers),
        .init("metric.cycle", .metrics, "Period and cycle", hint: "Cycle", to: "#/cycle", keywords: ["period", "menstruation", "ovulation", "fertile window"], needs: .cycle),
        .init("metric.food", .metrics, "Food logged", hint: "Nutrition", to: "#/nutrition", keywords: ["calories eaten", "meals", "food"], needs: .nutrition),
        .init("metric.protein", .metrics, "Protein, carbs and fat", hint: "Nutrition", to: "#/nutrition", keywords: ["macros", "carbohydrates", "fat eaten"], needs: .amounts),
        .init("metric.water", .metrics, "Water", hint: "Nutrition", to: "#/nutrition", keywords: ["hydration", "drinks", "fluid"], needs: .amounts),

        // actions
        .init("action.mcfly", .actions, "Ask McFly a question", to: "#/mcfly", keywords: ["ask", "chat", "question", "mcfly"]),
        .init("action.journal", .actions, "Write in your journal", to: "#/journal?new=1", keywords: ["new entry", "check in", "how you feel"]),
        .init("action.labs", .actions, "Add a blood result", to: "#/labs?tab=add", keywords: ["upload", "report", "lab results", "lab tests", "blood test", "new results"]),
        .init("action.connect", .actions, "Connect WHOOP or Apple Health", to: "#/integrations", keywords: ["connect", "sync", "import", "iphone app", "noop", "fitbit", "google health", "takeout"]),
        .init("action.cards", .actions, "Choose what each page shows", to: "#/profile?tab=show", keywords: ["edit widgets", "widgets", "hide cards", "show cards", "layout", "cards"]),
        .init("action.units", .actions, "Change units", to: "#/profile?tab=show", keywords: ["metric", "imperial", "kilometres", "miles", "pounds"]),
    ]

    /// The catalogue minus what this person can't open: Cycle without cycle tracking, Admin for others, and so on.
    static func items(_ allowed: Set<SearchItem.Need>) -> [SearchItem] { all.filter { $0.needs.map(allowed.contains) ?? true } }

    // MARK: Matching

    /// Lower case, accents and marks gone ("VO₂" is "vo2"), anything but letters and digits a single space.
    static func normalize(_ s: String) -> String {
        String(String.UnicodeScalarView(s.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
            .lowercased()
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
            .joined(separator: " ")
    }

    /// Every character of `q` in order in `t`, starting at the start of a word: 10 to 40, tighter is higher. 0 otherwise.
    private static func fuzzy(_ q: String, _ t: String) -> Double {
        let q = Array(q.utf8), t = Array(t.utf8), space = UInt8(ascii: " ")
        var best = 0
        for start in t.indices where t[start] == q[0] && (start == 0 || t[start - 1] == space) {
            var at = start, gaps = 0
            let found = q.dropFirst().allSatisfy { c in
                guard let next = t[(at + 1)...].firstIndex(of: c) else { return false }
                gaps += next - at - 1
                at = next
                return true
            }
            if found { best = max(best, max(10, 40 - gaps * 3)) }
        }
        return Double(best)
    }

    /// How well one text matches the query: 100 the same, 90 it starts the text, 80 each query word starts a word, 70 the
    /// words' initials ("rhr", "hr" for heart rate), 50 it's inside the text, then 10 to 40 for the letters in order
    /// (three letters or more). 0 for no match.
    static func score(_ query: String, _ text: String) -> Double {
        let q = normalize(query), t = normalize(text)
        if q.isEmpty || t.isEmpty { return 0 }
        if t == q { return 100 }
        if t.hasPrefix(q) { return 90 }
        let words = t.split(separator: " ")
        if q.split(separator: " ").allSatisfy({ token in words.contains { $0.hasPrefix(token) } }) { return 80 }
        let initials = String(words.compactMap(\.first)), flat = q.replacingOccurrences(of: " ", with: "")
        if words.count > 1, flat.count >= 2 {
            if initials == flat { return 70 }
            if initials.contains(flat) { return 60 }
        }
        if t.replacingOccurrences(of: " ", with: "").contains(flat) { return 50 }
        return flat.count >= 3 ? fuzzy(flat, t) : 0
    }

    /// An item's score: the best of its label (in full), a keyword (a little less) and where it is (less again).
    static func score(_ query: String, _ item: SearchItem) -> Double {
        let words = item.keywords.map { keyword -> Double in
            let s = score(query, keyword)
            // Not by a marker's scattered letters or initials: "unit" isn't urea nitrogen.
            return s != 50 && s < 80 && markers.contains(keyword) ? 0 : s * 0.9
        }
        let hint = item.hint.map { score(query, "\($0) \(item.label)") * 0.8 } ?? 0
        return max(score(query, item.label), words.max() ?? 0, hint)
    }

    /// "Ask McFly about …" for whatever was typed: opens Ask McFly with it in the box.
    static func ask(_ query: String) -> SearchItem {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return SearchItem("action.ask", .actions, "Ask McFly about “\(q)”", to: "#/mcfly", ask: q)
    }

    struct Section: Equatable {
        let group: SearchItem.Group
        var items: [SearchItem]
    }

    /// The results, in sections. Nothing typed: the pages, then the actions. Otherwise every match, best first (ties go
    /// to the earlier group, then the catalogue's order), sections ordered by their best match so the first result is the
    /// best one, at most `perGroup` in each, and "Ask McFly about …" last.
    static func rank(_ query: String, _ items: [SearchItem], perGroup: Int = 6) -> [Section] {
        if normalize(query).isEmpty {
            return [.pages, .actions].map { group in Section(group: group, items: items.filter { $0.group == group }) }.filter { !$0.items.isEmpty }
        }
        let scored = items.enumerated().map { (item: $1, at: $0, score: score(query, $1)) }.filter { $0.score > 0 }
            .sorted { ($1.score, $0.item.group.rawValue, $0.at) < ($0.score, $1.item.group.rawValue, $1.at) }
        var sections: [Section] = []
        for (item, _, _) in scored {
            if let i = sections.firstIndex(where: { $0.group == item.group }) {
                if sections[i].items.count < perGroup { sections[i].items.append(item) }
            } else {
                sections.append(Section(group: item.group, items: [item]))
            }
        }
        var actions = sections.firstIndex { $0.group == .actions }.map { sections.remove(at: $0) } ?? Section(group: .actions, items: [])
        actions.items.append(ask(query))
        return sections + [actions]
    }
}
