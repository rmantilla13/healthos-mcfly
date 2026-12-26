import SwiftUI

/// The web's buttons (.btn in src/ui/ui.css): an outlined one, the page's main one in the accent, one that's only its
/// words, and one that deletes. `small` beside a row or in a panel's head. Words wrap rather than get cut off.
///
///     Button("Save") { … }.buttonStyle(.btnPrimary)
///     Button("Change") { … }.buttonStyle(.btn(small: true))
struct BtnStyle: ButtonStyle {
    enum Kind { case outlined, primary, plain, danger }
    var kind: Kind = .outlined
    var small = false
    /// As wide as the room it has.
    var wide = false

    func makeBody(configuration: Configuration) -> some View { BtnBody(configuration: configuration, style: self) }
}

private struct BtnBody: View {
    let configuration: ButtonStyleConfiguration
    let style: BtnStyle
    @Environment(\.isEnabled) private var isEnabled

    private static let pressed = Themed(ColorToken.ink.value.light.mixed(0.14, with: ColorToken.accent.value.light),
                                        ColorToken.ink.value.dark.mixed(0.14, with: ColorToken.accent.value.dark)).color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        configuration.label
            .font(.app(style.small ? .small : .text, weight: .medium))
            .foregroundStyle(ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, style.small ? 12 : 16)
            .padding(.vertical, 4)
            .frame(maxWidth: style.wide ? .infinity : nil, minHeight: style.small ? 32 : 44)
            .background(ground, in: shape)
            .overlay(shape.strokeBorder(edge))
            // A small one still answers to a finger 44 points tall.
            .contentShape(Rectangle().inset(by: style.small ? -6 : 0))
    }

    private var ink: Color {
        guard isEnabled else { return Palette.muted }
        switch style.kind {
        case .outlined: return Palette.ink
        case .primary: return Palette.surface
        case .plain: return Palette.accent
        case .danger: return Palette.error
        }
    }

    private var ground: Color {
        if style.kind == .plain { return configuration.isPressed ? Palette.hover : .clear }
        guard isEnabled else { return Palette.hover }
        if style.kind == .primary { return configuration.isPressed ? Self.pressed : Palette.accent }
        return configuration.isPressed ? Palette.hover : Palette.surface
    }

    private var edge: Color {
        if style.kind == .plain { return .clear }
        guard isEnabled else { return Palette.line }
        return style.kind == .primary ? .clear : Palette.mark
    }
}

extension ButtonStyle where Self == BtnStyle {
    static var btn: BtnStyle { BtnStyle() }
    static func btn(small: Bool = false, wide: Bool = false) -> BtnStyle { BtnStyle(small: small, wide: wide) }
    static var btnPrimary: BtnStyle { BtnStyle(kind: .primary) }
    static func btnPrimary(small: Bool = false, wide: Bool = false) -> BtnStyle { BtnStyle(kind: .primary, small: small, wide: wide) }
    static var btnPlain: BtnStyle { BtnStyle(kind: .plain) }
    static func btnPlain(small: Bool) -> BtnStyle { BtnStyle(kind: .plain, small: small) }
    static var btnDanger: BtnStyle { BtnStyle(kind: .danger) }
    static func btnDanger(small: Bool) -> BtnStyle { BtnStyle(kind: .danger, small: small) }
}

/// A button that's only its picture (.icon-btn): 44 points square. Give it a label.
struct IconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ systemName: String, _ label: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isEnabled ? Palette.muted : Palette.line)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The web's switch (.switch): the accent when on. It's the system's own switch, so it keeps its feel, haptics and
/// VoiceOver; only its colour is the web's. Set for the whole app at the root, and in SheetScaffold.
struct AppSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Palette.accent)
    }
}

extension ToggleStyle where Self == AppSwitchStyle {
    static var appSwitch: AppSwitchStyle { AppSwitchStyle() }
}

extension View {
    /// A text field's box (.input).
    func inputBox(problem: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return font(.app(.text))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .fixedSize(horizontal: false, vertical: true) // a tight page would press it to 44 and its words would spill out
            .background(Palette.surface, in: shape)
            .overlay(shape.strokeBorder(problem ? Palette.error : Palette.mark))
    }
}
