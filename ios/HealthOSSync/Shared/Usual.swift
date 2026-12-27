import Foundation

// A reading against the person's own usual: the mean of the 30 days before it, give or take one and a half standard
// deviations, which GET /api/trends?usual=1 sends as a point's low and high. One rule and one set of words for every
// page, copied from the web's shared/usual.ts; UsualTests holds the two together.

/// Where a reading sits.
enum Against: String, CaseIterable {
    case wellBelow = "well_below", below, within, above, wellAbove = "well_above"

    /// Nil while there's no usual: fewer than seven days of readings in the 30 before this one. With `format`, how the
    /// page writes the reading, one that's written the same as the edge of the range counts as inside it.
    init?(_ point: Point, format: (Double) -> String = { "\($0)" }) {
        guard let low = point.low, let high = point.high else { return nil }
        let value = point.value
        if format(value) == format(min(high, max(low, value))) {
            self = .within
        } else {
            let well = abs(value - (low + high) / 2) > high - low
            self = value > high ? (well ? .wellAbove : .above) : well ? .wellBelow : .below
        }
    }

    var words: String {
        switch self {
        case .wellBelow: "Well below your usual"
        case .below: "Below your usual"
        case .within: "Within your usual"
        case .above: "Above your usual"
        case .wellAbove: "Well above your usual"
        }
    }

    var isAbove: Bool { self == .above || self == .wellAbove }
    var isBelow: Bool { self == .below || self == .wellBelow }
    /// Colour means outside the usual, and nothing else.
    var tone: Tone? { self == .within ? nil : .watch }
}

enum Usual {
    /// True in the first week, and for ever of a reading taken too rarely to get one (glucose from a meter, once a week).
    static let none = "No usual yet"

    /// "52 to 55", as the page writes the reading; empty while there's none.
    static func text(_ point: Point, format: (Double) -> String) -> String {
        guard let low = point.low, let high = point.high else { return "" }
        let (from, to) = (format(low), format(high))
        return from == to ? from : "\(from) to \(to)"
    }

    private static func listed(_ names: [String]) -> String {
        names.count > 1 ? "\(names.dropLast().joined(separator: ", ")) and \(names.last!)" : names.first ?? ""
    }

    struct Said {
        /// As it reads mid-sentence ("resting heart rate").
        let name: String
        let at: Against?
        let value: String
        let usual: String
    }

    /// The day in a sentence or two, from where each reading sits.
    static func daySentence(_ signals: [Said], past: Bool = false, older: Bool = false) -> String {
        let (one, many) = past ? ("was", "were") : ("is", "are")
        if signals.isEmpty { return "No readings for this day." }
        let known = signals.filter { $0.at != nil }
        if known.isEmpty { return "\(none). It takes seven readings within 30 days." }
        let out = known.filter { $0.at != .within }
        let missing = known.count < signals.count
        let here = older ? "here from \(past ? "that day" : "today")" : "here"
        guard let first = out.first else {
            if !missing && known.count > 1 { return "Everything \(here) \(one) within your usual." }
            let which = known.count > 3 ? "\(known.count) of your \(signals.count) readings" : "Your \(listed(known.map(\.name)))"
            return "\(which) \(known.count > 1 ? many : one) within your usual.\(missing ? " The rest have no usual yet." : "")"
        }
        let others = known.count > out.count
        let rest = missing ? " \(others ? "Some of the others" : "The rest") have no usual yet." : others ? " Everything else \(here) \(one) as usual." : ""
        func side(_ s: Said) -> String { s.at!.isAbove ? "above" : "below" }
        let names = listed(out.map(\.name))
        if out.count == 1 { return "Your \(names) \(one) \(first.value), \(first.at!.rawValue.replacingOccurrences(of: "_", with: " ")) your usual \(first.usual).\(rest)" }
        let together = out.allSatisfy { side($0) == side(first) }
        // Too many to name in one sentence: how many, and the page lists them.
        if out.count > 3 { return "\(out.count < signals.count ? "\(out.count) of your \(signals.count)" : "All \(out.count) of your") readings \(many) \(together ? side(first) : "outside") your usual." }
        if together { return "Your \(names) \(many) \(side(first)) your usual.\(rest)" }
        if out.count == 2 { return "Your \(first.name) \(one) \(side(first)) your usual and your \(out[1].name) \(one) \(side(out[1])) it.\(rest)" }
        return "Your \(names) \(many) outside your usual.\(rest)"
    }
}
