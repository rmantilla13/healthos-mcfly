import Foundation

/// Number, date and unit formatting, matching src/lib.ts so the app and the web read the same.
enum Fmt {
    private static var numberFormatters: [Int: NumberFormatter] = [:]

    static func number(_ value: Double, _ digits: Int = 0) -> String {
        let f = numberFormatters[digits] ?? {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            // As the web rounds: 52.5 is 53, not the nearest even number.
            f.roundingMode = .halfUp
            f.minimumFractionDigits = digits
            f.maximumFractionDigits = digits
            numberFormatters[digits] = f
            return f
        }()
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// 12,400 -> "12.4K"; 10,000 -> "10K".
    static func compact(_ value: Double) -> String {
        abs(value) >= 1000 ? number(value / 1000, value.truncatingRemainder(dividingBy: 1000) == 0 ? 0 : 1) + "K" : number(value)
    }

    /// An amount as typed: "1.5", "1,5", or "1,200" with a comma at its thousands (typedNumber). 0 for nothing, nil when
    /// it isn't one.
    static func typed(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return 0 }
        guard t.allSatisfy({ $0.isASCII && ($0.isNumber || ".,-+".contains($0)) }) else { return nil }
        return t.wholeMatch(of: /[1-9]\d{0,2}(,\d{3})+(\.\d+)?/) != nil ? Double(t.replacingOccurrences(of: ",", with: "")) : Double(t.replacingOccurrences(of: ",", with: "."))
    }

