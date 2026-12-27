import SwiftUI

// What a measurement means (the web's src/body/Explain.tsx): what it is, how it's taken, what can move it above or
// below the person's usual, what's typical, and when to get help. The body map and every metric's sheet show this same
// panel. The words are in Learn.swift and MetricInfo.swift.
struct Explain: View {
    /// The measurement, as Learn names it, and what its own sheet says about it.
    let learn: String?
    var about: MetricAbout?
    /// Where the latest reading sits, so the side it's on comes first and says so.
    var at: Against?

    init(_ metric: MetricKey, at: Against? = nil) { (learn, about, self.at) = (Learn.key(of: metric), metric.info.about, at) }
    init(signal: String, at: Against? = nil) {
        (learn, self.at) = (signal, at)
        about = MetricKey(rawValue: signal)?.info.about
    }

    var body: some View {
        let l = learn.flatMap { Learn.all[$0] }
        VStack(alignment: .leading, spacing: 18) {
            if let about { words(about.what) }
            if let l {
                part("How it's measured", l.whereTaken)
                sides(l)
                if !l.adults.isEmpty { part("What's typical for adults", l.adults) }
                part("When to talk to a doctor", l.check)
                if !l.urgent.isEmpty { Notice(l.urgent, tone: .error, icon: "exclamationmark.triangle") { EmptyView() } }
            }
            Text(sources(l)).font(.app(.small)).foregroundStyle(Palette.muted).tint(Palette.accent)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.app(.text)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func head(_ text: String) -> some View {
        Text(text).font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { head(title); words(text) }
    }

    /// What the two sides are called, where "your usual" isn't what a reading is compared with.
    static func sideNames(_ id: String?) -> (above: String, below: String) {
        switch id {
        case "blood_tests": ("Above the lab's range", "Below the lab's range")
        case "body_composition": ("If it goes up", "If it goes down")
        case "spo2": ("If it runs high", "If it runs low")
        default: ("If it runs higher than usual", "If it runs lower than usual")
        }
    }

    @ViewBuilder private func sides(_ l: Learn) -> some View {
        let names = Self.sideNames(learn)
        let above = side(names.above, l.above, now: at?.isAbove == true), below = side(names.below, l.below, now: at?.isBelow == true)
        VStack(spacing: 12) {
            if at?.isBelow == true { below; above } else { above; below }
        }
    }

    private func side(_ title: String, _ s: Learn.Side, now: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WrapLayout(spacing: 10, lineSpacing: 4) {
                head(title)
                if now { Chip("You now", tone: .watch) }
            }
            words(s.says)
            Text("It can go with").font(.app(.small)).foregroundStyle(Palette.muted).padding(.top, 4)
            ForEach(s.causes, id: \.self) { cause in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Palette.mark).accessibilityHidden(true)
                    words(cause)
                }
            }
        }
        .inset()
    }

    /// The caveat, then every source as a link, each page once.
    private func sources(_ l: Learn?) -> AttributedString {
        var all = (l?.sources ?? []).compactMap { s in URL(string: s.href).map { (s.label, $0) } }
        if let about { all.append((about.sourceLabel, about.sourceURL)) }
        func page(_ u: URL) -> Substring { u.absoluteString.prefix { $0 != "?" } }
        var seen: Set<Substring> = []
        all = all.filter { seen.insert(page($0.1)).inserted }
        var text = AttributedString((about?.caveat ?? "General information, not a diagnosis.") + (all.isEmpty ? "" : " Read more: "))
        for (i, (label, url)) in all.enumerated() {
            var link = AttributedString(label.replacingOccurrences(of: " · ", with: ": "))
            link.link = url
            text += AttributedString(i > 0 ? ", " : "") + link
        }
        return all.isEmpty ? text : text + AttributedString(".")
    }
}
