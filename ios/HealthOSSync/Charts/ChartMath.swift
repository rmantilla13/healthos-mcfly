import Foundation

// What the charts share before they draw: ticks, axis days, gaps (the web's src/charts/core.tsx and range.ts).
enum ChartMath {
    /// Clean axis ticks: 1, 2, 2.5 or 5 times a power of ten, the first at or under `min` and the last at or over `max`.
    static func niceTicks(_ min: Double, _ max: Double, count: Int = 4) -> [Double] {
        guard min.isFinite, max.isFinite else { return [] }
        let (min, max) = min == max ? (min - 1, max + 1) : (min, max)
        let raw = (max - min) / Double(count)
        let pow10 = pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * pow10 }.first { $0 >= raw } ?? raw
        func clean(_ v: Double) -> Double { (v * 1e10).rounded() / 1e10 }
        var ticks: [Double] = []
        var t = floor(min / step) * step
        while t <= max + step * 0.001 {
            ticks.append(clean(t))
            t += step
        }
        if let last = ticks.last, last < max { ticks.append(clean(last + step)) }
        return ticks
    }

    /// Decimals a tick step needs, so 0.5 steps read 96.5, 97.0, 97.5 rather than 97, 97, 98 (0.25 steps need two).
    static func stepDigits(_ step: Double?) -> Int {
        guard let step, step != 0 else { return 0 }
        return (0...6).first { let v = step * pow(10, Double($0)); return abs(v - v.rounded()) < 1e-6 } ?? 6
    }

    /// Past this many days an axis names months instead of days.
    static let long = 200

    /// The days to label along an axis `span` days long, about `room` of them, whole days apart. `step` is 7 for a bar a
    /// week, so each label is a bar's own day. On a long one, the first of every month, or of every second one and so on.
    static func dayTicks(from: String, span: Int, room: Int, step: Int = 1) -> [Int] {
        if span <= long {
            let slots = Int((Double(span) / Double(step)).rounded())
            guard slots > 0 else { return [0] }
            let gaps = Int((Double(slots) / (Double(slots) / Double(room)).rounded(.up)).rounded())
            guard gaps > 0 else { return [0] }
            return (0...gaps).map { Int((Double($0) / Double(gaps) * Double(slots)).rounded()) * step }
        }
        let firsts = (1...span).filter { Day.add(from, $0).hasSuffix("-01") }
        let every = [1, 2, 3, 4, 6].first { firsts.count / $0 <= room } ?? 12
        return firsts.enumerated().filter { $0.offset % every == 0 }.map(\.element)
    }

    /// The points in runs of days that follow each other: further apart than `gap` days, the line breaks.
    static func runs(_ points: [Point], gap: Int = 3) -> [[Point]] {
        points.reduce(into: []) { runs, p in
            if let last = runs.last?.last, Fmt.daysBetween(last.date, p.date) <= gap { runs[runs.count - 1].append(p) } else { runs.append([p]) }
        }
    }

    /// Days outside the usual are marked on up to three months of them: over a year they'd hide the line. The last always is.
    static func marks(_ points: [Point], _ i: Int) -> Bool { points.count <= 100 || i == points.count - 1 }

    /// The days that are over: today's total is still growing, so it isn't a day to average or compare.
    static func finished(_ points: [Point], today: String) -> [Point] { points.filter { $0.date != today } }

    static func weekLabel(_ monday: String) -> String { "Week of \(Fmt.day(monday))" }

    /// A line's scale. With no range to give it, it spans at least 5% of the value, so 300 g of weight doesn't look
    /// like a cliff.
    static func ticks(_ points: [Point], low: Double? = nil, high: Double? = nil, count: Int = 4) -> [Double] {
        let values = points.flatMap { [$0.value, $0.low ?? $0.value, $0.high ?? $0.value] } + [low, high].compactMap { $0 }
        guard let min = values.min(), let max = values.max() else { return [] }
        let ranged = low != nil || high != nil || points.contains { $0.low != nil }
        let room = ranged ? 0 : Swift.max(0, max * 0.05 - (max - min)) / 2
        return niceTicks(min - room, max + room, count: count)
    }
}

extension Fmt {
    /// "Tue, Oct 13", with its year when it isn't this one.
    static func longDate(_ day: String) -> String { Fmt.day(day, "EEEMMMd" + (day.prefix(4) == Day.today().prefix(4) ? "" : "yyyy")) }
    /// A day in a table: with its year on a long range, its weekday on a short one.
    static func tableDate(_ day: String, long: Bool) -> String { Fmt.day(day, long ? "MMMdyyyy" : "EEEMMMd") }
}
