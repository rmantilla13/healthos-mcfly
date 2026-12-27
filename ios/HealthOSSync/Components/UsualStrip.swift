import SwiftUI

// Where a reading sits on its range (the web's src/ui/Usual.tsx). The range is always the middle 40% of the strip,
// whatever is measured, so readings in different units line up and one look down the column finds what's different.

/// The strip's arithmetic, in % of its width.
enum OnStrip {
    /// A range with one end only (a lab's "<200" or ">39") runs on to the side it has no end on.
    static func place(_ v: Double, low: Double?, high: Double?) -> Double {
        guard let low else { return 70 * v / (high.flatMap { $0 == 0 ? nil : $0 } ?? 1) }
        guard let high else { return v < low ? 30 * v / low : 30 + 40 * (v - low) / (low == 0 ? 1 : low) }
        return 30 + 40 * (v - low) / (high == low ? 1 : high - low)
    }

    static func clamp(_ at: Double) -> Double { min(98, max(2, at)) }
}

/// A reading on its range. `past` marks earlier readings, `limit` a result that is itself a limit ("<0.3"), and
/// `words` is the range written out. For the eye only: whatever is beside it says the same in words.
struct RangeStrip: View {
    let value: Double
    let low: Double?
    let high: Double?
    var past: [Double] = []
    var tone: Tone?
    var limit = false
    var words: String?
    /// The strip alone, its band drawn by the list behind it (Home's rows on a phone).
    var showsBand = true
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 26

    var body: some View {
        let at = OnStrip.place(value, low: low, high: high)
        VStack(spacing: 2) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Palette.line).frame(height: 1).offset(y: Self.height / 2)
                    if showsBand { StripBand(low: low, high: high) }
                    Path { p in
                        for v in past {
                            let x = OnStrip.clamp(OnStrip.place(v, low: low, high: high)) / 100 * w
                            p.move(to: CGPoint(x: x, y: 8))
                            p.addLine(to: CGPoint(x: x, y: 18))
                        }
                    }
                    .stroke(Palette.mark, lineWidth: 1.5)
                    .opacity(0.45)
                    StripDot(tone: tone, limit: limit, off: at < 2 ? .leading : at > 98 ? .trailing : nil)
                        // It starts from the middle of the usual and goes to where the reading is.
                        .position(x: (shown || reduceMotion ? OnStrip.clamp(at) : 50) / 100 * w, y: Self.height / 2)
                }
            }
            .frame(height: Self.height)
            if let words {
                Text(words).font(.app(.small)).monospacedDigit().foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.9), value: shown)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: at)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

/// The usual range itself: the middle 40%, or on to the side it has no end on.
struct StripBand: View {
    var low: Double? = 0
    var high: Double? = 1
    var inset: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            let from = low == nil ? 0 : 0.3, to = high == nil ? 1 : 0.7
            Rectangle().fill(Palette.usual)
                .overlay(alignment: .leading) { if low != nil { Rectangle().fill(Palette.mark).frame(width: 1) } }
                .overlay(alignment: .trailing) { if high != nil { Rectangle().fill(Palette.mark).frame(width: 1) } }
                .frame(width: geo.size.width * (to - from))
                .offset(x: geo.size.width * from)
        }
        .padding(.vertical, inset)
    }
}

/// The reading: a dot, an arrowhead where it's off the end, or a ring for a result that's a limit.
private struct StripDot: View {
    let tone: Tone?
    let limit: Bool
    let off: HorizontalEdge?

    var body: some View {
        let color = tone?.color ?? Palette.ink
        Group {
            if let off {
                Path { p in
                    let tip: CGFloat = off == .leading ? 0 : 12, foot: CGFloat = 12 - tip
                    p.move(to: CGPoint(x: foot, y: 0))
                    p.addLine(to: CGPoint(x: tip, y: 6))
                    p.addLine(to: CGPoint(x: foot, y: 12))
                    p.closeSubpath()
                }
                .fill(color)
            } else if limit {
                Circle().fill(Palette.surface).overlay(Circle().strokeBorder(color, lineWidth: 3))
            } else {
                Circle().fill(color).background(Circle().fill(Palette.surface).padding(-2))
            }
        }
        .frame(width: 12, height: 12)
    }
}

/// A reading on the person's own usual range, or everyone's normal range for a `normal` point (blood oxygen's). `past` is the days before; `format` writes the reading, without its unit.
/// `old`: from an earlier day than the one shown, about which it says nothing, so it's never marked.
struct UsualStrip: View {
    let point: Point
    let past: [Point]
    let format: (Double) -> String
    var old = false
    var showsBand = true

    var body: some View {
        if let low = point.low, let high = point.high {
            let usual = Usual.text(point, format: format), normal = point.normal == true
            RangeStrip(value: point.value, low: low, high: high, past: past.map(\.value), tone: old ? .quiet : Against(point, format: format)?.tone, words: normal ? "Normal \(usual)" : usual, showsBand: showsBand)
                .accessibilityElement()
                .accessibilityLabel("\(normal ? "Normal" : "Usually") \(usual)")
        } else {
            NoUsual()
        }
    }
}

/// In place of a strip while there's no usual.
struct NoUsual: View {
    var body: some View {
        Text(Usual.none)
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .overlay(alignment: .top) { Line().stroke(Palette.mark, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1) }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: rect.maxX, y: 0)) } }
    }
}

/// The same in words, shown only when there's something to say.
struct UsualChip: View {
    let at: Against?

    var body: some View {
        if let at, !at.isInside { Chip(at.words, tone: .watch) }
    }
}
