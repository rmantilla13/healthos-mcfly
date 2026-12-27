import Charts
import SwiftUI

/// A night in minutes after 18:00, so an evening and the small hours after it sit side by side, or a week's average of them.
struct NightSpan: Equatable {
    let date: String
    let bed: Double
    let wake: Double
    let hours: Double?

    /// 330 is "11:30 PM".
    static func clock(_ minutes: Double) -> String { Fmt.clockTime(Fmt.eveningClock(minutesAfter18: minutes)) }

    /// Each night on the evening's clock, or each week's average past three months.
    static func of(_ nights: [SleepTiming.Night], slept: [Point], days: Int) -> [NightSpan] {
        let wake = nights.map { Point(date: $0.date, value: $0.wakeMin + 360) }.weekly(days: days)
        // Not the nights' own hours, which are rounded too.
        let hours = Dictionary(slept.weekly(days: days).map { ($0.date, $0.value) }) { $1 }
        return zip(nights.map { Point(date: $0.date, value: $0.bedMin) }.weekly(days: days), wake).map { NightSpan(date: $0.date, bed: $0.value, wake: $1.value, hours: hours[$0.date]) }
    }
}

/// Many nights (the web's src/charts/Night.tsx BedToWake), each a bar from falling asleep to waking, with the evening at
/// the top. `usual` draws the usual bedtime and wake-up across them.
struct BedToWakeChart: View {
    let nights: [NightSpan]
    var usual: (bed: Double, wake: Double)?
    var from: String?
    var to: String?
    var cursor: Binding<String?>?
    var periodLabel: (String) -> String = Fmt.longDate
    var stepDays = 1
    @State private var own: String?
    @State private var width: CGFloat = 340

    private static let height: CGFloat = 300

    var body: some View {
        if nights.isEmpty { NoChartData(height: Self.height) } else { chart }
    }

    private var chart: some View {
        let first = min(nights.map(\.bed).min()!, usual?.bed ?? .infinity), last = max(nights.map(\.wake).max()!, usual?.wake ?? -.infinity)
        let step = last - first > 14 * 60 ? 240.0 : 120
        let top = (first / step).rounded(.down) * step
        let ticks = Array(stride(from: top, through: top + ((last - top) / step).rounded(.up) * step, by: step))
        let start = from ?? nights[0].date, end = to ?? nights[nights.count - 1].date
        let span = max(0, Fmt.daysBetween(start, end))
        let slot = (width - 50) / CGFloat(span / stepDays + 1)
        let bar = max(1, min(24, slot > 5 ? slot - 2 : slot * 0.8))
        let half = TimeInterval(stepDays) * 43_200
        let picked = cursor?.wrappedValue ?? own
        return Chart {
            // A longer range's nights stay up while a shorter one's are on their way: only those on the axis are drawn.
            ForEach(nights.filter { $0.date >= start && $0.date <= end }, id: \.date) { n in
                BarMark(x: .value("Night", Fmt.chartDate(n.date)), yStart: .value("Bedtime", -n.bed), yEnd: .value("Wake-up", -n.wake), width: .fixed(bar))
                    .foregroundStyle(Palette.accent)
                    .cornerRadius(min(4, bar / 2))
                    .opacity(picked != nil && picked != n.date ? 0.55 : 1)
                    .accessibilityLabel(periodLabel(n.date))
                    .accessibilityValue([words(n), n.hours.map(asleep)].compactMap { $0 }.joined(separator: ", "))
            }
            if let usual {
                ForEach([usual.bed, usual.wake], id: \.self) { at in
                    RuleMark(y: .value("Usual", -at)).foregroundStyle(Palette.mark).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4])).accessibilityHidden(true)
                }
            }
            if let own, let n = nights.first(where: { $0.date == own }) {
                PointMark(x: .value("Night", Fmt.chartDate(n.date)), y: .value("Middle", -(n.bed + n.wake) / 2))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                    .annotation(position: Fmt.daysBetween(start, n.date) * 2 > span ? .leading : .trailing, spacing: bar / 2 + 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTip {
                            TipRow(value: words(n), label: periodLabel(n.date))
                            if let hours = n.hours { Text(asleep(hours)) }
                        }
                    }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: Fmt.chartDate(start).addingTimeInterval(-half)...Fmt.chartDate(end).addingTimeInterval(half))
        .chartYScale(domain: -ticks.last!...(-top))
        .chartYAxis { ValueAxis(ticks: ticks.map { -$0 }, format: { v, _ in DayMath.hourLabel(Int(-v / 60) + 18) }).marks }
        .chartXAxis { DayAxis(from: start, span: span, width: width, step: stepDays, bars: true).marks }
        .chartScrub(Binding(get: { nil }, set: { (at: Date?) in
            guard let at else { return }
            own = nights.min { abs(Fmt.chartDate($0.date).timeIntervalSince(at)) < abs(Fmt.chartDate($1.date).timeIntervalSince(at)) }?.date
            cursor?.wrappedValue = own
        }))
        // Pointing at another chart of the same nights puts this one's words away.
        .onChange(of: cursor?.wrappedValue) { _, day in if day != own { own = nil } }
        .onChange(of: nights) { own = nil }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .duoChartHeight(Self.height)
        .accessibilityLabel("When each night began and ended")
    }

    private func words(_ n: NightSpan) -> String { "\(NightSpan.clock(n.bed)) to \(NightSpan.clock(n.wake))" }
    private func asleep(_ hours: Double) -> String { "\(Fmt.hoursMinutes(hours)) asleep" }
}
