import SwiftUI

/// A month of the cycle (src/components/cycle/Calendar.tsx): what was logged, and for this cycle which days are
/// estimated to matter. Every day that's been opens to log it. It goes back as far as the entries that are loaded, so a
/// day can't be saved over without being seen.
struct CycleCalendar: View {
    let data: CycleData
    let units: Units
    let open: (String) -> Void
    /// "2026-12"; this month until another is chosen.
    @State private var chosen: String?

    /// How deep a fertile day's colour is: deepest on the most fertile.
    static func depth(_ chance: Double) -> Double { ((12 + chance * 34).rounded()) / 100 }

    /// The month's weeks from Monday, nil outside the month.
    static func weeks(_ month: String) -> [[String?]] {
        let first = "\(month)-01"
        let next = "\(Day.add(first, 32).prefix(7))-01"
        // 2024-01-01 was a Monday.
        let lead = ((Fmt.daysBetween("2024-01-01", first) % 7) + 7) % 7
        return (0..<Int((Double(lead + Fmt.daysBetween(first, next)) / 7).rounded(.up))).map { w in
            (0..<7).map { d in
                let date = Day.add(first, w * 7 + d - lead)
                return date >= first && date < next ? date : nil
            }
        }
    }

    private static let heads = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    /// Bleeding is already the day's colour.
    static func entry(_ day: CycleLogDay) -> Bool {
        day.spotting != nil || day.ovulationTest != nil || day.mucus != nil || day.bbt != nil || day.sexualActivity != nil || day.symptoms != nil || day.tempDisturbed != nil
    }

    private static func fields(_ d: CycleLogDay) -> CycleFields {
        CycleFields(flow: d.flow, periodStart: d.periodStart, spotting: d.spotting, ovulationTest: d.ovulationTest, mucus: d.mucus, bbt: d.bbt,
                    sexualActivity: d.sexualActivity, symptoms: d.symptoms, tempDisturbed: d.tempDisturbed)
    }

    var body: some View {
        let month = chosen ?? String(data.today.prefix(7))
        let first = "\(month)-01"
        let oldest = Day.add(data.today, 1 - CycleWords.days)
        let read = CycleDayReader(data)
        let logged = Dictionary(data.days.map { ($0.day.date, $0) }, uniquingKeysWith: { _, last in last })
        Panel(Fmt.day(first, "MMMMyyyy")) {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(Self.heads, id: \.self) { Text($0).font(.app(.small, weight: .medium)).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity) }
                }
                .accessibilityHidden(true)
                ForEach(Self.weeks(month), id: \.self) { week in
                    HStack(spacing: 4) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                            if let date { cell(date, read(date), logged[date], off: date > data.today || date < oldest) } else { Color.clear.frame(maxWidth: .infinity, minHeight: 48) }
                        }
                    }
                }
            }
            key
        } action: {
            HStack(spacing: 0) {
                IconButton("chevron.left", "The month before") { chosen = String(Day.add(first, -1).prefix(7)) }.disabled(first <= oldest)
                IconButton("chevron.right", "The month after") { chosen = String(Day.add(first, 32).prefix(7)) }.disabled(first > Day.add(data.today, 31))
            }
            .padding(.trailing, -12)
        }
    }

    private func cell(_ date: String, _ what: CycleDayIs, _ day: CycleLogDay?, off: Bool) -> some View {
        let today = date == data.today
        let entry = day.map { CycleWords.describe(Self.fields($0), units) } ?? ""
        return Button { open(date) } label: {
            VStack(spacing: 3) {
                Text(String(Int(date.suffix(2)) ?? 0)).font(.app(.text, weight: today ? .semibold : nil)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 3) {
                    if what.ovulation { OvulationMark() }
                    if let day, Self.entry(day) { EntryMark() }
                }
                .frame(height: 6)
            }
            .foregroundStyle(off && what.kind == nil ? Palette.muted : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background { DayGround(kind: what.kind, chance: what.chance ?? 0) }
            .overlay { if today { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.ink, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(off)
        .accessibilityLabel(([today ? "Today" : nil, Fmt.day(date, "EEEEMMMMd")].compactMap { $0 } + what.words + (entry.isEmpty ? [] : [entry])).joined(separator: ", "))
    }

    private var key: some View {
        WrapLayout(spacing: 16, lineSpacing: 6) {
            item("Period") { swatch(.period) }
            item("Fertile, deeper when more so") { swatch(.fertile) }
            item("Next period may start") { swatch(.start) }
            item("Ovulation") { OvulationMark().padding(.horizontal, 2) }
            item("Something else logged") { EntryMark().padding(.horizontal, 2) }
        }
        .font(.app(.small))
        .foregroundStyle(Palette.muted)
    }

    private func swatch(_ kind: CycleKind) -> some View { DayGround(kind: kind, chance: 0.6, radius: 3).frame(width: 12, height: 12) }

    private func item(_ words: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 6) {
            mark()
            Text(words)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A day's colour in the calendar: a faint fill, and its edge at full strength. Days after ovulation have none here.
private struct DayGround: View {
    let kind: CycleKind?
    let chance: Double
    var radius: CGFloat = Radius.control

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch kind {
        case .period: shape.fill(ColorToken.data3.over(.surface, 0.34).color).overlay(shape.strokeBorder(Palette.data3))
        case .fertile: shape.fill(ColorToken.data2.over(.surface, CycleCalendar.depth(chance)).color).overlay(shape.strokeBorder(Palette.data2))
        case .start: shape.strokeBorder(Palette.data3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        case .after, nil: Color.clear
        }
    }
}

private struct OvulationMark: View {
    var body: some View { Rectangle().fill(Palette.accent).frame(width: 6, height: 6).rotationEffect(.degrees(45)) }
}

private struct EntryMark: View {
    var body: some View { Circle().fill(Palette.mark).frame(width: 6, height: 6) }
}
