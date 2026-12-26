import SwiftUI

/// Blood records (src/pages/Labs.tsx), under More: each marker's latest result on the range its lab printed and how it
/// changed since the test before, then every test as printed, and the original reports, kept in the person's account.
/// `tab`: "add" opens adding results (healthos://labs?tab=add). On the open iPhone Duo the list is on one side and the
/// marker chosen from it on the other; anywhere else a marker opens as a sheet.
struct LabsScreen: View {
    var tab: String?
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        PhaseGate { LabsPage(tab: tab).id(dashboard.owner) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page)
    }
}

/// The page's three reads, for tests to answer in the server's place.
struct LabsReads {
    var labs: @MainActor (Dashboard) async throws -> LabsData
    var documents: @MainActor (Dashboard) async throws -> [LabDocument]
    /// nil from a server that can't read reports.
    var reader: @MainActor (Dashboard) async throws -> LabReader?

    static let live = LabsReads(labs: { try await $0.labs() }, documents: { try await $0.fetch { try await $0.labDocuments() } },
                                reader: { try await $0.fetch { try await $0.labReader() } })
}

private struct LabsReadsKey: EnvironmentKey {
    static let defaultValue = LabsReads.live
}

extension EnvironmentValues {
    var labsReads: LabsReads {
        get { self[LabsReadsKey.self] }
        set { self[LabsReadsKey.self] = newValue }
    }
}

/// What the page shows and has open, kept above the panes so a fold changes none of it.
struct LabsState {
    var labs = Loaded<LabsData>()
    var documents = Loaded<[LabDocument]>()
    var reader = Loaded<LabReader?>()
    /// The marker shown beside the list, or in the sheet.
    var marker: String?
    var sheet = false
    var editing: LabResult?
    var test: LabsData.Test?
    var adding: Adding?
    var added: String?

    /// Adding results, with a report already kept or without.
    struct Adding: Identifiable {
        var document: LabDocument?
        var id: String { document?.id ?? "new" }
    }

    /// The chosen marker; beside the list, the first one until one is chosen.
    func shown(orFirst: Bool = false) -> LabMarker? {
        guard let data = labs.data else { return nil }
        return data.markers.first { $0.key == marker } ?? (orFirst ? data.groups(data.markers).first?.markers.first : nil)
    }
}

private struct LabsPage: View {
    let tab: String?
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.labsReads) private var reads
    @State private var state = LabsState()

    var body: some View {
        DuoPage { _ in LabsContent(state: $state) }
            .refreshable { await dashboard.load() }
            .reads($state.labs, ask: reads.labs)
            .reads($state.documents, ask: reads.documents)
            .reads($state.reader, ask: reads.reader)
            .onChange(of: tab, initial: true) { if tab == "add" { state.adding = .init() } }
            .sheet(isPresented: Binding(get: { state.sheet && state.shown() != nil }, set: { state.sheet = $0 })) {
                if let marker = state.shown(), let data = state.labs.data {
                    SheetScaffold(title: marker.name, size: .lg) {
                        LabMarkerDetail(marker: marker, today: data.today) { state.editing = $0 }
                    }
                    .sheet(item: $state.editing) { LabEditSheet(result: $0, today: data.today) }
                }
            }
            // Edited from the pane: the marker's own sheet isn't up to hold it.
            .sheet(item: Binding(get: { state.sheet ? nil : state.editing }, set: { if !state.sheet { state.editing = $0 } })) {
                LabEditSheet(result: $0, today: state.labs.data?.today ?? dashboard.today)
            }
            .sheet(item: $state.test) { LabTestSheet(test: $0) }
            .sheet(item: $state.adding) { adding in
                LabAddSheet(kept: adding.document, today: state.labs.data?.today ?? dashboard.today, reader: state.reader) {
                    state.documents.again += 1
                    state.reader.again += 1
                } saved: { n in
                    state.added = "Added \(LabWords.count(n, "result"))."
                    Task { await dashboard.load() }
                }
            }
    }
}

private extension View {
    func reads<T>(_ to: Binding<Loaded<T>>, ask: @escaping @MainActor (Dashboard) async throws -> T) -> some View { reads(to, 0, ask) }
}

struct LabsContent: View {
    @Binding var state: LabsState
    @Environment(\.duoFold) private var fold

