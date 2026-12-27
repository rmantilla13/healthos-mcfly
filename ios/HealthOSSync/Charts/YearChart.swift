import SwiftUI

/// How strongly each day of a year is coloured (the web's src/charts/Year.tsx).
struct YearShades {
    static let count = 5
    /// The shade of each reading as it's written, lowest first: days that read the same look the same.
    private(set) var steps: [(written: String, shade: Int)] = []

    init(_ points: [Point], format: (Double) -> String) {
        // The ends leave out the highest and lowest one in twenty, so one odd day can't make all the others look the
        // same. Each day's usual counts too, so a steady reading looks steady.
        let sorted = points.flatMap { [$0.value, $0.low ?? $0.value, $0.high ?? $0.value] }.sorted()
        guard !sorted.isEmpty else { return }
        let low = sorted[Int(Double(sorted.count - 1) * 0.05)], high = sorted[Int((Double(sorted.count - 1) * 0.95).rounded(.up))]
        let step = (high - low) / Double(Self.count)
        for v in points.map(\.value).sorted() where steps.last?.written != format(v) {
            steps.append((format(v), min(Self.count - 1, max(0, Int(((v - low) / (step == 0 ? 1 : step)).rounded(.down))))))
        }
    }

    func shade(_ written: String) -> Int { steps.first { $0.written == written }?.shade ?? 0 }

    /// The shades that are there, and the numbers where the lightest ends and the darkest begins; nil with only one.
    var key: (first: Int, last: Int, low: String, high: String)? {
        guard let first = steps.first?.shade, let last = steps.last?.shade, first != last else { return nil }
        return (first, last, steps.last { $0.shade == first }!.written, steps.first { $0.shade == last }!.written)
    }
}

/// A year as a calendar: a square for each day, a column for each week, stronger the higher the reading. Days outside
/// the person's usual have a ring. It scrolls sideways inside itself, starting at the newest week.
struct YearChart: View {
    let points: [Point]
    let from: String
    let to: String
    let format: (Double) -> String
    let label: String
    /// The day pointed at, and where the part on screen began then.
    @State private var picked: (day: String, left: CGFloat?)?
    @State private var width: CGFloat = 340

    /// Room for the weekdays on the left, which stay put, and the months along the top.
    private static let left: CGFloat = 34, top: CGFloat = 20
    private static let colors = (1...YearShades.count).map { ColorToken.accent.over(.surface, Double($0) / Double(YearShades.count)).color }

    private var monday: String { Point.weekStart(from) }
    private var weeks: Int { Fmt.daysBetween(monday, to) / 7 + 1 }
    /// As wide as there's room for. When that's too small to see and touch, wide enough, with half a week cut off at the
    /// edge to show that there's more to scroll to.
    private var cell: CGFloat {
        let room = max(1, width - Self.left), fits = room / CGFloat(weeks)
        return fits >= 13 ? min(fits, 18) : room / ((room / 18).rounded(.up) - 0.5)
    }

    private func place(_ day: String) -> CGPoint {
        let n = Fmt.daysBetween(monday, day)
        return CGPoint(x: CGFloat(n / 7) * cell, y: Self.top + CGFloat(n % 7) * cell)
    }

