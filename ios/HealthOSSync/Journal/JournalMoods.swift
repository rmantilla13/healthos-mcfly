import Charts
import SwiftUI

/// The moods noted in the last 90 days, each a mark on its day. No line joins them: it would speak for the days without
/// one. Mood is drawn here and nowhere else.
struct JournalMoods: View {
    let noted: [JournalEntry]
    let today: String
    @State private var on: String?
    @State private var width: CGFloat = 340

    var body: some View {
        if noted.isEmpty {
            Panel(JournalWords.moodTitle) {
                Text(JournalWords.noMoods).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            ChartPanel(title: JournalWords.moodTitle, table: ChartTable(columns: ["Day", "Mood"], rows: noted.map {
                ["\(JournalText.day($0.date, today: today)), \(Fmt.clockTime($0.time))", $0.mood?.label ?? ""]
            })) {
                chart
                Text(JournalWords.marks(noted.compactMap(\.mood))).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var chart: some View {
        let from = Day.add(today, 1 - JournalText.recentDays), span = JournalText.recentDays - 1
        // Everything said on the day pointed at.
        let picked = noted.filter { $0.date == on }
        return Chart {
            ForEach(noted) { e in
                PointMark(x: .value("Day", Fmt.chartDate(e.date)), y: .value("Mood", e.mood?.rawValue ?? 0))
                    .symbol { Capsule().fill(Palette.accent).frame(width: 2, height: 14) }
                    .accessibilityLabel(JournalText.when(e, today: today))
                    .accessibilityValue(e.mood?.label ?? "")
            }
            ForEach(picked) { e in
                PointMark(x: .value("Day", Fmt.chartDate(e.date)), y: .value("Mood", e.mood?.rawValue ?? 0))
                    .symbol { Circle().fill(Palette.accent).frame(width: 10, height: 10) }
                    .accessibilityHidden(true)
            }
            if let first = picked.max(by: { ($0.mood?.rawValue ?? 0) < ($1.mood?.rawValue ?? 0) }) {
                PointMark(x: .value("Day", Fmt.chartDate(first.date)), y: .value("Mood", first.mood?.rawValue ?? 0))
                    .symbol { Color.clear.frame(width: 1, height: 1) }
                    .accessibilityHidden(true)
                    .annotation(position: Fmt.daysBetween(from, first.date) * 2 > span ? .leading : .trailing, spacing: 12, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip { TipRow(value: picked.compactMap { $0.mood?.label }.joined(separator: ", "), label: JournalText.day(first.date, today: today)) }
                    }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0.6...5.4)
        .chartXScale(domain: Fmt.chartDate(from)...Fmt.chartDate(today))
        .chartYAxis { ValueAxis(ticks: Mood.allCases.map { Double($0.rawValue) }, format: { v, _ in Mood(rawValue: Int(v))?.label ?? "" }).marks }
        .chartXAxis { DayAxis(from: from, span: span, width: width).marks }
        .chartScrub(Binding(get: { nil }, set: { (at: Date?) in
            guard let at else { return }
            on = noted.min { abs(Fmt.chartDate($0.date).timeIntervalSince(at)) < abs(Fmt.chartDate($1.date).timeIntervalSince(at)) }?.date
        }))
        .onChange(of: noted) { on = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .duoChartHeight(190)
        .accessibilityLabel(JournalWords.moodTitle)
    }
}
