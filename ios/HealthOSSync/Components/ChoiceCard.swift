import SwiftUI

/// A radio card (.ai-choice on the web): a round mark, a name and a muted line, and anything else under them (a Badge).
/// The chosen one has the ink edge.
///
///     ChoiceCard("Anthropic", subtitle: "Claude", isOn: provider == .anthropic) { provider = .anthropic }
struct ChoiceCard<Accessory: View>: View {
    let title: String
    var subtitle: String?
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var accessory: Accessory
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, subtitle: String? = nil, isOn: Bool, action: @escaping () -> Void, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.isOn = isOn
        self.action = action
        self.accessory = accessory()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                RadioMark(isOn: isOn).padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
                    if let subtitle { Text(subtitle).font(.app(.small)).foregroundStyle(Palette.muted) }
                    accessory
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
            .background {
                shape.fill(Palette.surface)
            }
            .overlay(shape.strokeBorder(isOn ? Palette.ink : Palette.mark))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.7)
        }
        .buttonStyle(.plain)
        // Choosing one card turns another off: only the one chosen taps.
        .sensoryFeedback(.selection, trigger: isOn) { _, on in on }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

extension ChoiceCard where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, isOn: Bool, action: @escaping () -> Void) {
        self.init(title, subtitle: subtitle, isOn: isOn, action: action) { EmptyView() }
    }
}

/// A radio's round mark: an empty ring, or the accent with its dot. It grows with the card's name.
struct RadioMark: View {
    let isOn: Bool
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Palette.accent : Palette.surface)
            Circle().strokeBorder(isOn ? Palette.accent : Palette.mark)
            if isOn { Circle().fill(Palette.surface).padding(size * 0.3) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