    var body: some View {
        let shades = YearShades(points, format: format)
        VStack(alignment: .leading, spacing: 14) {
            key(shades)
            HStack(alignment: .top, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    ForEach([0, 2, 4, 6], id: \.self) { row in
                        Text(Fmt.day(Day.add(monday, row), "EEE")).font(.axis).foregroundStyle(Palette.muted).fixedSize()
                            .frame(height: cell).offset(y: Self.top + CGFloat(row) * cell)
                    }
                }
                .frame(width: Self.left, alignment: .leading)
                .accessibilityHidden(true)
                ScrollView(.horizontal, showsIndicators: false) { calendar(shades) }
                    .defaultScrollAnchor(.trailing)
                    .coordinateSpace(.named("year"))
            }
            .frame(height: Self.top + cell * 7, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .onChange(of: points) { picked = nil }
    }

    private func outside(_ p: Point) -> Bool { Against(p, format: format)?.tone != nil }

    @ViewBuilder private func key(_ shades: YearShades) -> some View {
        let ringed = points.contains(where: outside)
        if shades.key != nil || ringed {
            WrapLayout(spacing: 16, lineSpacing: 4) {
                if let k = shades.key {
                    HStack(spacing: 6) {
                        Text("\(k.low) or less")
                        HStack(spacing: 2) { ForEach(k.first...k.last, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(Self.colors[$0]).frame(width: 10, height: 10) } }
                        Text("\(k.high) or more")
                    }
                    .accessibilityElement(children: .combine)
                }
                if ringed {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.watch, lineWidth: 2).frame(width: 10, height: 10)
                        Text(Usual.outsideName(points))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
        }
    }

    private func calendar(_ shades: YearShades) -> some View {
        let days = Dictionary(points.map { ($0.date, $0) }) { $1 }
        return Canvas { context, _ in
            for (month, week) in months {
                context.draw(Text(Fmt.day("\(month)-01", month.hasSuffix("-01") ? "MMMyyyy" : "MMM")).font(.axis).foregroundStyle(Palette.muted),
                             at: CGPoint(x: CGFloat(week) * cell, y: 8), anchor: .leading)
            }
            for i in 0...max(0, Fmt.daysBetween(from, to)) {
                let day = Day.add(from, i), p = days[day], ring = p.map(outside) == true
                let square = CGRect(origin: place(day), size: CGSize(width: cell, height: cell))
                context.fill(Path(roundedRect: square.insetBy(dx: ring ? 4 : 1, dy: ring ? 4 : 1), cornerRadius: ring ? 1.5 : 3),
                             with: .color(p.map { Self.colors[shades.shade(format($0.value))] } ?? Palette.hover))
                if ring || day == picked?.day {
                    context.stroke(Path(roundedRect: square.insetBy(dx: 2, dy: 2), cornerRadius: 2.5), with: .color(day == picked?.day ? Palette.ink : Palette.watch), lineWidth: 2)
                }
            }
        }
        .frame(width: CGFloat(weeks) * cell, height: Self.top + cell * 7)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { tap in
                    let row = min(6, max(0, Int((tap.location.y - Self.top) / cell)))
                    let day = Day.add(monday, Int(tap.location.x / cell) * 7 + row)
                    picked = day >= from && day <= to ? (day, -geo.frame(in: .named("year")).minX) : nil
                })
            }
        }
        .overlay(alignment: .topLeading) { if let picked, let left = picked.left { tip(picked.day, days[picked.day], left: left) } }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(picked.map { said($0.day, days[$0.day]) } ?? "")
        // A swipe up or down reads the day after or before.
        .accessibilityAdjustableAction { way in
            let day = picked.map { Day.add($0.day, way == .increment ? 1 : -1) } ?? to
            if day >= from, day <= to { picked = (day, nil) }
        }
    }

    /// A month is named over the week its first day is in, if at least four of its weeks are here.
    private var months: [(String, Int)] {
        var all: [(month: String, week: Int)] = []
        for w in 0..<weeks {
            let month = String(Day.add(monday, w * 7 + 6).prefix(7))
            if all.last?.month != month { all.append((month, w)) }
        }
        return all.enumerated().filter { i, m in (i + 1 < all.count ? all[i + 1].week : weeks) - m.week >= 4 }.map { ($1.month, $1.week) }
    }

    private func said(_ day: String, _ p: Point?) -> String {
        [Fmt.day(day, "EEEMMMdyyyy"), p.map { format($0.value) } ?? "No reading", p.flatMap { Against($0, format: format)?.words }].compactMap { $0 }.joined(separator: ", ")
    }

    /// Beside its day, and inside the part of the year that was on screen.
    private func tip(_ day: String, _ p: Point?, left: CGFloat) -> some View {
        let at = place(day), room = width - Self.left, tall = Self.top + cell * 7
        return ChartTip {
            TipRow(value: p.map { format($0.value) } ?? "No reading", label: Fmt.day(day, "EEEMMMdyyyy"))
            if let at = p.flatMap({ Against($0, format: format) }) { Text(at.words) }
        }
        .fixedSize()
        .alignmentGuide(.leading) { d in
            let x = at.x - left > room / 2 ? at.x - 8 - d.width : at.x + cell + 8
            return -min(max(x, left), left + room - d.width)
        }
        .alignmentGuide(.top) { d in -max(0, min(at.y + cell / 2 - d.height / 2, tall - d.height)) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
