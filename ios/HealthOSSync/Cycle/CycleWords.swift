import Foundation

// The Cycle page's words, and the one place that says what a day is (src/components/cycle/words.ts). A day that hasn't
// come yet is always an estimate, and none is ever called safe.

/// A choice as the server names it, and as the page writes it.
typealias CycleChoice = (key: String, label: String)

enum CycleWords {
    /// All there is: the server's most (DAYS).
    static let days = 3650

    static let flow: [CycleChoice] = [("none", "None"), ("unspecified", "Some"), ("light", "Light"), ("medium", "Medium"), ("heavy", "Heavy")]
    static let test: [CycleChoice] = [("negative", "Negative"), ("lh_surge", "LH surge"), ("estrogen_surge", "Estrogen surge"), ("indeterminate", "Unclear")]
    static let mucus: [CycleChoice] = [("dry", "Dry"), ("sticky", "Sticky"), ("creamy", "Creamy"), ("watery", "Watery"), ("egg_white", "Egg white")]
    static let sex: [CycleChoice] = [("protected", "Protected"), ("unprotected", "Unprotected"), ("unspecified", "Not noted")]
    static let disturbed: [CycleChoice] = [("sick", "Sick or feverish"), ("alcohol", "Alcohol"), ("sleep", "Short or unusual sleep"), ("travel", "Travel"), ("other", "Other")]
    static let symptom: [CycleChoice] = [
        ("cramps", "Cramps"), ("bloating", "Bloating"), ("breast_tenderness", "Breast tenderness"), ("headache", "Headache"), ("acne", "Acne"), ("fatigue", "Fatigue"),
        ("mood_changes", "Mood changes"), ("back_pain", "Lower back pain"), ("nausea", "Nausea"), ("appetite_changes", "Appetite changes"), ("sleep_changes", "Sleep changes"),
        ("hot_flashes", "Hot flashes"),
    ]
    static let source: [CycleChoice] = [("bbt", "Thermometer"), ("wrist", "Apple Watch"), ("skin", "WHOOP")]
    /// As it reads in the middle of a sentence.
    static let readings: [CycleChoice] = [("bbt", "thermometer readings"), ("wrist", "Apple Watch wrist temperature"), ("skin", "WHOOP skin temperature")]
    static let phase: [String: (name: String, note: String, when: String)] = [
        "menstrual": ("Period", "Energy often picks up as it ends.", "during your period"),
        "follicular": ("Follicular phase", "Before ovulation. Estrogen rises through this phase.", "before ovulation"),
        "ovulatory": ("Around ovulation", "The days just before ovulation are the most fertile.", "around ovulation"),
        "luteal": ("Luteal phase", "After ovulation. Temperature and resting heart rate often run a little higher.", "after ovulation"),
    ]
    /// Against the most fertile day of a cycle, so never as a chance of pregnancy, which is a number of its own.
    static let fertile: [CycleChoice] = [("medium", "Fertile"), ("high", "Very fertile"), ("peak", "Most fertile")]

    /// A choice's label; the server's own word for one this app doesn't know.
    static func label(_ key: String, in list: [CycleChoice]) -> String { list.first { $0.key == key }?.label ?? key.replacingOccurrences(of: "_", with: " ") }

    static func deviation(_ d: CycleData.Insights.Deviation) -> String? {
        switch d.kind {
        case "frequent": "\(d.count) of your last \(d.of) cycles were shorter than 24 days."
        case "infrequent": "\(d.count) of your last \(d.of) cycles were longer than 38 days."
        case "irregular": d.spread.map { "Your last \(d.of) cycles varied by \($0) days, more than the 7 to 9 days usually seen." }
        case "prolonged": "\(d.count) of your last \(d.of) periods lasted more than 8 days."
        case "spotting": "You logged spotting between periods in \(d.count) of your last \(d.of) cycles."
        default: nil
        }
    }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
    static func span(_ a: String, _ b: String) -> String { a == b ? Fmt.day(a) : "\(Fmt.day(a)) to \(Fmt.day(b))" }
    /// A difference between two temperatures: in °F it scales but doesn't shift.
    static func change(_ celsius: Double, _ units: Units) -> String { Fmt.signed(units.tempDelta(celsius).value, 2) + units.tempDelta(celsius).unit }
    static func temperature(_ celsius: Double, _ units: Units) -> String { Fmt.number(units.temp(celsius).value, 2) + units.temp(celsius).unit }

    /// Where today is in the cycle, and when the next period may come.
    static func headline(_ d: CycleData) -> String {
        guard let current = d.current else { return "No period logged yet" }
        guard let next = d.shownEstimate?.nextPeriod else { return "Your last logged period started on \(Fmt.day(current.start))" }
        let when = next.earliest == next.latest ? "around \(Fmt.day(next.date))" : "between \(Fmt.day(next.earliest)) and \(Fmt.day(next.latest))"
        if next.latest < d.today { return "Day \(current.day). Your period was likely to start \(when)." }
        let days = Fmt.daysBetween(d.today, next.date)
        return "Day \(current.day). Your next period is likely to start \(when)\(days > 0 ? ", in about \(plural(days, "day"))" : "")."
    }

