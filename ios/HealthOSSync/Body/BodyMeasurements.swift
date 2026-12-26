import SwiftUI

/// What's charted on Body's Measurements tab: what a person can add, and cardio fitness.
private enum Measured: String, CaseIterable, Identifiable {
    case weight, bodyFat = "body_fat", leanMass = "lean_mass", vo2max
    var id: String { rawValue }
    var own: BodyMetric? { BodyMetric(rawValue: rawValue) }
    var name: String { own?.label ?? Signal.of(rawValue)!.name }
    func writing(_ units: Units) -> Writing { Writing(metric: rawValue, unit: own?.unit(units) ?? Signal.of(rawValue)!.unit) { Fmt.number($0, 1) } }
}

/// Weight, body fat, lean body mass and cardio fitness over the range, and what the person typed in themselves, which
/// is added and deleted here (src/pages/Measurements.tsx). A body's measurements are only ever stated: never coloured,
/// held against a usual, or called good or bad. An entry typed in wins its day over a device's reading.
struct BodyMeasurements: View {
    let tabs: PageTabs
    @Environment(Dashboard.self) private var dashboard
    @State private var trends = Loaded<Trends>()
    @State private var entries = Loaded<[BodyEntry]>()
    @State private var adding = false

    var body: some View {
        DuoPage { _ in BodyMeasurementsPage(tabs: tabs, trends: $trends, entries: $entries) { adding = true } }
            // A year whatever the range, so a chart with nothing in its range can say when the last one was.
            .reads($trends) { try await $0.trends(Measured.allCases.map(\.rawValue), days: 365) }
            .reads($entries) { d in try await d.fetchForThisSession { try await $0.bodyEntries()?.entries ?? [] } }
            .sheet(isPresented: $adding) { BodyEntrySheet(today: dashboard.today, demo: dashboard.status?.demo == true).environment(dashboard) }
    }
}

struct BodyMeasurementsPage: View {
    let tabs: PageTabs
    @Binding var trends: Loaded<Trends>
    @Binding var entries: Loaded<[BodyEntry]>
    let add: () -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var dashboard = dashboard
        let added = entries.data ?? []
        let measured = Measured.allCases.filter { trends.data?[$0.rawValue]?.isEmpty == false }
        let waiting = trends.data == nil || (entries.data == nil && entries.error == nil)
        let failed = trends.error ?? entries.error
        let nothing = !waiting && failed == nil && measured.isEmpty && added.isEmpty
        let button = Button("Add a measurement", action: add).buttonStyle(.btnPrimary)
        let state = Group {
            if waiting || failed != nil {
                Loading(error: failed, what: "your measurements") {
                    trends.again += 1
                    entries.again += 1
                }
            }
            if nothing {
                Panel {
                    Empty("No measurements yet", "Add your weight, body fat or lean body mass from a scale, a scan or your records. You don't need a device, and what Apple Health, WHOOP or Fitbit has shows here too.") { button }
                }
            }
        }
        let range = RangeFilters(days: $dashboard.rangeDays)
        DuoPanes(anchor: .secondary) {
            VStack(alignment: .leading, spacing: 14) {
                tabs
                if !nothing { button }
                state
                if let first = measured.first { chart(first, height: 240) }
            }
            .padding(.vertical, 16)
        } secondary: {
            VStack(alignment: .leading, spacing: 14) {
                range.id("body.range")
                ForEach(measured.dropFirst()) { chart($0).id($0.id) }
                if !added.isEmpty { BodyEntryList(entries: added).id("body.entries") }
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        } single: {
            VStack(alignment: .leading, spacing: 14) {
                tabs.id("body.tabs")
                range.id("body.range")
                if !nothing { button.id("body.add") }
                state
                ForEach(measured) { chart($0, height: $0 == measured.first ? 240 : 200).id($0.id) }
                if !added.isEmpty { BodyEntryList(entries: added).id("body.entries") }
            }
            .scrollTargetLayout()
            .padding(.vertical, 16)
        }
    }

