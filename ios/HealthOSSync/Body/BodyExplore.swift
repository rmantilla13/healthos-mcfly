import SwiftUI

/// One of the body's measurements: what it reads now, and any others beside it.
struct BodyPart: Identifiable {
    let id: String
    let signal: Signal
    var reading: Reading?
    /// For the temperature, the ones that aren't the main reading: a watch's and a thermometer's can both be there.
    var also: [Reading] = []
    /// What its label says, or nil without a reading.
    var value: String?

    /// Its readings from today that are outside the usual.
    var outside: [Reading] { ([reading].compactMap { $0 } + also).filter { $0.age == 0 && $0.at?.tone != nil } }

    static let blood = Signal(id: "blood_tests", name: "Blood tests", inline: "blood tests", metrics: [], spot: .elbow, write: { v, _ in "\(v)" })
    /// Down one side of the body and then the other, by height; the last two are worked out from several points.
    /// `card`: what hides it, for people who chose not to see it on Body.
    static let places: [(id: String, card: String?)] = [
        ("sleep_hours", nil), ("spo2", nil), ("glucose", "body.glucose"), ("temperature", nil), ("vo2max", nil), ("steps", "body.steps"),
        ("resp_rate", nil), ("resting_hr", "body.rhr"), ("blood_tests", "body.biomarkers"), ("hrv", "body.hrv"), ("body_composition", "body.composition"),
        ("recovery", "body.recovery"), ("strain", "body.strain"),
    ]

    static func all(_ trends: Trends, labs: Loaded<LabsData>, shown: (String) -> Bool, today: String, units: Units) -> [BodyPart] {
        let readings = Reading.from(trends, day: today, today: today, units: units)
        let temperatures = Reading.from(trends, signals: Signal.temperatures, day: today, today: today, units: units)
        return places.filter { $0.card.map(shown) ?? true }.map { id, _ in
            guard let signal = Signal.of(id) else {
                let drawn = labs.data?.panels.first?.collected
                return BodyPart(id: id, signal: blood, value: drawn.map { Fmt.day($0) } ?? (labs.data != nil ? nil : labs.error != nil ? "Couldn't be loaded" : "Loading…"))
            }
            let reading = readings.first { $0.signal.id == id }
            return BodyPart(id: id, signal: signal, reading: reading, also: id == "temperature" ? temperatures.filter { $0.metric != reading?.metric } : [], value: reading?.written(units))
        }
    }
}

/// The body as a map of what's measured. Each point is where a reading is taken, or the part of you it's about;
/// choosing one turns the body to it and says how it's measured, what can move it and when to talk to a doctor.
struct BodyExplore: View {
    let tabs: PageTabs
    @Binding var chosen: String?
    @State private var trends = Loaded<Trends>()
    @State private var labs = Loaded<LabsData>()

    var body: some View {
        DuoPage { _ in BodyExplorePage(tabs: tabs, trends: $trends, labs: $labs, chosen: $chosen) }
            // Weight and cardio fitness may be weeks apart.
            .reads($trends) { try await $0.trends(Reading.metrics(Signal.all + Signal.temperatures), days: 90, usual: true) }
            .reads($labs) { try await $0.labs() }
    }
}

