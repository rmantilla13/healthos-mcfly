import SwiftUI

/// Where today sits in the cycle, on Home, only while cycle tracking is on: the phase, its day, and what's estimated to
/// come. Opens the Cycle page (Cycle/CycleScreen.swift), whose words and colours these are.
struct CycleCard: View {
    let cycle: CycleData
    let phase: CyclePhase
    @Environment(Dashboard.self) private var dashboard

    /// "Day 12. Next period in 16 days." A period that's due reads as "around today", never as late.
    static func day(_ cycle: CycleData, _ phase: CyclePhase) -> String {
        // Days to the next period come with a full estimate; an early one (typical cycles) still says roughly when.
        let next = phase.nextPeriodIn ?? cycle.shownEstimate.map { max(0, Fmt.daysBetween(cycle.today, $0.nextPeriod.date)) }
        return "Day \(phase.day)." + (next.map { $0 <= 0 ? " Your period may start around today." : " Next period in about \(CycleWords.plural($0, "day"))." } ?? "")
    }

    /// This cycle's estimated fertile window: ahead, under way, or already past.
    static func fertile(_ cycle: CycleData) -> String? {
        guard let f = cycle.shownEstimate?.fertile else { return nil }
        if cycle.today > f.end { return "Fertile days were \(CycleWords.span(f.start, f.end)), estimated." }
        return cycle.today >= f.start ? "Fertile days until \(Fmt.day(f.end)), estimated." : "Fertile days \(CycleWords.span(f.start, f.end)), estimated."
    }

    var body: some View {
        Panel {
            PanelRow("Cycle", note: [CycleWords.phase[phase.name]?.name, Self.day(cycle, phase), Self.fertile(cycle)].compactMap { $0 }.enumerated().map { $0 == 0 && CycleWords.phase[phase.name] != nil ? $1 + "." : $1 }.joined(separator: " "),
                     open: { dashboard.open(.cycle) })
        }
        .accessibilityHint("Opens Cycle")
    }
}
