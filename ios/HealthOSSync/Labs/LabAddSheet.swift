import PDFKit
import PhotosUI
import SwiftUI

// Adding blood results, in one sheet (src/components/labs/AddResults.tsx): typed in as printed, or read by Claude from a
// report that's kept first. Reading is offered, never started by itself, and what's read is a draft: the person checks
// every row, and nothing is saved until they press Save. The same fields correct a result that's already saved.

struct LabAddSheet: View {
    /// A report already kept, to open, read or delete.
    let kept: LabDocument?
    let today: String
    let reader: Loaded<LabReader?>
    /// The kept reports changed, or one was read.
    let reports: () -> Void
    let saved: (Int) -> Void
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss

    private struct Draft {
        let count: Int
        let note: String?
        var groups: [LabCollection]
    }

    @State private var fromReport: Bool
    @State private var typed: [LabCollection]
    @State private var document: LabDocument?
    @State private var draft: Draft?
    @State private var sending: String?
    @State private var sendError: String?
    @State private var reading = false
    @State private var readError: String?
    @State private var saving = false
    @State private var saveError: String?
    @State private var deleting = false
    @State private var opened: LabDocument?

    init(kept: LabDocument?, today: String, reader: Loaded<LabReader?>, reports: @escaping () -> Void, saved: @escaping (Int) -> Void) {
        (self.kept, self.today, self.reader, self.reports, self.saved) = (kept, today, reader, reports, saved)
        _fromReport = State(initialValue: kept != nil)
        _typed = State(initialValue: LabCollection.blank(today: today))
        _document = State(initialValue: kept)
    }

    private var review: Draft? { fromReport ? draft : nil }

    private var groups: Binding<[LabCollection]> {
        Binding(get: { review?.groups ?? typed }, set: { if fromReport, draft != nil { draft?.groups = $0 } else { typed = $0 } })
    }

    /// What closing now would lose.
    private var leaving: Unsaved? {
        if saving { return .saving }
        if reading { return Unsaved(question: "Close while Claude is reading?", lost: "What it reads will be lost, and reading the report again counts as a new read.", action: "Close anyway") }
        if draft != nil { return Unsaved(question: "Discard the results read from your report?", lost: "They haven't been saved. The report stays in Lab reports, but reading it again counts as a new read.", action: "Discard") }
        if LabCollection.filled(typed) > 0 { return Unsaved(question: "Discard the results you've typed?", lost: "They haven't been saved.", action: "Discard") }
        if sending != nil { return Unsaved(question: "Close while your report is uploading?", lost: "It may still arrive, but you won't be told if something goes wrong.", action: "Close anyway") }
        return nil
    }

    var body: some View {
        let form = review != nil || !fromReport, n = LabCollection.filled(groups.wrappedValue)
        SheetScaffold(title: review != nil ? "Check what was read" : kept != nil ? "Lab report" : "Add results", size: .lg, unsaved: leaving) {
            if kept == nil {
                Segmented("How to add results", value: $fromReport, options: [.init(value: false, label: "Type them in"), .init(value: true, label: "From a report")])
                    .onChange(of: fromReport) { saveError = nil }
            }
            if form {
                if let review, let document {
                    words("Claude read \(LabWords.count(review.count, "result")) from \(document.name). Compare each row with the report. Correct anything that's off, or remove it. Nothing is saved until you press Save.")
                    Button("Open the report") { opened = document }.buttonStyle(.btn(small: true))
                    if let note = review.note { Notice(note, icon: "exclamationmark.circle") }
                } else {
                    words("Type each result as it's printed on your report, with the range printed beside it. Leave a row empty to skip it.").foregroundStyle(Palette.muted)
                }
                ForEach(groups) { $group in
                    let all = groups.wrappedValue
                    LabCollectionFields(group: $group, title: all.count > 1 ? "Collection \((all.firstIndex { $0.id == group.id } ?? 0) + 1) of \(all.count)" : nil, today: today)
                }
                Problem(saveError)
                Button(saving ? "Saving…" : n > 0 ? "Save \(LabWords.count(n, "result"))" : "Save results") { Task { await save() } }
                    .buttonStyle(.btnPrimary)
                    .disabled(saving || n == 0)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityIdentifier("labs.save")
            } else {
                report
                LabReading(document: document, reader: reader, busy: reading, error: readError) { Task { await read() } }
            }
        }
        .keyboardDismissal()
        .sheet(item: $opened) { LabReportView(document: $0) }
    }