    var body: some View {
        if let data = state.labs.data, !data.markers.isEmpty {
            DuoPanes(leadScrolls: true) {
                column { page(data, beside: true) }
            } secondary: {
                column {
                    if let marker = state.shown(orFirst: true) {
                        Panel(marker.name) { LabMarkerDetail(marker: marker, today: data.today) { state.editing = $0 } }.font(.app(.text)).foregroundStyle(Palette.ink).id(marker.key)
                    }
                }
            } single: {
                column { page(data, beside: false) }
            }
        } else {
            DuoScroll {
                column {
                    if let data = state.labs.data {
                        Panel {
                            Empty("No blood results yet", "Type them in, or add the report. Each one shows on the range your lab printed, with how it changes from test to test.") { add }
                        }
                        .duoOneSide()
                        rest(data)
                    } else {
                        Loading(error: state.labs.error, what: "your blood results") { state.labs.again += 1 }.duoOneSide()
                    }
                }
            }
        }
    }

    private func column(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
    }

    private var add: some View {
        Button { state.adding = .init() } label: { Label("Add results", systemImage: "plus") }
            .buttonStyle(.btnPrimary)
            .accessibilityIdentifier("labs.add")
    }

    @ViewBuilder private func page(_ data: LabsData, beside: Bool) -> some View {
        if let error = state.labs.error { Loading(error: error, what: "your latest blood results") { state.labs.again += 1 } }
        if let added = state.added {
            Notice(added, icon: "checkmark").onAppear { AccessibilityNotification.Announcement(added).post() }
        }
        LabMarkers(data: data, chosen: beside ? state.shown(orFirst: true)?.key : nil, add: { add }) { key in
            (state.marker, state.sheet) = (key, !beside)
        }
        .refreshing(state.labs.loading)
        .id("labs.markers")
        rest(data)
    }

    @ViewBuilder private func rest(_ data: LabsData) -> some View {
        if !data.tests.isEmpty {
            Panel("Each test, as printed") {
                rows(data.tests) { test in
                    PanelRow(LabWords.date(test.panels[0].collected), note: [test.panels[0].lab, LabWords.count(test.results, "result")].filter { !$0.isEmpty }.joined(separator: ", ")) { state.test = test }
                }
            }
            .id("labs.tests")
        }
        Panel("Lab reports") {
            if let documents = state.documents.data {
                if documents.isEmpty {
                    Text("The reports you add are kept here. Only you can open them.").font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    rows(documents) { document in PanelRow(document.name, note: document.about, icon: document.icon) { state.adding = .init(document: document) } }
                }
            } else {
                Loading(error: state.documents.error, what: "your lab reports") { state.documents.again += 1 }
            }
        }
        .id("labs.reports")
        Panel("What a blood test shows") { Explain(signal: "blood_tests") }.id("labs.explain")
    }

    private func rows<T: Identifiable>(_ items: [T], @ViewBuilder row: @escaping (T) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Hairline() }
                row(item)
            }
        }
    }
}

/// Each marker's latest result, under the test it came from. A row opens every result of that marker.
private struct LabMarkers<Add: View>: View {
    let data: LabsData
    /// The one shown beside the list.
    let chosen: String?
    @ViewBuilder let add: Add
    let open: (String) -> Void
    @State private var onlyOut = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let out = data.out, one = data.oneTest
        Panel(data.finding, note: one.map { "Tested \($0)" }) {
            if data.demo == true { Notice("These are demo results. Add your own and they take their place.") }
            WrapLayout(spacing: 12, lineSpacing: 10) {
                if !out.isEmpty, out.count < data.markers.count {
                    Segmented("Markers to show", value: $onlyOut, options: [.init(value: false, label: "All"), .init(value: true, label: "Outside range")])
                }
                add
            }
            VStack(alignment: .leading, spacing: 20) {
                ForEach(data.groups(onlyOut && !out.isEmpty ? out : data.markers)) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.latest.panel.isEmpty ? "Results" : group.latest.panel).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                            if one == nil { Text(LabWords.from(group.latest)).font(.app(.small)).foregroundStyle(Palette.muted) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 6)
                        ForEach(group.markers) { marker in
                            Hairline()
                            Button { open(marker.key) } label: { LabMarkerRow(marker: marker, today: data.today) }
                                .buttonStyle(RowPress())
                                .background { if marker.key == chosen { RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Palette.hover).padding(.horizontal, -8) } }
                                .accessibilityAddTraits(marker.key == chosen ? .isSelected : [])
                                .accessibilityIdentifier("labs.marker.\(marker.key)")
                        }
                    }
                }
            }
            Text("Each result is compared with the range printed on its own report, or with a typical adult range when the report had none. The small lines on a range are earlier results.")
                .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A marker's name and latest result, then that result on its range and the change since the test before.
