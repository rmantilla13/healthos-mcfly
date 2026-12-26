import Foundation

// The rows of results being added or corrected (src/components/labs/AddResults.tsx): what's typed, how what was read is
// laid out to check, what's sent, and what's said when something's wrong. Nothing here is kept: closing loses it.

/// One collection's rows. `dateDropped` is there only for what was read from a report: whether a date was read but
/// couldn't be used, so it's left to fill in.
struct LabCollection: Identifiable, Equatable {
    struct Row: Identifiable, Equatable {
        let id = UUID()
        var name = "", valueText = "", unit = "", refText = "", panel = ""

        var isBlank: Bool { LabCollection.trimmed(name + valueText + unit + refText).isEmpty }
    }

    let id = UUID()
    /// "" until the person says.
    var collected: String
    var lab = ""
    var dateDropped: Bool?
    var rows: [Row]

    static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func blank(today: String) -> [LabCollection] { [LabCollection(collected: today, rows: [Row(), Row(), Row()])] }

    static func filled(_ groups: [LabCollection]) -> Int { groups.reduce(0) { $0 + $1.rows.filter { !$0.isBlank }.count } }

    /// A saved result, to correct. Only a printed range is the person's to change: a typical one isn't on their report.
    init(_ r: LabResult) {
        self.init(collected: r.collected, lab: r.lab, rows: [Row(name: r.name, valueText: r.valueText, unit: r.unit, refText: r.range?.typical == false ? r.range?.text ?? "" : "", panel: r.panel)])
    }

    init(collected: String, lab: String = "", dateDropped: Bool? = nil, rows: [Row]) {
        (self.collected, self.lab, self.dateDropped, self.rows) = (collected, lab, dateDropped, rows)
    }

    /// What was read, one group for each date and lab (draftGroups): a lab left blank joins the date's only named lab, and
    /// rows without a date stay apart from those whose date couldn't be used, so each says why.
    static func toCheck(_ drafts: [LabDraft]) -> [LabCollection] {
        func key(_ d: LabDraft) -> String { d.collected ?? (d.dateDropped == true ? "dropped" : "") }
        func inOrder(_ all: [String]) -> [String] { all.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        return inOrder(drafts.map(key)).flatMap { k -> [LabCollection] in
            let mine = drafts.filter { key($0) == k }, labs = inOrder(mine.compactMap(\.lab).filter { !$0.isEmpty })
            func group(_ lab: String, _ rows: [LabDraft]) -> LabCollection {
                LabCollection(collected: mine[0].collected ?? "", lab: lab, dateDropped: k == "dropped",
                              rows: rows.map { Row(name: $0.name, valueText: $0.valueText, unit: $0.unit ?? "", refText: $0.refText ?? "", panel: $0.panel ?? "") })
            }
            guard labs.count > 1 else { return [group(labs.first ?? "", mine)] }
            return (labs + [""]).compactMap { lab in
                let rows = mine.filter { ($0.lab ?? "") == lab }
                return rows.isEmpty ? nil : group(lab, rows)
            }
        }
    }

    // MARK: Sending

    struct Sent: Equatable {
        /// " in row 3 for Dec 3, 2026", for what's said when it's wrong.
        let place: String
        let body: [String: String]
    }

    struct Wrong: LocalizedError, Equatable {
        let errorDescription: String?
        init(_ words: String) { errorDescription = words }
    }

    /// The rows to send, or what's missing, said by the row it's in. `correcting`: the one saved result being changed.
    static func toSend(_ groups: [LabCollection], today: String, correcting: Bool = false) throws -> [Sent] {
        var out: [Sent] = []
        for g in groups {
            let rows = g.rows.filter { !$0.isBlank }
            guard !rows.isEmpty else { continue }
            // Two collections on one day are from different labs, so the lab is named too.
            let sameDay = !g.lab.isEmpty && groups.contains { $0.id != g.id && $0.collected == g.collected } ? " from \(g.lab)" : ""
            let on = groups.count > 1 ? " for \(g.collected.isEmpty ? "the undated results" : LabWords.date(g.collected))\(sameDay)" : ""
            guard !g.collected.isEmpty else { throw Wrong("Add the date the sample was collected\(on).") }
            guard g.collected <= today else { throw Wrong("The collection date can't be in the future.") }
            for r in rows {
                let place = correcting ? "" : " in row \((g.rows.firstIndex { $0.id == r.id } ?? 0) + 1)\(on)"
                guard !trimmed(r.name).isEmpty, !trimmed(r.valueText).isEmpty else { throw Wrong("Add both a marker and a result\(place).") }
                out.append(Sent(place: place, body: ["name": r.name, "valueText": r.valueText, "unit": r.unit, "refText": r.refText, "panel": r.panel, "collected": g.collected, "lab": g.lab]))
            }
        }
        guard !out.isEmpty else { throw Wrong(correcting ? "Add both a marker and a result." : "Add at least one result.") }
        return out
    }

    private static let fields = ["collected": "the date", "name": "the marker", "valueText": "the result", "unit": "the unit", "refText": "the range",
                                 "lab": "the lab", "panel": "the panel", "refLow": "the range", "refHigh": "the range"]

    /// The server's "results[3].unit: at most 30 characters", by the row it's about.
    static func said(_ error: Error, _ sent: [Sent]) -> String {
        guard case .server(_, let message)? = error as? APIError, let m = message.wholeMatch(of: /results?(?:\[(\d+)\])?\.(\w+): (.*)/) else { return error.localizedDescription }
        let i = m.1.flatMap { Int($0) } ?? 0
        return "Check \(fields[String(m.2)] ?? String(m.2))\(sent.indices.contains(i) ? sent[i].place : ""): \(m.3)."
    }
}