    private func words(_ text: String) -> some View { Text(text).font(.app(.text)).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private var report: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let document {
                PanelRow(document.name, note: document.about, icon: document.icon)
                HStack(spacing: 10) {
                    Button("Open") { opened = document }.buttonStyle(.btn(small: true)).accessibilityLabel("Open \(document.name)")
                    Button("Delete") { deleting = true }.buttonStyle(.btnDanger(small: true)).accessibilityLabel("Delete \(document.name)")
                        .confirmationDialog("Delete \(document.name)?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete report", role: .destructive) { Task { await delete(document) } }
                        } message: {
                            Text("It can't be undone. Results you saved from it stay.")
                        }
                }
                if kept == nil { words("Your report is kept in Lab reports.") }
            } else {
                LabReportPicker { source in Task { await keep(source) } }.disabled(sending != nil)
            }
            if let sending {
                // shortcut: no share of the file sent yet, when APIClient reports an upload's progress.
                HStack(spacing: 10) {
                    ProgressView()
                    words(sending)
                }
                .accessibilityElement(children: .combine)
            }
            Problem(sendError)
        }
    }

    // MARK: What it does

    /// Kept first: prepared on this device, then sent. Reading it is a separate choice.
    private func keep(_ source: LabReportPicker.Source) async {
        guard sending == nil else { return }
        say("Preparing your file…")
        sendError = nil
        defer { sending = nil }
        do {
            let file = try await source.prepared()
            say("Uploading…")
            document = try await dashboard.fetchForThisSession { try await $0.keepReport(file) }
            AccessibilityNotification.Announcement("Your report is kept in Lab reports.").post()
            reports()
        } catch {
            if !APIClient.isCancellation(error) { sendError = LabFile.said(error) }
        }
    }

    private func say(_ words: String) {
        sending = words
        AccessibilityNotification.Announcement(words).post()
    }

    private func read() async {
        guard let document, !reading else { return }
        (reading, readError) = (true, nil)
        defer { reading = false }
        do {
            let got = try await dashboard.fetchForThisSession { try await $0.readReport(document.id) }
            if got.rows.isEmpty { readError = got.note ?? "No results could be read from that file." } else {
                draft = Draft(count: got.rows.count, note: got.note, groups: LabCollection.toCheck(got.rows))
            }
        } catch {
            if !APIClient.isCancellation(error) { readError = LabFile.said(error) }
        }
        reports()
    }

    private func save() async {
        guard !saving else { return }
        (saving, saveError) = (true, nil)
        defer { saving = false }
        let reviewing = review != nil
        var sent: [LabCollection.Sent] = []
        do {
            sent = try LabCollection.toSend(groups.wrappedValue, today: today)
            let rows = sent.map(\.body)
            saved(try await dashboard.fetchForThisSession { try await $0.addLabs(rows, source: reviewing ? "report" : "manual") })
            // Rows still waiting in the other way of adding stay open, to be saved too.
            if reviewing, LabCollection.filled(typed) > 0 {
                (draft, fromReport) = (nil, false)
            } else if !reviewing, draft != nil {
                (typed, fromReport) = (LabCollection.blank(today: today), true)
            } else {
                dismiss()
            }
        } catch {
            if !APIClient.isCancellation(error) { saveError = LabCollection.said(error, sent) }
        }
    }

    private func delete(_ document: LabDocument) async {
        sendError = nil
        do {
            try await dashboard.fetchForThisSession { try await $0.deleteReport(document.id) }
            reports()
            dismiss()
        } catch {
            if !APIClient.isCancellation(error) { sendError = "The report wasn't deleted. \(LabFile.said(error))" }
        }
    }
}

