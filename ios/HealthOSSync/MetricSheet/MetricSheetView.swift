import SwiftUI

/// One measurement up close (src/components/MetricSheet.tsx, GET /api/metric/:key), shown over the app by the shell for
/// `dashboard.showMetric(_:)`: the numbers that matter over a day, week, month or year, the days themselves over the
/// person's usual (GET /api/trends), and what it all means.
///
/// Opened on a range with nothing in it, it moves to its longest one and says so, since the page behind it may show an
/// older reading; something never measured says so instead, with no ranges to try. A server without the sheet (an older
/// Mac or LAN server) gets the same sheet built on the phone from its trends (MetricSheetFallback).
struct MetricSheetView: View {
    let request: MetricRequest
    @Environment(Dashboard.self) private var dashboard
    @State private var model: MetricSheetModel
    /// A year at once, with the usual, so changing range redraws without waiting.
    @State private var days = Loaded<Trends?>()
    @State private var again = 0

    init(request: MetricRequest) {
        self.request = request
        _model = State(initialValue: MetricSheetModel(key: request.key, range: request.range, date: request.date))
    }

    private struct Asked: Equatable {
        let what: String
        let generation: Int
        let again: Int
    }

    var body: some View {
        let key = request.key, date = request.date
        // The hours have a usual of their own, and what's read now and then has none.
        let wanted = model.range != .day && !SheetWords.nowAndThen.contains(key)
        let trends = days.data ?? nil
        SheetScaffold(title: key.name) {
            MetricSheetContent(
                key: key, range: model.range, day: Bindable(model).day, sheet: model.data,
                shown: !wanted || trends != nil || days.error != nil ? model.shown : nil,
                trends: wanted ? trends : nil, note: model.note, loading: model.loading, error: model.error,
                pick: { model.pick($0) }, retry: { again += 1 }, open: leave)
        }
        .task(id: Asked(what: model.asked, generation: dashboard.generation, again: again)) {
            await model.load(generation: dashboard.generation,
                             fromServer: { range, day in try await dashboard.fetch { try await $0.metricSheet(key, range: range, date: day) } },
                             onPhone: { range, day in try await MetricSheetFallback.load(key, range: range, date: day, dashboard: dashboard) })
        }
        .reads($days, wanted) { dashboard in
            wanted ? try await dashboard.trends(key == .hrv ? ["hrv_rmssd", "hrv_sdnn"] : [key.rawValue], days: 365, usual: true, date: date) : nil
        }
    }

    private func leave(for route: AppRoute) {
        dashboard.metricSheet = nil
        dashboard.open(route)
    }
}

/// The sheet's body for a state. Drawn from what it's given, so every state can be shown without a server.
struct MetricSheetContent: View {
    let key: MetricKey
    let range: MetricRange
    @Binding var day: String?
    /// The last sheet that arrived, of any range: the ranges there are, and whether it was ever measured.
    let sheet: MetricSheetData?
    /// The one to show, once there is one.
    let shown: MetricSheetData?
    var trends: Trends?
    /// Why a range the person didn't press is the pressed one.
    var note: String?
    var loading = false
    var error: String?
    var pick: (MetricRange) -> Void = { _ in }
    var retry: () -> Void = {}
    var open: (AppRoute) -> Void = { _ in }

    var body: some View {
        let writing = shown.map(key.writing)
        let daily = shown.flatMap { s in trends?[s.metric ?? key.rawValue]?.filter { $0.date >= s.from && $0.date <= s.to } }
        // Today's total is still growing, so it's never held against whole days.
        let last = shown.flatMap { $0.partialToday || $0.range == .day ? nil : daily?.last }
        let never = sheet?.neverMeasured == true
        // The ranges wait for the first answer, rather than showing and then going.
        if let sheet, !never { controls(sheet) }
        if let note {
            Text(note).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                .onAppear { AccessibilityNotification.Announcement(note).post() }
        }
        if never {
            Empty("No measurement yet", SheetWords.empty[key] ?? SheetWords.neverText) {
                WrapLayout(spacing: 8) {
                    if SheetWords.ownEntries.contains(key) {
                        Button("Add a measurement") { open(AppRoute(.body, query: ["tab": "metabolism"])) }.buttonStyle(.btnPrimary)
                    }
                    Button("Connect a device") { open(.integrations) }.buttonStyle(.btn)
                }
                .sheetOneSide()
            }
        } else if let shown, let writing {
            if shown.nothingToShow {
                Text(shown.emptyMessage).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    SheetFigures(sheet: shown, writing: writing, last: last)
                    if shown.range != .day {
                        SheetDays(sheet: shown, writing: writing, daily: daily)
                    } else if let day = shown.day, let series = day.metrics[key.rawValue] {
                        SheetHours(sheet: shown, day: day, series: series, writing: writing)
                    }
                    Text(shown.sourceText).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                .refreshing(loading)
            }
        } else {
            Loading(error: error, what: "these readings", retry: retry)
        }
        Explain(key, at: writing.flatMap { w in last.flatMap { Against($0, format: w.format) } }).padding(.top, 10)
    }

    /// The ranges, and on a day the day itself: beside them where both fit, under them on a phone.
    @ViewBuilder private func controls(_ sheet: MetricSheetData) -> some View {
        let ranges = Segmented("Range", value: Binding(get: { range }, set: pick), options: sheet.ranges.map { .init(value: $0, label: $0.label) })
        let days = DayNav(today: sheet.today, date: $day)
        if range != .day {
            if sheet.ranges.count > 1 { ranges.sheetOneSide() }
        } else if sheet.ranges.count < 2 {
            days.frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    ranges.frame(maxWidth: .infinity, alignment: .leading)
                    days.frame(maxWidth: .infinity, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ranges.sheetOneSide()
                    days.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }
}

/// Where the inner display's centred sheet may meet the iPhone Duo's fold (duo/design.md §2.7, D10). At regular width
/// the system centres the sheet on the display (653 points wide at x 149–802, open in landscape), so while the device
/// lies flat the fold runs down the sheet's middle; the system moves the sheet clear only of an active fold. The sheet
/// is its own scope and never splits, so it has no fold to read (`duoFold` is none inside it). So in a sheet wider than
/// any compact one, whatever can be tapped keeps to one side of the middle, clear of it by the fold's clearance. What's
/// only read (the figures, the chart) may cross it, as scrolling content may. Every iPhone's sheet and the outer
/// display's are compact, and nothing in them moves.
enum SheetMiddle {
    /// The widest a control on one side of the sheet's middle may be: half the column, less the clearance and a point
    /// more (so the screen's pixel rounding never brings an edge into the fold band), in a sheet whose column is wider
    /// than the compact band's (the system's centred sheet: 614 wide, so 294); nil, no limit, in every other.
    static func sideWidth(column: CGFloat?) -> CGFloat? {
        guard let column, column > DuoBand.compactMax else { return nil }
        return max(0, (column / 2 - DuoFold.clearance - 1).rounded(.down))
    }
}

private struct SheetOneSide: ViewModifier {
    @Environment(\.duoContentWidth) private var column

    func body(content: Content) -> some View {
        let width = SheetMiddle.sideWidth(column: column)
        // In a compact sheet both frames are empty (no size of their own), so nothing moves.
        content
            .frame(maxWidth: width, alignment: .leading)
            .frame(maxWidth: width == nil ? nil : .infinity, alignment: .leading)
    }
}

extension View {
    /// A control in the metric sheet that keeps to the leading side of the sheet's middle where the system centres the
    /// sheet (SheetMiddle); unchanged in a compact sheet.
    func sheetOneSide() -> some View { modifier(SheetOneSide()) }
}
