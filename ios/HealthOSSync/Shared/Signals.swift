import Foundation

// What healthOS measures, once: what each reading is called, the stored metrics behind it, where it's taken on the body,
// how it's written, and which Home card it is. Home, Vitals and Body's map all read this list. It's the web's
// src/signals.ts, and SignalsTests holds the two together.

/// Where on the body a reading is taken: the names public/body's anchors have.
enum Spot: String, CaseIterable {
    case head, heart, lungLeft, lungRight, shoulder, upperArm, elbow, wrist, otherWrist, thigh, foot, otherFoot
}

struct Signal: Identifiable {
    /// Its explanation in Learn, and its name in addresses.
    let id: String
    let name: String
    /// As it reads in the middle of a sentence.
    let inline: String
    /// Names in GET /api/trends, the preferred one first: devices differ in which they send.
    let metrics: [String]
    /// Its detail sheet; none for temperature and blood tests.
    var sheet: MetricKey?
    /// Where it's taken, or comes from. Without one it's worked out from several places, `from`.
    var spot: Spot?
    var from: [Spot] = []
    var unit = ""
    let write: (Double, Units) -> String
    /// The Home card it is, for people who hid or added it.
    var card: String?
    /// A total that grows through the day: today's isn't compared with a whole day's usual.
    var total = false
    /// Never held against a usual: weight, and cardio fitness, which comes too rarely to have one.
    var plain = false

    /// Its unit as the person sees it: °C or °F, kg or lb.
    func unit(_ units: Units) -> String {
        switch id {
        case "temperature": units.temp(0).unit
        case "body_composition": units.mass(0).unit
        default: unit
        }
    }

    /// "72 ms", "97%", "7h 12m".
    func written(_ value: Double, _ units: Units) -> String { write(value, units) + BigValue.suffix(unit(units)) }

    private static func digits(_ n: Int) -> (Double, Units) -> String { { v, _ in Fmt.number(v, n) } }

    static let all: [Signal] = [
        Signal(id: "sleep_hours", name: "Sleep", inline: "sleep", metrics: ["sleep_hours"], sheet: .sleepHours, spot: .head, write: { v, _ in Fmt.hoursMinutes(v) }, card: "home.sleep"),
        Signal(id: "resting_hr", name: "Resting heart rate", inline: "resting heart rate", metrics: ["resting_hr"], sheet: .restingHr, spot: .heart, unit: "bpm", write: digits(0), card: "home.rhr"),
        Signal(id: "hrv", name: "Heart rate variability", inline: "heart rate variability", metrics: ["hrv_rmssd", "hrv_sdnn"], sheet: .hrv, spot: .wrist, unit: "ms", write: digits(0), card: "home.hrv"),
        Signal(id: "resp_rate", name: "Breathing rate", inline: "breathing rate", metrics: ["resp_rate"], sheet: .respRate, spot: .lungLeft, unit: "a minute", write: digits(1), card: "home.resp"),
        Signal(id: "spo2", name: "Blood oxygen", inline: "blood oxygen", metrics: ["spo2"], sheet: .spo2, spot: .lungRight, unit: "%", write: digits(0), card: "home.spo2"),
        Signal(id: "temperature", name: "Temperature", inline: "temperature", metrics: ["body_temp", "wrist_temp", "skin_temp"], spot: .otherWrist, unit: "°", write: { v, u in Fmt.number(u.temp(v).value, 1) }),
        Signal(id: "recovery", name: "Recovery", inline: "recovery", metrics: ["recovery"], sheet: .recovery, from: [.head, .heart, .lungLeft, .wrist], unit: "%", write: digits(0), card: "home.readiness"),
        Signal(id: "strain", name: "Strain", inline: "strain", metrics: ["strain"], sheet: .strain, from: [.heart, .shoulder, .thigh], unit: "of 21", write: digits(1), card: "home.load", total: true),
        Signal(id: "steps", name: "Steps", inline: "step count", metrics: ["steps"], sheet: .steps, spot: .foot, write: digits(0), card: "home.activity", total: true),
        Signal(id: "vo2max", name: "Cardio fitness", inline: "cardio fitness", metrics: ["vo2max"], sheet: .vo2max, spot: .thigh, unit: "mL/kg·min", write: digits(1), plain: true),
        Signal(id: "glucose", name: "Glucose", inline: "glucose", metrics: ["glucose"], sheet: .glucose, spot: .upperArm, unit: "mg/dL", write: digits(0)),
        Signal(id: "body_composition", name: "Weight", inline: "weight", metrics: ["weight"], sheet: .weight, spot: .otherFoot, unit: "kg", write: { v, u in Fmt.number(u.mass(v).value, 1) }, plain: true),
    ]