/// The three ways a report comes in: a file, a photo already taken, or the camera.
private struct LabReportPicker: View {
    enum Source {
        case file(URL)
        case photo(PhotosPickerItem)
        case camera(UIImage)

        /// Read and made ready off the main thread; nothing is written to the phone.
        func prepared() async throws -> LabFile {
            switch self {
            case .file(let url):
                try await Task.detached {
                    let allowed = url.startAccessingSecurityScopedResource()
                    defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                    // Its size first, so a very large PDF is never read.
                    if url.pathExtension.lowercased() == "pdf", let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > LabFile.most {
                        throw LabCollection.Wrong(LabFile.pdfTooLarge)
                    }
                    guard let data = try? Data(contentsOf: url) else { throw LabCollection.Wrong(LabFile.cantOpen) }
                    return try LabFile.prepare(data, name: url.lastPathComponent)
                }.value
            case .photo(let item):
                try await {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { throw LabCollection.Wrong(LabFile.cantOpen) }
                    return try await Task.detached { try LabFile.prepare(data, name: LabFile.photoName) }.value
                }()
            case .camera(let image):
                try await Task.detached { try LabFile.prepare(image) }.value
            }
        }
    }

    let choose: (Source) -> Void
    @State private var files = false
    @State private var camera = false
    @State private var photo: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WrapLayout(spacing: 10, lineSpacing: 10) {
                Button { files = true } label: { Label("Choose a report", systemImage: "doc") }.buttonStyle(.btn).accessibilityIdentifier("labs.file")
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo") }.buttonStyle(.btn)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }.buttonStyle(.btn)
                }
            }
            Text("A PDF, or a photo or screenshot of the results. It's kept in your account, and only you can open it.")
                .font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.mark, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .fileImporter(isPresented: $files, allowedContentTypes: [.pdf, .image]) { if case .success(let url) = $0 { choose(.file(url)) } }
        .onChange(of: photo) { _, item in
            if let item { choose(.photo(item)) }
            photo = nil
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                camera = false
                if let image { choose(.camera(image)) }
            }
            .ignoresSafeArea()
        }
    }
}

/// What reading a report means, said before anything is sent: where it goes, what it counts as, and that rows are checked.
struct LabReading: View {
    let document: LabDocument?
    let reader: Loaded<LabReader?>
    let busy: Bool
    let error: String?
    let read: () -> Void

    static let turnedOff = "Reading reports uses Ask McFly, which is turned off right now. You can still type results in."

    /// Why reports can't be read here, if they can't.
    static func unavailable(_ reader: Loaded<LabReader?>) -> String? {
        guard let answer = reader.data, answer?.source == nil else { return nil }
        return answer?.reason == "off" ? turnedOff : ServerWords.labReadingNotHere
    }

