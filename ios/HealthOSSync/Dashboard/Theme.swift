import SwiftUI
import UIKit

/// The web's colours (src/ui/ui.css, light and dark), by their names there. DESIGN.md says what each is for: colour
/// means "outside your usual" and nothing else. Each is a token in Tokens.swift, which ThemeTests checks against the CSS.
enum Palette {
    static let page = ColorToken.page.color
    static let surface = ColorToken.surface.color
    static let line = ColorToken.line.color
    static let mark = ColorToken.mark.color
    static let ink = ColorToken.ink.color
    static let muted = ColorToken.muted.color
    static let accent = ColorToken.accent.color
    static let usual = ColorToken.usual.color
    static let watch = ColorToken.watch.color
    static let error = ColorToken.error.color
    static let shadow = ColorToken.shadow.color
    static let hover = ColorToken.hover.color
    static let watchSoft = ColorToken.watchSoft.color
    static let errorSoft = ColorToken.errorSoft.color
    static let data2 = ColorToken.data2.color
    static let data3 = ColorToken.data3.color
    static let stageAwake = ColorToken.stageAwake.color
    static let stageRem = ColorToken.stageRem.color
    static let stageLight = ColorToken.stageLight.color
    static let stageDeep = ColorToken.stageDeep.color
}

/// What a colour says (Tone in src/ui/ui.tsx). `watch`: outside your usual. `error`: something failed, or needs help now.
enum Tone {
    case quiet, watch, error

    var color: Color {
        switch self {
        case .quiet: Palette.mark
        case .watch: Palette.watch
        case .error: Palette.error
        }
    }

    /// The ground behind words about it.
    var ground: Color {
        switch self {
        case .quiet: Palette.hover
        case .watch: Palette.watchSoft
        case .error: Palette.errorSoft
        }
    }
}

extension View {
    /// The web's .panel: a white (or dark) block with a hairline round it and no shadow.
    func card() -> some View {
        padding(Space.pad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelSurface()
    }

    /// Only a panel's ground and edge, for one that lays out its own insides.
    func panelSurface(_ radius: CGFloat = Radius.panel) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Palette.surface, in: shape).overlay(shape.strokeBorder(Palette.line).allowsHitTesting(false))
    }

    /// The web's .inset: a quieter block inside a panel.
    func inset() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.hover, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}

/// One number and its unit (.stat): "72 ms", but "97%" and "35.8°C".
struct BigValue: View {
    let value: String
    var unit = ""

    var body: some View {
        (Text(value).font(.app(.reading)).tracking(-0.48).foregroundStyle(Palette.ink) + Text(Self.suffix(unit)).font(.app(.small)).foregroundStyle(Palette.muted))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true) // smaller for want of width only, never of height on a tight page
    }

    /// The unit as it follows its number: a space before a word, none before % or a degree.
    static func suffix(_ unit: String) -> String { unit.isEmpty || "%°".contains(unit.first!) ? unit : " \(unit)" }
}

/// A few words in a pill (.chip): an outline, or a warning's ground under ink words.
struct Chip: View {
    let text: String
    var tone: Tone?

    init(_ text: String, tone: Tone? = nil) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(.app(.small, weight: .medium))
            .foregroundStyle(tone == .quiet ? Palette.muted : Palette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .background { if let tone, tone != .quiet { Capsule().fill(tone.ground) } else { Capsule().strokeBorder(Palette.line) } }
    }
}

/// The healthOS mark, drawn like the dashboard's Logo (src/components/shell/Logo.tsx) and the app icon.
struct BrandMark: View {
    /// Turns while McFly works; Reduce Motion holds it still.
    var busy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if busy && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                mark.rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * 45))
            }
        } else {
            mark
        }
    }

    private var mark: some View {
        Canvas { ctx, size in
            let unit = min(size.width, size.height) / 32
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var rays = Path()
            for i in 0..<24 {
                let a = Double(i) / 24 * .pi * 2
                let r1 = 5 + Double(i % 2) * 1.5
                let r2 = 13 - Double(i % 3)
                rays.move(to: CGPoint(x: c.x + r1 * unit * cos(a), y: c.y + r1 * unit * sin(a)))
                rays.addLine(to: CGPoint(x: c.x + r2 * unit * cos(a), y: c.y + r2 * unit * sin(a)))
            }
            ctx.stroke(rays, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 1.1 * unit, lineCap: .round))
            let r = 2.4 * unit
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Palette.ink))
        }
        .accessibilityHidden(true)
    }
}