    static func of(_ id: String) -> Signal? { all.first { $0.id == id } }
    static func of(metric: String) -> Signal? { all.first { $0.metrics.contains(metric) } }

    /// Each temperature by itself. They differ by a degree or more, so a watch's never stands in for a thermometer's.
    static let temperatures: [Signal] = [("body_temp", "Body temperature"), ("wrist_temp", "Wrist temperature"), ("skin_temp", "Skin temperature")].map { metric, name in
        let t = of("temperature")!
        return Signal(id: t.id, name: name, inline: name.lowercased(), metrics: [metric], spot: t.spot, unit: t.unit, write: t.write)
    }
}

/// A signal's readings, with the latest and where it sits.
struct Reading: Identifiable {
    let signal: Signal
    /// The stored metric the points are from.
    let metric: String
    let points: [Point]
    let latest: Point
    /// Where the latest sits against the person's usual; nil while there's none, for an unfinished total, and for a plain one.
    let at: Against?
    /// Days between it and the day shown.
    let age: Int
    /// Today's total, still growing.
    let soFar: Bool

    var id: String { metric }
    /// Which reading it is, for a temperature; otherwise the signal's name.
    var name: String { Signal.temperatures.first { $0.metrics[0] == metric }?.name ?? signal.name }
    /// One from an earlier day says nothing about the day shown, so it isn't marked.
    var tone: Tone? { age > 0 ? .quiet : at?.tone }

    func write(_ units: Units) -> (Double) -> String { { signal.write($0, units) } }
    func written(_ units: Units) -> String { signal.written(latest.value, units) }

    /// The metrics to ask /api/trends for.
    static func metrics(_ signals: [Signal]) -> [String] {
        signals.flatMap(\.metrics).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Each signal's readings, from a trends answer asked for with usual=1. Those never measured are left out.
    static func from(_ trends: Trends, signals: [Signal] = Signal.all, day: String, today: String, units: Units) -> [Reading] {
        signals.compactMap { signal in
            // The newest, or the preferred one on a tie, as the server picks it (pickMetric): so a row and its sheet agree.
            let found = signal.metrics.compactMap { m in trends[m]?.last.map { (metric: m, latest: $0) } }
            guard let first = found.first else { return nil }
            let best = found.dropFirst().reduce(first) { $0.latest.date >= $1.latest.date ? $0 : $1 }
            let soFar = signal.total && best.latest.date == today
            return Reading(signal: signal, metric: best.metric, points: trends[best.metric] ?? [], latest: best.latest,
                           at: soFar || signal.plain ? nil : Against(best.latest) { signal.write($0, units) },
                           age: Fmt.daysBetween(best.latest.date, day), soFar: soFar)
        }
    }

    /// The day in a sentence, from the readings taken that day.
    static func sayDay(_ readings: [Reading], units: Units, past: Bool = false) -> String {
        let taken = readings.filter { $0.age == 0 && !$0.soFar && !$0.signal.plain }
        if !taken.isEmpty {
            return Usual.daySentence(taken.map { Usual.Said(name: $0.signal.inline, at: $0.at, value: $0.written(units), usual: Usual.text($0.latest, format: $0.write(units))) },
                                     past: past, older: readings.contains { $0.age > 0 })
        }
        if readings.isEmpty { return "No readings yet. Each morning, yours will show here next to what’s usual for you." }
        return past ? "Nothing was measured on this day. These are the readings before it." : "Nothing from last night yet. These are your latest readings."
    }
}