    var body: some View {
        if let unavailable = Self.unavailable(reader) {
            Text(unavailable).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        } else {
            let known = reader.data ?? nil, own = known?.source == "own", left = known.map { max(0, $0.limit - $0.usedToday) }
            VStack(alignment: .leading, spacing: 10) {
                Text(document == nil ? "Then Claude can read the results for you" : "Read the results from this report?").font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("The report is sent to **Claude, Anthropic's AI**, to read the results, only if you ask. The original stays here in Lab reports.")
                Text(own ? "It runs on your own Claude key, so it doesn't use the shared daily questions." : "Reading a report counts as one of your Ask McFly questions today\(left.map { " (you have \($0) left)" } ?? "").")
                Text("You check every row before anything is saved.")
                if left == 0 {
                    Notice("\(own ? "You've used your own Claude key the most it takes in a day." : "You've used today's Ask McFly questions.") Try again tomorrow, or type the results in.", tone: .watch)
                }
                if document != nil {
                    // Until it's known what reading would use, the button waits; if that can't be found out, the server decides.
                    Button(busy ? "Reading…" : "Read results", action: read).buttonStyle(.btnPrimary)
                        .disabled(busy || (known == nil && reader.error == nil) || left == 0)
                }
                if busy {
                    Text("Claude is reading your report. This can take up to a minute.").font(.app(.small)).foregroundStyle(Palette.muted)
                        .onAppear { AccessibilityNotification.Announcement("Claude is reading your report. This can take up to a minute.").post() }
                }
                Problem(error)
            }
            .fixedSize(horizontal: false, vertical: true)
            .inset()
        }
    }
}

/// One collection: when and where, then its results. `only`: a saved result being corrected, so no rows come or go.
struct LabCollectionFields: View {
    @Binding var group: LabCollection
    var title: String?
    let today: String
    var only = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let title { Text(title).font(.app(.text, weight: .semibold)).accessibilityAddTraits(.isHeader) }
            if let dropped = group.dateDropped, group.collected.isEmpty {
                Notice(dropped ? "The date read from the report doesn't look right. Check it and add it." : "The report didn't show when these were collected. Add the date before saving.", tone: .watch, icon: "calendar")
            }
            if group.collected.isEmpty {
                Button { group.collected = today } label: { Label("Add the date", systemImage: "calendar") }.buttonStyle(.btn(small: true))
            } else {
                DatePicker("Collected on", selection: Binding(get: { Day.localMidnight(group.collected) ?? Date() }, set: { group.collected = Day.of($0) }),
                           in: ...(Day.localMidnight(today) ?? Date()), displayedComponents: .date)
                    .font(.app(.text, weight: .medium))
            }
            LabField("Lab (optional)", text: $group.lab, most: 80, example: "e.g. Quest")
            ForEach($group.rows) { $row in
                LabRowFields(row: $row, number: only ? nil : (group.rows.firstIndex { $0.id == row.id } ?? 0) + 1) { group.rows.removeAll { $0.id == row.id } }
            }
            if !only {
                Button { group.rows.append(.init()) } label: { Label("Add a row", systemImage: "plus") }.buttonStyle(.btn(small: true))
            }
        }
    }
}

private struct LabRowFields: View {
    @Binding var row: LabCollection.Row
    let number: Int?
    let remove: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let known = LabCatalogue.match(row.name, panel: row.panel)
        let pair = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            Hairline()
            LabField(number.map { "Marker \($0)" } ?? "Marker", text: $row.name, most: 120, example: "e.g. Vitamin D", hint: LabCatalogue.hint(row.name, panel: row.panel))
                .padding(.trailing, number == nil ? 0 : 52)
                .overlay(alignment: .topTrailing) {
                    // Beside the field, below its label.
                    if let number { IconButton("xmark", "Remove row \(number)", action: remove).padding(.top, 26) }
                }
            pair {
                LabField("Result", text: $row.valueText, most: 60, example: "32 or <0.5")
                LabField("Unit", text: $row.unit, most: 30, example: known?.units.first ?? "mg/dL")
            }
            pair {
                LabField("Lab's range", text: $row.refText, most: 80, example: "30-100 or <200")
                LabField("Panel (optional)", text: $row.panel, most: 80, example: "Lipid panel")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(number.map { "Row \($0)" } ?? "Result")
    }
}

/// A labelled field that takes a report's words as printed: nothing is corrected or capitalised for the person.
private struct LabField: View {
    let label: String
    @Binding var text: String
    let most: Int
    let example: String
    var hint: String?

