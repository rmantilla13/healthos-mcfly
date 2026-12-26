import SwiftUI

/// The same amounts over a range of days (OverTime in src/pages/Nutrition.tsx): each in a lane of its own, then protein,
/// carbs and fat together, which days have anything, patterns, and which app counts. A day with nothing logged is a gap,
/// never a zero, and a target is one the person set, drawn as a plain line.
struct FoodOverTimeView: View {
    let mode: NutritionMode
    let tabs: PageTabs
    let log: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.nutritionReads) private var reads
    @State private var data = Loaded<NutritionData?>()

    /// "Day" is a range only where there's data by the hour.
    static func days(_ shared: Int) -> Int { shared == ChartRange.day.days ? 30 : shared }

    var body: some View {
        let days = Self.days(dashboard.rangeDays)
        DuoPage { _ in FoodOverTimePage(mode: mode, tabs: tabs, data: $data, log: log) }
            .refreshable { await dashboard.load() }
            .reads($data, days) { try await reads.totals($0, days, true) }
    }
}

/// An amount over the range, in the person's own unit.
struct FoodSeries: Identifiable {
    /// The first four always show; the rest are one press away.
    static let lanes = ["energy_kcal", "protein_g", "water_ml", "caffeine_mg", "fiber_g", "sugar_g", "sat_fat_g", "sodium_mg", "alcohol_drinks"]
    static let cards = ["energy_kcal": "nutrition.energy", "protein_g": "nutrition.protein", "water_ml": "nutrition.water"]

    let key: String
    let units: Units
    let points: [Point]
    /// What the chart draws: the days, or an average day in each week.
    let bars: [Point]
    var id: String { key }
    var name: String { FoodText.name(key) }
    var first: Bool { Self.lanes.prefix(4).contains(key) }

    init(_ key: String, _ data: NutritionData, mode: NutritionMode, units: Units) {
        (self.key, self.units) = (key, units)
        points = Self.points(key, data, mode: mode, units: units)
        bars = Self.byWeek(data) ? ChartMath.finished(points, today: data.today).weekly(days: 365) : points
    }

    static func byWeek(_ data: NutritionData) -> Bool { Fmt.daysBetween(data.start, data.end) > 90 }

    /// Water and caffeine count from every app, so they're kept apart. For someone who logs alcohol, a logged day without
    /// any is a day with none: an average of only the days they drank would mislead.
    static func points(_ key: String, _ data: NutritionData, mode: NutritionMode, units: Units) -> [Point] {
        guard mode.shows(key) else { return [] }
        let none: Double? = key == "alcohol_drinks" && data.days.contains { ($0.values[key] ?? 0) != 0 } ? 0 : nil
        let kept = switch key {
        case "water_ml": data.water
        case "caffeine_mg": data.caffeine
        default: data.days.compactMap { d in (d.values[key] ?? none).map { Point(date: d.date, value: $0) } }
        }
        return kept.map { Point(date: $0.date, value: $0.value / FoodText.perUnit(key, units)) }
    }

    func value(on date: String) -> Double? { bars.first { $0.date == date }?.value }
    /// A value of this chart, in words.
    func written(_ v: Double) -> String { FoodText.written(key, v * FoodText.perUnit(key, units), units) }
    func parts(_ v: Double) -> (value: String, unit: String) { FoodText.parts(key, v * FoodText.perUnit(key, units), units) }
}

struct FoodOverTimePage: View {
    let mode: NutritionMode
    let tabs: PageTabs
    @Binding var data: Loaded<NutritionData?>
    let log: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @State private var more = false
    @State private var day: String?

    var body: some View {
        DuoScroll {
            VStack(alignment: .leading, spacing: 14) {
                DuoPair {
                    tabs
                } second: {
                    RangeFilters(days: Binding(get: { FoodOverTimeView.days(dashboard.rangeDays) }, set: { dashboard.rangeDays = $0 }))
                }
                if let shown = data.data ?? nil {
                    if let error = data.error { Loading(error: error, what: "all of this range") { data.again += 1 } }
                    content(shown).refreshing(data.loading)
                } else {
                    Loading(error: data.error, what: "what you logged") { data.again += 1 }
                }
                NutritionFoot()
            }
            .padding(.vertical, 16)
        }
        // A day pointed at isn't in another range.
        .onChange(of: dashboard.rangeDays) { day = nil }
    }

