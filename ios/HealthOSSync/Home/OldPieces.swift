import SwiftUI

// shortcut: what the old Sleep and Journal pages still use of the old Home, until their ports are merged and delete it.
enum VitalLevel: Equatable {
    /// Within the person's usual.
    case normal
    /// Beyond it.
    case unusual
    /// Well beyond it (more than twice the usual band).
    case off
    /// No baseline yet, no reading, a reading older than the day shown, or a level this app doesn't know.
    case neutral

    /// Green within the person's usual, amber beyond it, red well beyond it. A reading from another day than the
    /// one shown stays neutral (its date shows instead), so last week's number never alarms today's figure.
    static func of(_ v: Vital?, asOf: String) -> VitalLevel {
        guard let v, let latest = v.latest, latest.date == asOf, let status = v.status, ["low", "normal", "high"].contains(status) else {
            return .neutral
        }
        switch v.level {
        // Servers before levels: the status alone says normal or not.
        case nil: return status == "normal" ? .normal : .unusual
        case "normal": return .normal
        case "unusual": return .unusual
        case "off": return .off
        default: return .neutral
        }
    }

    /// The words with the colour: "Normal", "Above usual", "Well below usual"…; nil for a status this app doesn't know.
    static func statusText(_ v: Vital?) -> String? {
        guard let status = v?.status else { return v?.latest == nil ? "No data" : "Building baseline" }
        switch status {
        case "normal": return "Normal"
        case "high", "low":
            let up = status == "high"
            if v?.level == "off" { return up ? "Well above usual" : "Well below usual" }
            return up ? "Above usual" : "Below usual"
        default: return nil
        }
    }

    /// The status words, with the reading's date when it's from another day than the one shown.
    static func statusLine(_ v: Vital?, asOf: String) -> String? {
        let text = statusText(v)
        guard let latest = v?.latest, latest.date != asOf else { return text }
        let date = Fmt.day(latest.date)
        return text.map { "\($0) · \(date)" } ?? date
    }

    var color: Color {
        switch self {
        case .normal: Palette.accent
        case .unusual: Palette.watch
        case .off: Palette.error
        // A dot with no level yet: the figure's gold (styles.css --level-none: var(--callout-dot)).
        case .neutral: Palette.muted
        }
    }
}

typealias HomeFlowRow = WrapLayout