    init(_ label: String, text: Binding<String>, most: Int, example: String, hint: String? = nil) {
        (self.label, _text, self.most, self.example, self.hint) = (label, text, most, example, hint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(example).foregroundStyle(Palette.muted))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .inputBox()
                .accessibilityLabel(label)
                .accessibilityHint(hint ?? "")
                .onChange(of: text) { _, new in if new.count > most { text = String(new.prefix(most)) } }
            if let hint { Text(hint).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A saved result, to correct or delete.
struct LabEditSheet: View {
    let result: LabResult
    let today: String
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    private let start: LabCollection
    @State private var group: LabCollection
    @State private var saving = false
    @State private var error: String?
    @State private var deleting = false

    init(result: LabResult, today: String) {
        (self.result, self.today) = (result, today)
        let group = LabCollection(result)
        start = group
        _group = State(initialValue: group)
    }

    /// Compared by what's in the fields: `start` is made anew whenever the sheet is.
    private var changed: Bool {
        func fields(_ g: LabCollection) -> [String] { [g.collected, g.lab] + g.rows.flatMap { [$0.name, $0.valueText, $0.unit, $0.refText, $0.panel] } }
        return fields(group) != fields(start)
    }

    var body: some View {
        SheetScaffold(title: "Edit result", size: .lg, unsaved: .when(changed: changed, saving: saving)) {
            LabCollectionFields(group: $group, today: today, only: true)
            Problem(error)
        } footer: {
            Button("Delete result") { deleting = true }.buttonStyle(.btnDanger).disabled(saving)
                .confirmationDialog("Delete this result?", isPresented: $deleting, titleVisibility: .visible) {
                    Button("Delete result", role: .destructive) { Task { await send { try await $0.deleteLab(result.id) } } }
                } message: {
                    Text("\(result.name) from \(LabWords.date(result.collected)), \(LabWords.printed(result)). It can't be undone.")
                }
            Button(saving ? "Saving…" : "Save changes") {
                do {
                    let sent = try LabCollection.toSend([group], today: today, correcting: true)
                    Task { await send(sent) { try await $0.changeLab(result.id, sent[0].body) } }
                } catch { self.error = error.localizedDescription }
            }
            .buttonStyle(.btnPrimary)
            .disabled(saving || !changed)
        }
        .keyboardDismissal()
    }

    private func send(_ sent: [LabCollection.Sent] = [], _ request: @escaping (APIClient) async throws -> Void) async {
        guard !saving else { return }
        (saving, error) = (true, nil)
        defer { saving = false }
        do {
            try await dashboard.fetchForThisSession(request)
            dismiss()
            Task { await dashboard.load() }
        } catch {
            if !APIClient.isCancellation(error) { self.error = LabCollection.said(error, sent) }
        }
    }
}

/// A kept report, opened to read: held in memory while it's up, never written to the phone.
struct LabReportView: View {
    let document: LabDocument
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var pages: PDFDocument?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let pages {
                    ReportPages(pages: pages).ignoresSafeArea(edges: .bottom).accessibilityLabel(document.name)
                } else {
                    Loading(error: error, what: "this report") { Task { await load() } }.padding(Space.pad)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page)
            .navigationTitle(document.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            let data = try await dashboard.fetchForThisSession { try await $0.labDocument(document.id) }
            pages = Self.pages(data)
            if pages == nil { error = "It may be damaged." }
        } catch {
            if !APIClient.isCancellation(error) { self.error = LabFile.said(error) }
        }
    }

    /// A PDF's pages, or a photo as the one page, so both zoom the same way.
    static func pages(_ data: Data) -> PDFDocument? {
        if let pdf = PDFDocument(data: data) { return pdf }
        guard let image = UIImage(data: data), let page = PDFPage(image: image) else { return nil }
        let pdf = PDFDocument()
        pdf.insert(page, at: 0)
        return pdf
    }
}

private struct ReportPages: UIViewRepresentable {
    let pages: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .clear
        view.document = pages
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