    @ViewBuilder private func content(_ data: NutritionData) -> some View {
        let units = dashboard.units
        let series = { (key: String) in FoodSeries(key, data, mode: mode, units: units) }
        let lanes = FoodSeries.lanes.filter { FoodSeries.cards[$0].map(dashboard.cardShown) ?? true }.map(series).filter { !$0.points.isEmpty }
        if data.days.isEmpty && lanes.isEmpty {
            Panel {
                Empty("Nothing logged in these days", "What you log shows here, day by day. A food app such as MyFitnessPal, Cronometer, Lose It!, MacroFactor or Yazio can fill it in too: turn on Apple Health in that app, and this iPhone sends it the next time it syncs.") {
                    Button("Log something", action: log).buttonStyle(.btn)
                }
            }
            .duoOneSide()
        } else {
            let front = lanes.filter(\.first), drawn = more || front.isEmpty ? lanes : front
            let split = dashboard.cardShown("nutrition.macros") ? FoodTotals.split.map { (series: series($0.key), color: $0.color) } : []
            DuoPair {
                VStack(alignment: .leading, spacing: 14) {
                    if !lanes.isEmpty { byDay(data, drawn, hidden: front.isEmpty ? 0 : lanes.count - front.count) }
                    if split.contains(where: { !$0.series.points.isEmpty }) { together(data, split, drawn) }
                }
            } second: {
                VStack(alignment: .leading, spacing: 14) {
                    if dashboard.cardShown("nutrition.logged") { DaysLogged(data: data) }
                    if mode.showsAmounts, dashboard.cardShown("nutrition.insights") { patterns(data.insights) }
                    WhichApp(data: data)
                    HiddenHere(ids: Cards.all.filter { $0.page == .nutrition }.map(\.id))
                }
            }
        }
    }

    // MARK: Day by day

    private func words(_ date: String, _ data: NutritionData) -> String {
        FoodSeries.byWeek(data) ? ChartMath.weekLabel(date) : date == data.today ? "So far today" : Fmt.day(date, "EEEMMMd")
    }

    private func table(_ data: NutritionData, _ all: [FoodSeries]) -> ChartTable {
        ChartTable(columns: [FoodSeries.byWeek(data) ? "Average day in" : "Day"] + all.map(\.name),
                   rows: Set(all.flatMap { $0.bars.map(\.date) }).sorted().map { date in [words(date, data)] + all.map { s in s.value(on: date).map(s.written) ?? "" } })
    }

    private func byDay(_ data: NutritionData, _ drawn: [FoodSeries], hidden: Int) -> some View {
        let byWeek = FoodSeries.byWeek(data)
        return ChartPanel(title: byWeek ? "Week by week" : "Day by day", note: byWeek ? "An average day in each week" : nil,
                          legend: drawn.contains { data.targets?[$0.key] != nil } ? ChartLegend([.init(label: "Your target", color: Palette.mark, kind: .dash)]) : nil,
                          table: table(data, drawn)) {
            VStack(spacing: 0) {
                ForEach(drawn) { s in
                    if s.id != drawn.first?.id { Hairline() }
                    lane(s, data)
                }
            }
            if hidden > 0 { Button(more ? "Show fewer" : "Show \(hidden) more") { more.toggle() }.buttonStyle(.btn) }
        }
    }

