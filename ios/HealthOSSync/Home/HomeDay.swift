import SwiftUI

// The day on Home (src/pages/Home.tsx): the day in a sentence, every reading against the person's own usual, and the
// body they were taken from.

/// What Home draws of one day. Its summary and its readings arrive together, so the page never mixes two days.
struct HomeDay {
    let summary: Summary
    let trends: Trends

    /// Without a WHOOP there's no strain, so the energy burned stands in for it.
    static let energy: Signal = {
        let strain = Signal.of("strain")!
        return Signal(id: strain.id, name: "Active energy", inline: "active energy", metrics: ["active_energy"], sheet: .activeEnergy, from: strain.from, unit: "kcal",
                      write: { v, _ in Fmt.number(v) }, card: strain.card, total: true)
    }()
    static let signals = Signal.all.filter { $0.card != nil } + [energy] + Signal.temperatures

    /// The rows, what's outside the usual first; the rest keep their order.
    func readings(units: Units, shown: (String) -> Bool) -> [Reading] {
        let all = Reading.from(trends, signals: Self.signals, day: summary.date, today: summary.today, units: units)
        let strain = all.contains { $0.metric == "strain" }
        // A temperature shows only on a day it's outside the usual: without it, the sentence would call that day a usual one.
        let temperature = all.first { $0.signal.card == nil && $0.isOut }
        let mine = all.filter { r in
            if let card = r.signal.card { return shown(card) && !(strain && r.metric == "active_energy") }
            return r.metric == temperature?.metric
        }
        return mine.filter(\.isOut) + mine.filter { !$0.isOut }
    }
}

extension Reading {
    /// Taken that day, and outside the usual: an older reading says when it's from instead.
    var isOut: Bool { age == 0 && at?.tone != nil }
}

/// The day in a sentence: the first in ink, the rest quieter.
struct HomeSay: View {
    let readings: [Reading]
    let past: Bool
    @Environment(Dashboard.self) private var dashboard

    /// The first sentence, and what follows it.
    static func parts(_ said: String) -> (first: String, rest: String) {
        guard let end = said.range(of: ". ") else { return (said, "") }
        return (String(said[..<end.lowerBound]) + ".", String(said[end.upperBound...]))
    }

    var body: some View {
        let (first, rest) = Self.parts(Reading.sayDay(readings, units: dashboard.units, past: past))
        (Text(first).foregroundStyle(Palette.ink) + Text(rest.isEmpty ? "" : " \(rest)").foregroundStyle(Palette.muted))
            .font(.app(.display, weight: .medium))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home.say")
    }
}

/// One row per reading, and one column down them all: your usual. What's different stands outside it.
struct HomeReadings: View {
    let readings: [Reading]
    let today: String
    let open: (Reading) -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let units = dashboard.units, stacked = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                columns {
                    Text("Your readings").font(.app(.title, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                } strip: {
                    if !stacked { Text("Your usual").font(.app(.small, weight: .medium)).foregroundStyle(Palette.ink).frame(maxWidth: .infinity).accessibilityHidden(true) }
                } end: {
                    Color.clear
                }
                .frame(minHeight: 52)
                ForEach(readings) { r in
                    Hairline()
                    Button { open(r) } label: { row(r, units, stacked) }
                        .buttonStyle(RowPress())
                        .accessibilityIdentifier("reading-\(r.signal.id)")
                }
            }
            // The usual, once behind every row.
            .background {
                if !stacked { columns { Color.clear } strip: { StripBand(inset: 0) } end: { Color.clear } }
            }
            .padding(.horizontal, 16)
            Hairline()
            Text("Each small line is one of the 30 days before. Your usual is where most of them fall.")
                .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
        }
        .panelSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.readings")
    }

    /// The rows' three columns, the same for each so the strips line up.
    private func columns(@ViewBuilder _ words: () -> some View, @ViewBuilder strip: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 12) {
            words().frame(maxWidth: .infinity, alignment: .leading)
            strip().frame(maxWidth: .infinity)
            end().frame(width: 12)
        }
    }

    @ViewBuilder private func row(_ r: Reading, _ units: Units, _ stacked: Bool) -> some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(r.signal.name).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
            BigValue(value: r.signal.write(r.latest.value, units), unit: r.signal.unit(units))
            if r.soFar {
                Text("So far today").font(.app(.small)).foregroundStyle(Palette.muted)
            } else if r.age > 0 {
                Text(Fmt.relativeDay(r.latest.date, today: today)).font(.app(.small)).foregroundStyle(Palette.muted)
            } else {
                UsualChip(at: r.at)
            }
        }
        .multilineTextAlignment(.leading)
        let strip = Group {
            if !r.soFar { UsualStrip(point: r.latest, past: Array(r.points.dropLast()), format: r.write(units), old: r.age > 0, showsBand: stacked) }
        }
        Group {
            if stacked {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) { words; strip }.frame(maxWidth: .infinity, alignment: .leading)
                    Chevron()
                }
            } else {
                columns { words } strip: { strip } end: { Chevron() }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 76)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