    /// 445 minutes -> "7h 25m"; 45 -> "45m".
    static func duration(minutes: Double) -> String {
        // Whole minutes first, so 59.6 reads 1h 00m, never 60m.
        let (h, m) = Int(minutes.rounded()).quotientAndRemainder(dividingBy: 60)
        return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m)m"
    }

    static func hoursMinutes(_ hours: Double) -> String { duration(minutes: hours * 60) }

    /// "+3", "−3" (true minus sign), "0".
    static func signed(_ value: Double, _ digits: Int = 0) -> String {
        let v = number(abs(value), digits)
        return value > 0 ? "+\(v)" : value < 0 ? "−\(v)" : v
    }

    private static var dateFormatters: [String: DateFormatter] = [:]

    /// Formats a "YYYY-MM-DD" day with a template such as "MMMd" or "EEEEMMMMd"; without one, "Dec 23", with its year
    /// when that isn't this one: a year back, "since Dec 22" would read as two days ago.
    static func day(_ day: String, _ template: String? = nil) -> String {
        let template = template ?? (day.prefix(4) == Day.today().prefix(4) ? "MMMd" : "MMMdyyyy")
        let f = dateFormatters[template] ?? {
            let f = DateFormatter()
            f.timeZone = TimeZone(identifier: "UTC")
            f.setLocalizedDateFormatFromTemplate(template)
            dateFormatters[template] = f
            return f
        }()
        return f.string(from: Day.midnightUTC(day))
    }

    static func relativeDay(_ day: String, today: String) -> String {
        let d = daysBetween(day, today)
        if d == 0 { return "Today" }
        if d == 1 { return "Yesterday" }
        if d > 1 && d < 7 { return "\(d) days ago" }
        return Fmt.day(day)
    }

    static func daysBetween(_ a: String, _ b: String) -> Int {
        Int((Day.midnightUTC(b).timeIntervalSince(Day.midnightUTC(a)) / 86_400).rounded())
    }

    /// Wall-clock time as recorded: the ISO strings carry the wearer's own offset, so slice, don't convert.
    static func clock(_ iso: String) -> String { clockTime(String(iso.dropFirst(11).prefix(5))) }

    /// "07:30" in the phone's own form: "7:30 AM", or "07:30".
    static func clockTime(_ time: String) -> String {
        let p = time.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? timeFormatter.string(from: Date(timeIntervalSince1970: Double(p[0] * 3600 + p[1] * 60))) : time
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f
    }()

    static func minutesOfDay(_ iso: String) -> Int {
        let c = iso.dropFirst(11).prefix(5).split(separator: ":").compactMap { Int($0) }
        return c.count == 2 ? c[0] * 60 + c[1] : 0
    }

    /// Minutes after midnight as a 24-hour clock, wrapping past midnight: 390 -> "06:30", 1500 -> "01:00".
    static func clock(minutesOfDay minutes: Double) -> String {
        let m = (Int(minutes.rounded()) % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// Bedtimes from /api/sleep count minutes after 18:00 so a night doesn't wrap at midnight: 330 -> "23:30", 430 -> "01:10".
    static func eveningClock(minutesAfter18 minutes: Double) -> String { clock(minutesOfDay: 18 * 60 + minutes) }

    /// Plots a "YYYY-MM-DD" day at local noon, so chart axes label it with the right date in any time zone.
    static func chartDate(_ day: String) -> Date {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Day.midnightUTC(day)
    }
}

struct Measure {
    let value: Double
    let unit: String
    func text(_ digits: Int) -> String { "\(Fmt.number(value, digits)) \(unit)" }

    /// "+0.4 °C", "−0.7 °F", "0.0 °C": the sign follows the rounded value, so a tiny change reads as no change.
    func signed(_ digits: Int) -> String {
        let scale = pow(10, Double(digits))
        let rounded = (value * scale).rounded() / scale
        return "\(Fmt.signed(rounded == 0 ? 0 : rounded, digits)) \(unit)"
    }
}

enum Units: String {
    case metric, imperial

    func temp(_ celsius: Double) -> Measure { self == .imperial ? Measure(value: celsius * 9 / 5 + 32, unit: "°F") : Measure(value: celsius, unit: "°C") }
    func mass(_ kg: Double) -> Measure { self == .imperial ? Measure(value: kg / 0.45359237, unit: "lb") : Measure(value: kg, unit: "kg") }
    func distance(_ m: Double) -> Measure { self == .imperial ? Measure(value: m / 1609.344, unit: "mi") : Measure(value: m / 1000, unit: "km") }
    /// A temperature difference (deviation from baseline): °F scales by 9/5 with no +32 offset. Show it with `signed`.
    func tempDelta(_ celsius: Double) -> Measure { self == .imperial ? Measure(value: celsius * 9 / 5, unit: "°F") : Measure(value: celsius, unit: "°C") }
}

extension Array where Element == Point {
    var average: Double? { isEmpty ? nil : reduce(0) { $0 + $1.value } / Double(count) }

    /// Over long ranges, daily bars get too thin to read; average them by week (Monday start), like the web.
    func weekly(days: Int) -> [Point] {
        guard days > 90 else { return self }
        var buckets: [(String, [Double])] = []
        for p in self {
            let monday = Point.weekStart(p.date)
            if let i = buckets.firstIndex(where: { $0.0 == monday }) { buckets[i].1.append(p.value) } else { buckets.append((monday, [p.value])) }
        }
        return buckets.map { Point(date: $0.0, value: $0.1.reduce(0, +) / Double($0.1.count)) }
    }

    /// Trailing mean over calendar days: each point becomes the average of the readings in the `days` days ending on
    /// its date (gaps don't stretch the window). One output point per input point, oldest first.
    func rolling(days: Int) -> [Point] {
        let days = Swift.max(1, days)
        let sorted = self.sorted { $0.date < $1.date }
        var out: [Point] = []
        var start = 0
        var sum = 0.0
        for (i, p) in sorted.enumerated() {
            sum += p.value
            while Fmt.daysBetween(sorted[start].date, p.date) >= days {
                sum -= sorted[start].value
                start += 1
            }
            out.append(Point(date: p.date, value: sum / Double(i - start + 1)))
        }
        return out
    }

}

extension Point {
    static func weekStart(_ day: String) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let weekday = cal.component(.weekday, from: Day.midnightUTC(day)) // 1 = Sunday
        return Day.add(day, -((weekday + 5) % 7))
    }
}