struct LabMarkerRow: View {
    let marker: LabMarker
    let today: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let r = marker.latest, large = typeSize.isAccessibilitySize
        let line = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        let strip = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                line {
                    WrapLayout(spacing: 8, lineSpacing: 4) {
                        Text(marker.name)
                        LabStatusChip(result: r)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(r.valueText).font(.app(.text, weight: .medium)) + Text(BigValue.suffix(r.unit)).font(.app(.small)).foregroundStyle(Palette.muted)
                }
                strip {
                    LabStrip(result: r, past: marker.points.filter { $0.id != r.id }.map(\.value)).frame(maxWidth: .infinity, alignment: .leading)
                    Text(LabWords.sinceLast(marker, today: today)).font(.app(.small)).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(large ? .leading : .trailing)
                        .frame(maxWidth: .infinity, alignment: large ? .leading : .trailing)
                        .padding(.top, large ? 0 : 4)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Chevron()
        }
        .font(.app(.text))
        .foregroundStyle(Palette.ink)
        .monospacedDigit()
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(Self.said(marker, today: today))
    }

    /// The row in words: the latest result, where it sits, its range, and the change.
    static func said(_ m: LabMarker, today: String) -> String {
        let r = m.latest
        return [m.name, LabWords.printed(r), LabWords.statusLabel(r), r.range == nil ? nil : "range \(LabWords.rangeLabel(r))", LabWords.sinceLast(m, today: today)].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Written only when the result is outside its range; always said.
struct LabStatusChip: View {
    let result: LabResult
    var body: some View { if LabWords.isOut(result) { Chip(LabWords.statusLabel(result), tone: .watch) } }
}

/// The result on its range, or the range in words when there are no numbers to place it on. `past`: earlier results.
struct LabStrip: View {
    let result: LabResult
    var past: [Double] = []

    var body: some View {
        let range = result.range, words = range == nil ? "No range printed" : LabWords.rangeLabel(result)
        if let value = result.value, let range, range.low != nil || range.high != nil {
            RangeStrip(value: value, low: range.low, high: range.high, past: past, tone: LabWords.isOut(result) ? .watch : nil, limit: result.qualifier != nil, words: words)
        } else {
            Text(words).font(.app(.small)).foregroundStyle(Palette.muted)
        }
    }
}

/// One marker: how it changed on its lab's range, and every result as printed, each of which can be corrected or deleted.
struct LabMarkerDetail: View {
    let marker: LabMarker
    let today: String
    let edit: (LabResult) -> Void

    var body: some View {
        let latest = marker.latest, range = latest.range, unit = latest.unit, placed = range?.low != nil || range?.high != nil
        let hint = LabWords.statusHint(latest), reasons = LabWords.undrawn(marker)
        VStack(alignment: .leading, spacing: 8) {
            WrapLayout(spacing: 12, lineSpacing: 6) {
                BigValue(value: latest.valueText, unit: unit)
                LabStatusChip(result: latest)
            }
            .accessibilityElement()
            .accessibilityLabel("\(LabWords.printed(latest)), \(LabWords.statusLabel(latest))")
            quiet("\(LabWords.from(latest)). \(LabWords.sinceLast(marker, today: today)).")
            if let hint { Text(hint).fixedSize(horizontal: false, vertical: true) }
        }
        if marker.points.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                if placed, let range { ChartLegend([.init(label: "\(range.typical ? "Typical adult range" : "Lab's range"), \(range.text)", color: Palette.usual)]) }
                TrendChart(points: marker.points.map { Point(date: $0.date, value: $0.value) }, format: { "\(LabWords.number($0)) \(unit)".trimmingCharacters(in: .whitespaces) },
                           tick: { v, step in Fmt.number(v, ChartMath.stepDigits(step)) }, label: "\(marker.name) over time", periodLabel: LabWords.date,
                           low: range?.low, high: range?.high, dots: true, gapDays: .max)
                let note = notes(range, unit) + reasons
                if !note.isEmpty { Text(note.joined(separator: " ")).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
            }
        } else {
            quiet(marker.history.count == 1 ? "One result so far. A chart shows here once there are two to compare." : (["A chart needs two results on one scale."] + reasons).joined(separator: " "))
        }
        VStack(alignment: .leading, spacing: 0) {
            Text("Every result").font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader).padding(.bottom, 6)
            ForEach(marker.history.reversed()) { r in
                Hairline()
                LabResultRow(result: r, marker: marker.name, said: hint) { edit(r) }
            }
        }
    }

    private func notes(_ range: LabRange?, _ unit: String) -> [String] {
        var out: [String] = []
        if let range, range.low != nil || range.high != nil, marker.history.contains(where: { $0.range != nil && $0.range?.text != range.text }) {
            out.append("The range shown is the latest one. Earlier reports printed others, listed below.")
        }
        var converted: [String] = []
        for r in marker.history where LabWords.unitKey(r.unit) != LabWords.unitKey(unit) && marker.points.contains(where: { $0.id == r.id }) && !converted.contains(r.unit) { converted.append(r.unit) }
        if !converted.isEmpty { out.append("Results in \(converted.joined(separator: " and ")) are shown in \(unit).") }
        return out
    }

    private func quiet(_ text: String) -> some View {
        Text(text).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// One result as printed, and the way to correct it.
private struct LabResultRow: View {
    let result: LabResult
    let marker: String
    /// What's already said above about the latest one.
    let said: String?
    let edit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                WrapLayout(spacing: 8, lineSpacing: 4) {
                    Text(LabWords.printed(result))
                    LabStatusChip(result: result)
                }
                ForEach(notes, id: \.self) { Text($0).font(.app(.small)).foregroundStyle(Palette.muted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement()
            .accessibilityLabel(([LabWords.printed(result), LabWords.statusLabel(result)] + notes).joined(separator: ", "))
            Button("Edit", action: edit).buttonStyle(.btn(small: true)).accessibilityLabel("Edit the result from \(LabWords.date(result.collected))")
        }
        .padding(.vertical, 10)
    }

    private var notes: [String] {
        let details = [result.panel, result.name == marker ? "" : "printed as “\(result.name)”", ["report": "read from a report", "manual": "typed in"][result.source] ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        let why = LabWords.statusHint(result)
        return [LabWords.from(result) + (result.range == nil ? "" : ", range \(LabWords.rangeLabel(result))"), details.prefix(1).uppercased() + details.dropFirst(), why == said ? "" : why ?? ""].filter { !$0.isEmpty }
    }
}

/// One day's results from one lab, by panel, with every name and range as the report printed it.
private struct LabTestSheet: View {
    let test: LabsData.Test
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SheetScaffold(title: test.id) {
            VStack(alignment: .leading, spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    line { Text("Marker") } _: { Text("Result") } _: { Text("Range") }
                        .font(.app(.small, weight: .medium)).foregroundStyle(Palette.muted).accessibilityHidden(true)
                    Hairline()
                }
                // What was on no panel comes first: under another panel's name it would look like part of it.
                ForEach(Array((test.panels.filter(\.panel.isEmpty) + test.panels.filter { !$0.panel.isEmpty }).enumerated()), id: \.offset) { _, panel in
                    if !panel.panel.isEmpty {
                        Text(panel.panel).font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader).padding(.top, 20).padding(.bottom, 8)
                        Hairline()
                    }
                    ForEach(panel.results) { r in
                        line {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(r.name)
                                LabStatusChip(result: r)
                            }
                        } _: {
                            Text(LabWords.printed(r))
                        } _: {
                            Text(LabWords.rangeLabel(r))
                        }
                        .monospacedDigit()
                        .accessibilityElement()
                        .accessibilityLabel("\(r.name), \(LabWords.printed(r)), \(LabWords.statusLabel(r))\(r.range == nil ? "" : ", range \(LabWords.rangeLabel(r))")")
                        Hairline()
                    }
                }
            }
        }
    }

    private func line(@ViewBuilder _ a: () -> some View, @ViewBuilder _ b: () -> some View, @ViewBuilder _ c: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            Group { a(); b(); c() }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
    }
}
