import SwiftUI

/// One of a few to choose (.choice in src/ui/ui.css): an icon, a name and a line under it, and anything at the far end.
/// The chosen one has the accent's edge and the ground of a row under a finger.
///
///     ChoiceCard("3D body", subtitle: "Your readings where they're taken", icon: "figure.stand", isOn: on) { … }
struct ChoiceCard<Accessory: View>: View {
    let title: String
    var subtitle: String?
    var icon: String?
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var accessory: Accessory

    init(_ title: String, subtitle: String? = nil, icon: String? = nil, isOn: Bool, action: @escaping () -> Void, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.isOn = isOn
        self.action = action
        self.accessory = accessory()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { RowIcon(systemName: icon, color: Palette.ink) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.app(.text)).foregroundStyle(Palette.ink)
                    if let subtitle { Text(subtitle).font(.app(.small)).foregroundStyle(Palette.muted) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                accessory
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity)
            .background(isOn ? Palette.hover : Palette.surface, in: shape)
            .overlay(shape.strokeBorder(isOn ? Palette.accent : Palette.mark, lineWidth: isOn ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // Choosing one card turns another off: only the one chosen taps.
        .sensoryFeedback(.selection, trigger: isOn) { _, on in on }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

extension ChoiceCard where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, isOn: Bool, action: @escaping () -> Void) {
        self.init(title, subtitle: subtitle, icon: icon, isOn: isOn, action: action) { EmptyView() }
    }
}

/// A chip that turns on and off (.choice): the ink edge says it's on.
///
///     ChipToggle("Running", isOn: $running)
struct ChipToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button { isOn.toggle() } label: {
            Text(title)
                .font(.app(.text))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Palette.surface, in: shape)
                .overlay(shape.strokeBorder(isOn ? Palette.ink : Palette.mark, lineWidth: isOn ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
