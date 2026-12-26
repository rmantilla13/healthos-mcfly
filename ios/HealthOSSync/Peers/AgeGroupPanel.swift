import SwiftUI

/// Profile's "People your age" (AgeGroup in src/pages/Profile.tsx): taking part, and where the person's own 30-day
/// averages sit among people their age who also do. Only ever a group's figures: a quarter, never a rank, and never
/// anyone else's values.
struct AgeGroupPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    /// Opens You, where the age is.
    let addAge: () -> Void
    @Environment(Dashboard.self) private var dashboard

    /// Signed in, on a server whose settings name the switch: never behind a sign-in screen, never on a server older than
    /// the comparison.
    static func shown(phase: Dashboard.Phase, status: ServerStatus?) -> Bool {
        phase == .ready && status?.settings?.peerComparison != nil
    }

    /// When it's read again: after each load, and as soon as what the answer turns on changes (taking part, the age).
    static func readKey(generation: Int, peerComparison: Bool?, age: Int?) -> String {
        "\(generation)|\(peerComparison.map { $0 ? "on" : "off" } ?? "-")|\(age.map(String.init) ?? "-")"
    }

    var body: some View {
        if Self.shown(phase: dashboard.phase, status: dashboard.status), !draft.peers.missing {
            Panel("People your age") {
                if let data = draft.peers.data, !data.participating, data.reason == "no_accounts" {
                    Text(PeerWords.noAccounts).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    comparison
                }
            }
            .task(id: key) { await read() }
        }
    }

    private var key: String { Self.readKey(generation: dashboard.generation, peerComparison: settings.peerComparison, age: settings.age) }

    private func read(again: Bool = false) async {
        // Built again by a fold with this answer on screen: no second read.
        if !again, draft.peersReadFor == key, draft.peers.error == nil { return }
        await draft.peers.read { try await dashboard.peers() }
        if draft.peers.error == nil, !Task.isCancelled { draft.peersReadFor = key }
    }

    @ViewBuilder private var comparison: some View {
        let adult = OnboardingFlow.canJoinPeers(settings.age)
        let on = adult && draft.comparison.shown("peerComparison", settings.peerComparison) == true
        ProfileSwitch("Compare me with people my age", text: PeerWords.takingPart,
                      isOn: Binding(get: { on }, set: { on in Task { await draft.comparison.put(["peerComparison": on], dashboard) } }))
            .disabled(!adult)
            .accessibilityIdentifier("peerComparison")
        Problem(draft.comparison.error)
        if settings.age == nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(PeerWords.needsAge).foregroundStyle(Palette.ink)
                Button("Add your age", action: addAge).buttonStyle(.btn(small: true)).accessibilityIdentifier("addAge")
            }
        } else if !adult {
            Text(PeerWords.underAge).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        }
        if on {
            if let data = draft.peers.data, data.participating {
                AgeGroupResults(data: data)
            } else {
                Loading(error: draft.peers.error, what: "your comparison") { Task { await read(again: true) } }
            }
        }
    }
}

/// The comparison for an answer (AgeGroupResults): the window, what's being waited for, and each measurement.
struct AgeGroupResults: View {
    let data: PeerData
    @ScaledMetric(relativeTo: .body) private var column: CGFloat = 230

    var body: some View {
        let ready = data.metrics.contains { $0.status == "ready" }
        if let band = data.ageBand, let window = data.window {
            line(PeerWords.window(ageBand: band, from: window.from, to: window.to) + (data.demo == true ? " " + PeerWords.demo : ""))
        }
        if data.gathering { line(PeerWords.gathering) }
        if data.metrics.isEmpty {
            line(PeerWords.noReadings)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 24, alignment: .topLeading)], alignment: .leading, spacing: 24) {
                ForEach(data.metrics) { AgeGroupResult(m: $0, waiting: data.gathering) }
            }
        }
        if ready { ProfileFine(PeerWords.closing) }
    }

    private func line(_ text: String) -> some View { Text(text).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true) }
}

