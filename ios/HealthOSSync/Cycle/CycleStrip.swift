import Charts
import SwiftUI

/// This cycle as one strip of days, up to the last one the next period is likely to start on (src/components/cycle/
/// Strip.tsx). A day's colour says what it is; its height is how fertile it is, on the days that have an estimate. Days
/// still to come are lighter.
struct CycleStrip: View {
    let data: CycleData
    let current: CycleData.Current
    let estimate: CycleData.Estimate
    @State private var picked: Int?
    @State private var width: CGFloat = 340

    private static let height: CGFloat = 136
    /// What the days stand on (from the bottom), and how tall a day without an estimate is.
    private static let floor: Double = 44
    private static let low: Double = 14
    private static let tall: Double = 46

    private struct OnDay: Identifiable {
        let date: String
        let at: Int
        let what: CycleDayIs
        var id: Int { at }
        var x: Double { Double(at) + 0.5 }
        var top: Double { CycleStrip.floor + CycleStrip.low + (what.chance ?? 0) * CycleStrip.tall }
        var words: String { what.words.isEmpty ? "Nothing noted" : what.words.joined(separator: ", ") }
    }

    var body: some View {
        let read = CycleDayReader(data)
        let n = max(Fmt.daysBetween(current.start, estimate.nextPeriod.latest) + 1, current.day, 1)
        let days = (0..<n).map { i in
            let date = Day.add(current.start, i)
            return OnDay(date: date, at: i, what: read(date))
        }
        ChartPanel(title: "This cycle, day by day", legend: Self.legend(days.map(\.what), fertile: "Fertile, taller when more so"),
                  table: ChartTable(columns: ["Date", "Day", "What it is"], rows: days.map { [Fmt.day($0.date, "EEEMMMd"), "\($0.what.day ?? $0.at + 1)", $0.words] }), bare: true) {
            chart(days)
        }
    }

    /// Only the kinds of day a chart draws.
    static func legend(_ days: [CycleDayIs], fertile: String = CycleKind.fertile.name) -> ChartLegend {
        ChartLegend(CycleKind.allCases.filter { kind in days.contains { $0.kind == kind } }.map {
            .init(label: $0 == .fertile ? fertile : $0.name, color: $0.color.color, kind: $0 == .start ? .dash : .square)
        })
    }

    private func chart(_ days: [OnDay]) -> some View {
        let n = days.count, today = current.day - 1
        let step = width / CGFloat(n)
        let bar = max(3, step - min(4, step / 4))
        let radius = min(4, bar / 2)
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
        // A date for each week since it started, or for every second one when they wouldn't fit.
        let weeks = 7 * max(1, Int((46 / (7 * step)).rounded(.up)))
        return Chart {
            ForEach(days) { d in
                BarMark(x: .value("Day", d.x), yStart: .value("Floor", Self.floor), yEnd: .value("Fertile", d.top), width: .fixed(bar))
                    .foregroundStyle(d.what.kind == .start ? .clear : (d.what.kind?.color.color ?? Palette.line).opacity(d.at > today ? 0.6 : 1))
                    .clipShape(shape)
                    .accessibilityLabel("Day \(d.what.day ?? d.at + 1), \(Fmt.day(d.date))\(d.at == today ? ", today" : "")")
                    .accessibilityValue(d.words)
                    .annotation(position: .overlay, spacing: 0) {
                        if d.what.kind == .start { shape.stroke(Palette.data3, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: bar, height: d.top - Self.floor) }
                    }
            }
            if let d = days.first(where: \.what.ovulation) {
                // Above the tallest day there can be, so it never sits on the one beside it.
                RuleMark(x: .value("Day", d.x), yStart: .value("From", d.top + 2), yEnd: .value("To", 116)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1)).accessibilityHidden(true)
                PointMark(x: .value("Day", d.x), y: .value("Ovulation", 116))
                    .symbol { Rectangle().fill(Palette.accent).frame(width: 6, height: 6).rotationEffect(.degrees(45)) }
                    .annotation(position: .top, spacing: 1, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Text("Ovulation").font(.axis).foregroundStyle(Palette.muted) }
                    .accessibilityHidden(true)
            }
            if let d = days.first(where: { $0.at == today }) {
                PointMark(x: .value("Day", d.x), y: .value("Today", Self.floor - 6))
                    .symbol { TodayMark().fill(Palette.ink).frame(width: 8, height: 6) }
                    .annotation(position: .bottom, spacing: 1, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Text("Today").font(.axis).foregroundStyle(Palette.muted) }
                    .accessibilityHidden(true)
            }
            ForEach(days.filter { $0.at % weeks == 0 }) { d in
                PointMark(x: .value("Day", d.x), y: .value("Date", 7))
                    .symbol { Color.clear.frame(width: 1, height: 1) }
                    .annotation(position: .overlay, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Text(Fmt.day(d.date)).font(.axis).foregroundStyle(Palette.muted) }
                    .accessibilityHidden(true)
            }
            if let d = days.first(where: { $0.at == picked }) {
                PointMark(x: .value("Day", d.x), y: .value("Fertile", (d.top + Self.floor) / 2))
                    .symbol { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.ink, lineWidth: 2).frame(width: bar + 4, height: d.top - Self.floor + 4) }
                    .annotation(position: d.at * 2 > n ? .leading : .trailing, spacing: 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip {
                            Text("Day \(d.what.day ?? d.at + 1), \(Fmt.day(d.date, "EEEMMMd"))").font(.app(.small, weight: .semibold))
                            ForEach(d.what.words, id: \.self) { Text($0) }
                        }
                        .fixedSize()
                    }
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: 0...Double(n), range: .plotDimension(padding: 0))
        .chartYScale(domain: 0...Double(Self.height), range: .plotDimension(padding: 0))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartScrub(Binding(get: { nil }, set: { (at: Double?) in if let at { picked = min(n - 1, max(0, Int(at))) } }))
        .onChange(of: data.today) { picked = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .frame(height: Self.height)
        .accessibilityLabel("This cycle, day by day. Today is day \(current.day).")
    }
}

/// The small triangle under today.
private struct TodayMark: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.addLines([CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]); p.closeSubpath() }
    }
}