    private func lane(_ s: FoodSeries, _ data: NutritionData) -> some View {
        let byWeek = FoodSeries.byWeek(data)
        let whole = ChartMath.finished(s.points, today: data.today), mean = whole.average
        let at = day.map { s.value(on: $0) } ?? mean ?? s.points.last?.value
        return VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name(s)
                    Spacer(minLength: 0)
                    value(at, s)
                }
                VStack(alignment: .leading, spacing: 0) {
                    name(s)
                    value(at, s)
                }
            }
            Text(day.map { words($0, data) } ?? (mean == nil ? "So far today" : "Average of \(whole.count) logged \(whole.count == 1 ? "day" : "days")"))
                .font(.app(.small)).foregroundStyle(Palette.muted).frame(minHeight: 24)
            StackedBars(points: s.bars, format: s.written, tick: Self.tick, label: "\(s.name), \(byWeek ? "week by week" : "day by day")", height: 124, from: bar(data.start, data), to: bar(data.end, data),
                        cursor: $day, periodLabel: byWeek ? ChartMath.weekLabel : Fmt.longDate, goal: data.targets?[s.key].map { $0 / FoodText.perUnit(s.key, s.units) }, partial: data.today, stepDays: byWeek ? 7 : 1)
        }
        .padding(.vertical, 10)
    }

    private func name(_ s: FoodSeries) -> some View {
        Text(s.name).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).frame(minHeight: 44).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func value(_ v: Double?, _ s: FoodSeries) -> some View {
        if let v {
            let (value, unit) = s.parts(v)
            BigValue(value: value, unit: unit)
        } else {
            Text("Nothing logged").font(.app(.small)).foregroundStyle(Palette.muted)
        }
    }

    /// The Monday a bar starts on, when a bar is a week.
    private func bar(_ date: String, _ data: NutritionData) -> String { FoodSeries.byWeek(data) ? Point.weekStart(date) : date }

    /// As many decimals as an axis needs, two at most.
    private static let tick: TickFormat = { v, step in Fmt.number(v, min(2, ChartMath.stepDigits(step))) }

    // MARK: Protein, carbs and fat

    private func together(_ data: NutritionData, _ split: [(series: FoodSeries, color: Color)], _ drawn: [FoodSeries]) -> some View {
        let byWeek = FoodSeries.byWeek(data)
        let all = split.map(\.series)
        // Those with a lane have their average there.
        let typical = all.filter { s in !drawn.contains { $0.key == s.key } }.compactMap { s in
            ChartMath.finished(s.points, today: data.today).average.map { "\(s.written($0)) \(s.name.lowercased())" }
        }
        let rows = Set(all.flatMap { $0.bars.map(\.date) }).sorted().map { date in
            BarRow(date: date, values: Dictionary(uniqueKeysWithValues: all.compactMap { s in s.value(on: date).map { (s.key, $0) } }))
        }
        return ChartPanel(title: "Protein, carbs and fat", table: table(data, all)) {
            if !typical.isEmpty { Text("On average \(FoodText.listed(typical)) a day").font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
            ChartLegend(split.map { .init(label: $0.series.name, color: $0.color) })
            StackedBars(rows: rows, series: split.map { BarSeries(key: $0.series.key, label: $0.series.name, color: $0.color) }, format: { "\(FoodText.number($0)) g" }, tick: Self.tick,
                        label: "Protein, carbs and fat, \(byWeek ? "week by week" : "day by day")", from: bar(data.start, data), to: bar(data.end, data), cursor: $day,
                        periodLabel: byWeek ? ChartMath.weekLabel : Fmt.longDate, partial: data.today, stepDays: byWeek ? 7 : 1)
        }
    }

    // MARK: Patterns

    private func patterns(_ found: [Pattern]) -> some View {
        Panel("What tends to go together", note: "That doesn't show that one causes the other") {
            if found.isEmpty {
                Text("Nothing stands out yet. With enough days of both, healthOS looks at caffeine and that night's sleep, and at alcohol and the next morning's heart rate variability.")
                    .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(found) { p in
                        if p.id != found.first?.id { Hairline() }
                        PanelRow(p.text, note: p.detail, icon: HomeInsightsCard.symbol(p.icon ?? ""))
                    }
                }
            }
        }
    }
}

/// Every day of the range, filled where something was logged: a record, not a streak. Up to a month it's a calendar with
/// the dates in it. Longer, each week is a column with the months above.
struct DaysLogged: View {
    let data: NutritionData
    @State private var width: CGFloat = 326