/// One measurement (AgeGroupResult). `waiting`: every result is, which the line above them says once.
private struct AgeGroupResult: View {
    let m: PeerMetric
    let waiting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PanelHeading(PeerWords.name(m))
                Text(PeerWords.source(m)).font(.app(.small)).foregroundStyle(Palette.muted)
            }
            if let you = m.you { BigValue(value: PeerWords.write(you, m), unit: PeerWords.unit(m)) }
            if m.status == "ready", let band = m.quarter, let group = m.group {
                quarters(band, group).accessibilityHidden(true)
                (Text(PeerWords.quarter(band)).foregroundStyle(Palette.ink)
                    + Text(" of \(group.size) people").font(.app(.small)).foregroundStyle(Palette.muted))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("\(PeerWords.quarter(band)) of \(group.size) people. \(PeerWords.spoken(group, m))")
            } else if m.status == "not_enough_days" {
                ProfileFine(PeerWords.notEnoughDays(m))
            } else if !waiting {
                ProfileFine(PeerWords.waiting)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The group in four equal quarters with yours filled in, and the values where they meet.
    private func quarters(_ yours: Peers.Band, _ group: PeerMetric.Group) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(Peers.Band.allCases, id: \.self) { Rectangle().fill($0 == yours ? Palette.accent : Palette.line) }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            ViewThatFits(in: .horizontal) {
                Joins { ends(group) }
                // Too large to stand under their places.
                WrapLayout(spacing: 12, lineSpacing: 0) { ends(group) }
            }
        }
    }

    private func ends(_ group: PeerMetric.Group) -> some View {
        ForEach([group.p25, group.median, group.p75].indices, id: \.self) { i in
            Text(PeerWords.write([group.p25, group.median, group.p75][i], m)).font(.app(.small)).foregroundStyle(Palette.muted).lineLimit(1).fixedSize()
        }
    }
}

/// Three values centred under a quarter, a half and three quarters of the width.
private struct Joins: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        // Each has a quarter of the width.
        let needs = ((sizes.map(\.width).max() ?? 0) + 4) * 4
        return CGSize(width: max(needs, proposal.width ?? needs), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + bounds.width * CGFloat(i + 1) / 4, y: bounds.minY), anchor: .top, proposal: .unspecified)
        }
    }
}

/// The web's words for the comparison (src/pages/Profile.tsx); PeersTests reads that file to keep them in step.
enum PeerWords {
    static let noAccounts = "There's no one to compare with here: this healthOS runs on this Mac without accounts."
    static let takingPart = "Your 30-day averages count toward your age group's figures. Your name, photo and readings are never shown to anyone else: others see only the group's figures."
    static let needsAge = "This needs your age."
    static let underAge = "This is for people aged 18 and over."
    static let demo = "This is a sample group: in this preview the people you're compared with are made up."
    static let gathering = "There aren't enough people in your age group yet. Results show once at least \(Peers.minOthers) others have \(Peers.minDays) days of readings."
    static let noReadings = "No readings from WHOOP or Apple Health in the last 30 days to compare yet."
    static let waiting = "Waiting for enough people in your age group."
    static let closing = "Each bar is the group in four equal quarters, with yours filled in. The numbers under it are where one quarter ends and the next begins. Sitting higher in the group doesn't have to mean better health."

    static func window(ageBand: String, from: String, to: String) -> String { "Ages \(ageBand), with your averages from \(Fmt.day(from)) to \(Fmt.day(to))." }

    static func name(_ m: PeerMetric) -> String { Signal.of(metric: m.metric)?.name ?? m.metric }
    static func unit(_ m: PeerMetric) -> String { Signal.of(metric: m.metric)?.unit ?? "" }

    static func source(_ m: PeerMetric) -> String {
        switch m.source {
        case "whoop": "WHOOP"
        case "apple": "Apple Health"
        case "demo": "Sample"
        default: m.source
        }
    }

    /// The group's values can be a decimal apart, so its own digits, not the signal's.
    static func write(_ v: Double, _ m: PeerMetric) -> String {
        m.metric == "sleep_hours" ? Fmt.hoursMinutes(v) : Fmt.number(v, Peers.pair(metric: m.metric, source: m.source)?.digits ?? 0)
    }

    static func quarter(_ band: Peers.Band) -> String {
        switch band {
        case .belowP25: "Lowest quarter"
        case .p25Median: "Second lowest quarter"
        case .medianP75: "Second highest quarter"
        case .aboveP75: "Highest quarter"
        }
    }

    static func notEnoughDays(_ m: PeerMetric) -> String { "\(m.yourDays) of \(Peers.minDays) days so far. Your result shows after \(Peers.minDays)." }

    static func spoken(_ group: PeerMetric.Group, _ m: PeerMetric) -> String {
        "Half the group is between \(write(group.p25, m)) and \(write(group.p75, m)), with the middle at \(write(group.median, m))."
    }
}