struct BodyExplorePage: View {
    let tabs: PageTabs
    @Binding var trends: Loaded<Trends>
    @Binding var labs: Loaded<LabsData>
    @Binding var chosen: String?
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.duoScopeHeight) private var height
    @Environment(\.duoFold) private var fold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var onAbout: Bool

    private static let title = "body.about.title"

    var body: some View {
        if let data = trends.data {
            let parts = BodyPart.all(data, labs: labs, shown: dashboard.cardShown, today: dashboard.today, units: dashboard.units)
            let drawn = Perspective.of(dashboard.status?.settings) != .stats && dashboard.cardShown("body.figure")
            ScrollViewReader { scroll in
                let show = { (id: String?, next: Bool) in
                    chosen = id
                    if next { onAbout = true }
                    // Once the new explanation is laid out, its title comes into view, the body still over it.
                    DispatchQueue.main.async {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { scroll.scrollTo(Self.title, anchor: next ? .bottom : nil) }
                    }
                }
                DuoPanes(anchor: .secondary) {
                    VStack(alignment: .leading, spacing: 14) {
                        tabs
                        if drawn { map(parts, show) } else { labels(parts, drawn: false, show) }
                    }
                    .padding(.vertical, 16)
                } secondary: {
                    VStack(alignment: .leading, spacing: 14) {
                        if drawn { labels(parts, drawn: true, show).id("body.labels") }
                        rest(parts, drawn: drawn, show)
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 16)
                } single: {
                    VStack(alignment: .leading, spacing: 14) {
                        tabs.id("body.tabs")
                        if drawn { map(parts, show).id("body.map") }
                        labels(parts, drawn: drawn, show).id("body.labels")
                        rest(parts, drawn: drawn, show)
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 16)
                }
            }
        } else {
            DuoScroll {
                VStack(alignment: .leading, spacing: 14) {
                    tabs
                    Loading(error: trends.error, what: "your readings") { trends.again += 1 }
                }
                .padding(.vertical, 16)
            }
        }
    }

    private func latest(_ parts: [BodyPart], _ id: String) -> Double? { parts.first { $0.id == id }?.reading?.latest.value }

    /// Short enough on a phone that the explanation's title shows under it; on the open Duo it fills its side.
    private func map(_ parts: [BodyPart], _ show: @escaping (String?, Bool) -> Void) -> some View {
        let room = height ?? 700
        return BodyMap(variant: .of(dashboard.status?.settings),
                       points: parts.map { p in
                           var point = BodyPoint(p.signal, p.reading, dashboard.units)
                           if p.reading == nil { point.note = p.value }
                           if !p.outside.isEmpty { point.tone = .watch }
                           return point
                       },
                       chosen: chosen, bpm: latest(parts, "resting_hr"), breaths: latest(parts, "resp_rate")) { show($0, false) }
            .frame(height: fold.splits ? max(320, room - 100) : min(460, max(320, room * 0.55)))
    }

    @ViewBuilder private func labels(_ parts: [BodyPart], drawn: Bool, _ show: @escaping (String?, Bool) -> Void) -> some View {
        let label = { (p: BodyPart) in PlaceLabel(part: p, today: dashboard.today, on: p.id == chosen) { show(p.id == chosen ? nil : p.id, false) } }
        let sides = parts.filter { $0.signal.spot != nil }, several = parts.filter { $0.signal.spot == nil }
        VStack(alignment: .leading, spacing: 12) {
            if drawn {
                // It follows what's chosen on the body, or by going to the next.
                ScrollViewReader { row in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 8) { ForEach(sides) { label($0).id($0.id) } }
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .duoBleed()
                    .onChange(of: chosen, initial: true) { _, id in
                        if let id { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { row.scrollTo(id, anchor: .center) } }
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) { ForEach(sides) { label($0) } }
            }
            if !several.isEmpty {
                Text("Worked out from several of these").font(.app(.small)).foregroundStyle(Palette.muted)
                HStack(alignment: .top, spacing: 8) { ForEach(several) { label($0) } }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func rest(_ parts: [BodyPart], drawn: Bool, _ show: @escaping (String?, Bool) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let i = parts.firstIndex(where: { $0.id == chosen }) {
                let next = parts[(i + 1) % parts.count]
                BodyAbout(part: parts[i], labs: $labs, bpm: latest(parts, "resting_hr"), next: next.signal.name.lowercased()) { show($0 ? next.id : nil, true) }
                    .id(parts[i].id)
                    .transition(.opacity)
            } else if let first = parts.first {
                BodyIntro(parts: parts, drawn: drawn, start: { show(first.id, true) }, choose: { show($0, true) }).transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: chosen)
        // As tall as the title, for the page to scroll to.
        .background(alignment: .top) { Color.clear.frame(height: 72).id(Self.title) }
        .accessibilityElement(children: .contain)
        .accessibilityFocused($onAbout)
        .id("body.about")
        HiddenHere(ids: ["body.figure"] + BodyPart.places.compactMap(\.card)).id("body.hidden")
    }
}

/// A point's name and what it reads, to press.
private struct PlaceLabel: View {
    let part: BodyPart
    let today: String
    let on: Bool
    let press: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: press) {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.signal.name).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
                Text(part.value ?? "No reading").font(.app(.small)).foregroundStyle(Palette.muted).monospacedDigit()
                if let reading = part.reading {
                    if reading.age > 0 {
                        Text(Fmt.relativeDay(reading.latest.date, today: today)).font(.app(.small)).foregroundStyle(Palette.muted)
                    } else {
                        UsualChip(at: reading.at)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.surface, in: shape)
            .overlay(shape.strokeBorder(on ? Palette.ink : Palette.line))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// What the points are, and what's outside the usual today, as the way in to what that can mean.
private struct BodyIntro: View {
    let parts: [BodyPart]
    let drawn: Bool
    let start: () -> Void
    let choose: (String) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let out = parts.flatMap { p in p.outside.map { (id: p.id, reading: $0) } }
        Panel("Where your readings come from") {
            Text((drawn ? "Each point is where a reading is taken, or the part of you it's about. Choose one" : "Choose a reading")
                + " to see how it's measured, what can move it up or down, and when to talk to a doctor.")
                .font(.app(.text)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            if out.isEmpty {
                Text(Reading.sayDay(parts.flatMap { p in p.reading.map { [$0] + p.also } ?? [] }, units: dashboard.units))
                    .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(out.contains { $0.reading.latest.normal == true } ? "Low, or outside your usual, today" : "Outside your usual today").font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    ForEach(Array(out.enumerated()), id: \.element.reading.metric) { i, item in
                        if i > 0 { Hairline() }
                        PanelRow(item.reading.name, open: { choose(item.id) }) { ReadingEnd(reading: item.reading) }
                    }
                }
            }
            Button("Start at the top", action: start).buttonStyle(.btn)
        }
    }
}

/// The far end of a reading's row: where it sits, when that's outside the usual, and the reading.
private struct ReadingEnd: View {
    let reading: Reading
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        HStack(spacing: 10) {
            if reading.age == 0 { UsualChip(at: reading.at) }
            Text(reading.written(dashboard.units)).font(.app(.text, weight: .medium)).monospacedDigit()
        }
    }
}

/// One measurement: what it reads now, and what it means. `go`: to the next one, or back to the whole body.
private struct BodyAbout: View {
    let part: BodyPart
    @Binding var labs: Loaded<LabsData>
    let bpm: Double?
    let next: String
    let go: (_ next: Bool) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let (signal, units, today) = (part.signal, dashboard.units, dashboard.today)
        Panel(part.reading?.name ?? signal.name) {
            if let reading = part.reading {
                VStack(alignment: .leading, spacing: 8) {
                    WrapLayout(spacing: 12, lineSpacing: 4) {
                        BigValue(value: signal.write(reading.latest.value, units), unit: signal.unit(units))
                        Text(reading.soFar ? "so far today" : Fmt.relativeDay(reading.latest.date, today: today)).font(.app(.text)).foregroundStyle(Palette.muted).frame(minHeight: 30)
                        if reading.age == 0, let at = reading.at, !at.isInside { UsualChip(at: at).frame(minHeight: 30) }
                    }
                    .accessibilityElement(children: .combine)
                    if !reading.soFar, !signal.plain {
                        UsualStrip(point: reading.latest, past: Array(reading.points.dropLast().suffix(30)), format: reading.write(units), old: reading.age > 0)
                    }
                    ForEach(part.also) { r in
                        Hairline()
                        PanelRow(r.name, note: Fmt.relativeDay(r.latest.date, today: today)) { ReadingEnd(reading: r) }
                    }
                }
                if part.id == "resting_hr" { Beats(bpm: reading.latest.value) }
                if part.id == "hrv" { Beats(bpm: bpm ?? 60, vary: reading.latest.value, sdnn: reading.metric == "hrv_sdnn") }
            } else if part.id == "blood_tests", let data = labs.data, let last = data.panels.first {
                Text("\(data.markers.count) markers on file, last taken on \(Fmt.day(last.collected)).").font(.app(.text)).foregroundStyle(Palette.ink)
            } else if part.id == "blood_tests", labs.data == nil {
                Loading(error: labs.error, what: "your blood tests") { labs.again += 1 }
            } else {
                Text("You have no recent reading of this.").font(.app(.text)).foregroundStyle(Palette.muted)
            }
            Explain(signal: part.id, at: part.reading.flatMap { $0.age > 0 ? nil : $0.at })
            if part.id == "blood_tests" {
                Button("Open blood records") { dashboard.open(.labs) }.buttonStyle(.btn)
            } else if part.reading != nil {
                Button("See it over time") {
                    if let sheet = signal.sheet { dashboard.showMetric(sheet, page: .body) } else { dashboard.open(.vitals) }
                }
                .buttonStyle(.btn)
            }
            WrapLayout(spacing: 12, lineSpacing: 8) {
                Button("Next: \(next)") { go(true) }.buttonStyle(.btn)
                Button("Whole body") { go(false) }.buttonStyle(.btnPlain)
            }
        }
    }
}