    struct Cell: Identifiable, Equatable {
        let date: String
        /// From 0.
        let week: Int
        /// Monday is 0.
        let weekday: Int
        let on: Bool
        var id: String { date }
        var first: Bool { date.hasSuffix("-01") }
    }

    static func cells(_ data: NutritionData) -> [Cell] {
        let on = Set(data.days.map(\.date))
        let before = Fmt.daysBetween(Point.weekStart(data.start), data.start)
        return FoodMath.dates(from: data.start, to: data.end).enumerated().map { i, date in
            Cell(date: date, week: (i + before) / 7, weekday: (i + before) % 7, on: on.contains(date))
        }
    }

    /// Every other month of a year: a phone hasn't room for twelve.
    static func months(_ cells: [Cell]) -> [Cell] {
        let firsts = cells.filter(\.first)
        return firsts.count < 6 ? firsts : firsts.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
    }

    var body: some View {
        let cells = Self.cells(data), count = cells.count, on = cells.filter(\.on).count
        ChartPanel(title: "Logged on \(on) of \(count) days",
                   table: ChartTable(columns: ["Day", "Counted from", "Also logged in"], rows: data.days.map { [Fmt.day($0.date, "EEEMMMd"), $0.app, FoodText.listed($0.otherApps)] })) {
            Group { if count > 31 { weeks(cells) } else { month(cells) } }
                .font(.app(.small))
                .foregroundStyle(Palette.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Something was logged on \(on) of the last \(count) days")
        }
    }

    private func month(_ cells: [Cell]) -> some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow { ForEach(["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"], id: \.self) { Text($0).frame(maxWidth: .infinity) } }
            ForEach(0...(cells.last?.week ?? 0), id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { weekday in
                        if let c = cells.first(where: { $0.week == week && $0.weekday == weekday }) {
                            Text(c.first ? Fmt.day(c.date, "MMM") : String(Int(c.date.suffix(2)) ?? 0))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .foregroundStyle(c.on ? Palette.surface : Palette.muted)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                                .background(c.on ? Palette.accent : .clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        } else {
                            Color.clear.frame(height: 1)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 420)
    }

    private func weeks(_ cells: [Cell]) -> some View {
        let columns = CGFloat((cells.last?.week ?? 0) + 1), side = max(1, (width - 2 * (columns - 1)) / columns), step = side + 2
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                Text(" ")
                ForEach(Self.months(cells)) { Text(Fmt.day($0.date, "MMM")).fixedSize().offset(x: CGFloat($0.week) * step) }
            }
            Canvas { context, _ in
                for c in cells {
                    let box = CGRect(x: CGFloat(c.week) * step, y: CGFloat(c.weekday) * step, width: side, height: side)
                    context.fill(Path(roundedRect: box, cornerRadius: min(Radius.control, side / 2)), with: .color(c.on ? Palette.accent : Palette.line))
                }
            }
            .frame(height: 7 * step - 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }
}

/// Food apps copy each other through Apple Health, so one counts for each day. This says which, for days in more than one.
private struct WhichApp: View {
    let data: NutritionData
    @Environment(Dashboard.self) private var dashboard
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let apps = data.apps + (data.app.map { data.apps.contains($0) ? [] : [$0] } ?? [])
        if apps.count > 1 {
            Panel("Which app counts") {
                ProfileField("When two apps have the same day, use", hint: "Food apps copy each other's logs, so healthOS counts one a day and never adds them up.") {
                    Picker("When two apps have the same day, use", selection: Binding(get: { data.app ?? "" }, set: save)) {
                        Text("The one with the most in it").tag("")
                        ForEach(apps, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(minHeight: 44)
                    .disabled(saving)
                }
                Problem(error)
            }
        }
    }

    private func save(_ app: String) {
        (saving, error) = (true, nil)
        Task {
            do {
                _ = try await dashboard.save(settings: ["nutritionApp": app.isEmpty ? NSNull() : app], reload: true)
            } catch {
                if !APIClient.isCancellation(error) { self.error = error.localizedDescription }
            }
            saving = false
        }
    }
}