    /// One measurement over the range, and how it changed across it in plain numbers.
    private func chart(_ m: Measured, height: CGFloat = 200) -> some View {
        let (units, today) = (dashboard.units, dashboard.today)
        let from = Day.add(today, 1 - dashboard.rangeDays), to = m.writing(units)
        // In the person's units before it's drawn, so the lines behind the chart fall on round numbers of them.
        let all = (trends.data?[m.rawValue] ?? []).map { Point(date: $0.date, value: m.own?.inUnits($0.value, units) ?? $0.value) }
        let points = all.filter { $0.date >= from }
        return ChartPanel(title: m.name, note: Self.note(points, last: all.last, format: to.format), table: ChartTable(columns: ["Day", m.name], rows: points.map { [Fmt.longDate($0.date), to.format($0.value)] }),
                          onOpen: { if let key = MetricKey(rawValue: m.rawValue) { dashboard.showMetric(key, page: .body) } }) {
            TrendChart(points: points, format: to.format, tick: to.ticks, label: "\(m.name) over time", height: height, from: from, to: today, dots: points.count <= 40, gapDays: 90)
        }
        .refreshing(trends.loading)
    }

    static func note(_ points: [Point], last: Point?, format: (Double) -> String) -> String? {
        guard let end = points.last, let start = points.first else { return last.map { "Last measured on \(Fmt.day($0.date)): \(format($0.value))" } }
        let now = "\(format(end.value)) on \(Fmt.day(end.date))"
        if points.count == 1 { return now }
        let by = Fmt.number(abs(end.value - start.value), 1)
        return "\(now), \(by == Fmt.number(0, 1) ? "about the same as" : "\(by) \(end.value < start.value ? "lower" : "higher") than") on \(Fmt.day(start.date))"
    }
}

/// What the person typed in, newest first, each with a way to delete it.
struct BodyEntryList: View {
    let entries: [BodyEntry]
    @Environment(Dashboard.self) private var dashboard
    @State private var all = false
    @State private var asking: BodyEntry?
    @State private var deleting: String?
    @State private var failed: (id: String, why: String)?

    /// The list shows this many until "Show all".
    static let recent = 5

    static func when(_ e: BodyEntry) -> String { Fmt.day(e.date) + (e.time.map { ", \(Fmt.clockTime($0))" } ?? "") }
    static func note(_ e: BodyEntry) -> String {
        let from = ["scale": "a scale", "scan": "a scan", "records": "your records"][e.method]
        return when(e) + (from.map { ", from \($0)" } ?? "") + (e.note.isEmpty ? "" : ". \(e.note)")
    }

    private func said(_ e: BodyEntry) -> (name: String, value: String) {
        guard let m = Measured(rawValue: e.metric), let own = m.own else { return (e.metric, Fmt.number(e.value, 1)) }
        return (m.name, m.writing(dashboard.units).format(own.inUnits(e.value, dashboard.units)))
    }

    var body: some View {
        Panel("Added by you", note: "\(entries.count) in all") {
            VStack(alignment: .leading, spacing: 0) {
                let shown = all ? entries : Array(entries.prefix(Self.recent))
                ForEach(shown) { e in
                    let (name, value) = said(e)
                    if e.id != shown.first?.id { Hairline() }
                    PanelRow(name, note: Self.note(e)) {
                        HStack(spacing: 12) {
                            Text(value).font(.app(.text, weight: .medium)).monospacedDigit()
                            Button(deleting == e.id ? "Deleting…" : "Delete") { asking = e }
                                .buttonStyle(.btn(small: true))
                                .disabled(deleting != nil)
                                .accessibilityLabel("Delete \(name.lowercased()) from \(Self.when(e))")
                        }
                    }
                    if let failed, failed.id == e.id { Problem(failed.why) }
                }
            }
            if entries.count > Self.recent {
                Button(all ? "Show fewer" : "Show all \(entries.count)") { all.toggle() }.buttonStyle(.btn)
            }
        }
        .alert("Delete this measurement?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { e in
            Button("Delete measurement", role: .destructive) { Task { await delete(e) } }
            Button("Cancel", role: .cancel) {}
        } message: { e in
            Text("\(said(e).name), \(said(e).value), from \(Self.when(e)). This can't be undone.")
        }
    }

    private func delete(_ e: BodyEntry) async {
        (deleting, failed) = (e.id, nil)
        do {
            try await dashboard.fetchForThisSession { try await $0.deleteBodyEntry(id: e.id) }
            await dashboard.load()
        } catch {
            if !APIClient.isCancellation(error) { failed = (e.id, error.localizedDescription) }
        }
        deleting = nil
    }
}