    /// What was logged on a day, in a line.
    static func describe(_ f: CycleFields, _ units: Units) -> String {
        var out: [String?] = [
            f.flow.map { $0 == "none" ? "no flow" : "\(label($0, in: flow).lowercased()) flow" },
            f.periodStart == true ? "first day of a period" : nil,
            f.spotting == true ? "spotting" : nil,
            f.ovulationTest.map { "ovulation test: \($0 == "lh_surge" ? label($0, in: test) : label($0, in: test).lowercased())" },
            f.mucus.map { "\(label($0, in: mucus).lowercased()) mucus" },
            f.bbt.map { temperature($0, units) },
            f.tempDisturbed.map { "temperature may be off (\(label($0, in: disturbed).lowercased()))" },
        ]
        out += (f.symptoms ?? []).map { label($0, in: symptom).lowercased() }
        out.append(f.sexualActivity.map { "sex (\(label($0, in: sex).lowercased()))" })
        return out.compactMap { $0 }.joined(separator: ", ")
    }

    /// What the estimates rest on.
    static func basis(_ e: CycleData.Estimate) -> String {
        let cycles = e.cycles ?? 0
        if cycles < 2 { return "typical cycles until you have logged a few of your own" }
        if e.basis != "bbt" && e.basis != "lh_test" { return "your last \(plural(min(cycles, 12), "cycle"))" }
        return "this cycle’s \(e.basis == "bbt" ? "temperature rise" : "LH test") and your past cycles"
    }

    /// How the ovulation day is known, or what would tell.
    static func ovulationNote(_ d: CycleData, _ estimate: CycleData.Estimate) -> String {
        let now = d.history.last
        if now?.status == "confirmed" { return "Found by a lasting rise in your \(label(now?.ovulation?.tempSource ?? "bbt", in: readings))." }
        if now?.status == "lh_test" { return "The day after your positive LH test." }
        if let t = now?.temperature, d.today <= Day.add(estimate.ovulation, 3) { return "Watching your \(label(t.source, in: readings)) for the rise that follows it." }
        return "No test or temperature rise has shown it yet."
    }
}

/// A kind of day, each with one colour wherever it shows. `start`: a day the next period may start on.
enum CycleKind: CaseIterable {
    case period, fertile, after, start

    var name: String {
        switch self {
        case .period: "Period"
        case .fertile: "Fertile, estimated"
        case .after: "After ovulation"
        case .start: "Next period may start"
        }
    }

    /// It carries no judgement, and words always say it too.
    var color: ColorToken {
        switch self {
        case .period, .start: .data3
        case .fertile: .data2
        case .after: .accent
        }
    }
}

struct CycleDayIs {
    /// Its number in its cycle, 1 on the first day of the period.
    var day: Int?
    var kind: CycleKind?
    /// How fertile it is, estimated, against the most fertile day (1). None is known for the other days, which isn't no
    /// chance of pregnancy.
    var chance: Double?
    var ovulation = false
    var words: [String] = []
}

/// What a day is, for the strip, the calendar and the temperature chart alike, so they can't disagree (dayReader).
struct CycleDayReader {
    private let data: CycleData
    private let fertile: [String: CycleData.Fertility]
    private let period: Set<String>

    init(_ d: CycleData) {
        data = d
        fertile = Dictionary(d.fertility.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        period = Set(d.periods.flatMap { p in (0..<max(0, p.days)).map { Day.add(p.start, $0) } } + d.days.filter { $0.flow != nil && $0.flow != "none" }.map(\.day.date))
    }

    func callAsFunction(_ date: String) -> CycleDayIs {
        let cycle = data.history.last { $0.start <= date }
        let found = cycle?.ovulation?.date
        let ovulated = found ?? (cycle != nil && cycle?.end == nil ? data.shownEstimate?.ovulation : nil)
        let f = fertile[date]
        let next = data.shownEstimate?.nextPeriod
        let start = next.map { date >= data.today && date >= $0.earliest && date <= $0.latest } ?? false
        let kind: CycleKind? = period.contains(date) ? .period : start ? .start : f != nil ? .fertile : ovulated.map { date > $0 } == true ? .after : nil
        let words: [String?] = [
            kind == .period ? "Period" : nil,
            kind == .start ? "Next period may start" : nil,
            f.map { "\(CycleWords.label($0.level, in: CycleWords.fertile)), estimated" },
            ovulated == date ? (found != nil ? "Ovulation" : "Ovulation, estimated") : nil,
            kind == .after ? (found != nil ? "After ovulation" : "After ovulation, estimated") : nil,
        ]
        return CycleDayIs(day: cycle.map { Fmt.daysBetween($0.start, date) + 1 }, kind: kind, chance: f?.chance, ovulation: ovulated == date, words: words.compactMap { $0 })
    }
}