/// Adds a weight, body fat or lean body mass by hand. While demo data shows, saving is off.
struct BodyEntrySheet: View {
    /// The person's today: a day after it can't be picked.
    let today: String
    let demo: Bool
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var metric = BodyMetric.weight
    @State private var value = ""
    @State private var date: Date
    @State private var timed = false
    @State private var time = Date()
    @State private var method: BodyMethod?
    @State private var note = ""
    @State private var error: String?
    @State private var saving = false

    init(today: String, demo: Bool) {
        (self.today, self.demo) = (today, demo)
        _date = State(initialValue: Day.localMidnight(today) ?? Date())
    }

    var body: some View {
        let unit = metric.unit(dashboard.units), range = metric.range(unit: unit)
        SheetScaffold(title: "Add a measurement", size: .sm, unsaved: .when(changed: !value.isEmpty || !note.isEmpty, saving: saving)) {
            if demo {
                Notice("This is demo data. Turn it off on Integrations to add your own measurements.") {
                    Button("Open Integrations") {
                        dismiss()
                        dashboard.open(.integrations)
                    }
                    .buttonStyle(.btn(small: true))
                }
            }
            Segmented("What you measured", value: $metric, options: BodyMetric.allCases.map { .init(value: $0, label: $0.label) })
                // A weight isn't a body fat.
                .onChange(of: metric) { (value, error) = ("", nil) }
            field("\(metric.label) in \(unit)", hint: "Between \(Fmt.number(range.low)) and \(Fmt.number(range.high))") {
                TextField("", text: $value).keyboardType(.decimalPad).autocorrectionDisabled().inputBox(problem: error != nil)
                    .accessibilityLabel("\(metric.label) in \(unit)")
                    .accessibilityHint("Between \(Fmt.number(range.low)) and \(Fmt.number(range.high))")
                    .accessibilityIdentifier("body.entry.value")
            }
            DatePicker("Day", selection: $date, in: ...(Day.localMidnight(today) ?? Date()), displayedComponents: .date).font(.app(.text, weight: .medium))
            Toggle("Time (optional)", isOn: $timed).font(.app(.text, weight: .medium))
            if timed { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute) }
            HStack {
                Text("Where it's from (optional)").font(.app(.text, weight: .medium))
                Spacer(minLength: 0)
                Picker("Where it's from (optional)", selection: $method) {
                    Text("Not set").tag(BodyMethod?.none)
                    ForEach(BodyMethod.allCases, id: \.self) { Text($0.label).tag(BodyMethod?.some($0)) }
                }
                .labelsHidden()
                .frame(minHeight: 44)
            }
            field("Note (optional)") {
                TextField("", text: $note).inputBox().accessibilityLabel("Note (optional)")
                    .onChange(of: note) { _, n in if n.count > BodyMath.noteMax { note = String(n.prefix(BodyMath.noteMax)) } }
            }
            Problem(error)
        } footer: {
            Button("Cancel") { dismiss() }.buttonStyle(.btn)
            Button(saving ? "Saving…" : "Save measurement") { Task { await save(unit, range) } }
                .buttonStyle(.btnPrimary)
                .disabled(saving || demo)
                .accessibilityIdentifier("body.entry.save")
        }
        .keyboardDismissal()
    }

    private func field(_ label: String, hint: String? = nil, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).accessibilityHidden(true)
            input()
            if let hint { Text(hint).font(.app(.small)).foregroundStyle(Palette.muted).accessibilityHidden(true) }
        }
    }

    private func save(_ unit: String, _ range: (low: Double, high: Double)) async {
        guard !saving else { return }
        guard let number = BodyMath.value(value), number >= range.low, number <= range.high else {
            error = "Write your \(metric.label.lowercased()) as a number between \(Fmt.number(range.low)) and \(Fmt.number(range.high))."
            return
        }
        (saving, error) = (true, nil)
        defer { saving = false }
        let at = Calendar.current.dateComponents([.hour, .minute], from: time)
        let body = BodyMath.entryBody(metric: metric, value: number, unit: unit, date: Day.of(date), time: timed ? String(format: "%02d:%02d", at.hour ?? 0, at.minute ?? 0) : nil,
                                      method: method, note: note)
        do {
            try await dashboard.fetchForThisSession { try await $0.addBodyEntry(body) }
            dismiss()
            Task { await dashboard.load() }
        } catch {
            if !APIClient.isCancellation(error) { self.error = error.localizedDescription }
        }
    }
}
