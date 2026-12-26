import SwiftUI

// What Profile and its sheets add to the shared pieces: a labelled field, a switch with a line under its name, a sheet's
// parts, and rows that wrap.

/// A labelled field (.settings label): the label at 500 over its control, and a small muted line under it.
struct ProfileField<Control: View>: View {
    let label: String
    var hint: String?
    /// The hint in the critical colour, as the web's .note-bad small ("At least 10 characters." while too short).
    var hintIsBad = false
    @ViewBuilder var control: Control

    init(_ label: String, hint: String? = nil, hintIsBad: Bool = false, @ViewBuilder control: () -> Control) {
        self.label = label
        self.hint = hint
        self.hintIsBad = hintIsBad
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink)
            control
            if let hint {
                Text(hint)
                    .font(.app(.small))
                    .foregroundStyle(hintIsBad ? Palette.error : Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A setting with a switch (SwitchRow in src/ui/ui.tsx): its name and a quiet line under it on the left, the switch at
/// the right. `strong` comes first in the line, in ink: why it can't be turned on.
struct ProfileSwitch: View {
    let title: String
    var strong: String?
    var text: String?
    @Binding var isOn: Bool

    init(_ title: String, strong: String? = nil, text: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.strong = strong
        self.text = text
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.text)).foregroundStyle(Palette.ink)
                if strong != nil || text != nil {
                    (Text(strong.map { "\($0) " } ?? "").foregroundStyle(Palette.ink).fontWeight(.medium) + Text(text ?? "").foregroundStyle(Palette.muted))
                        .font(.app(.small))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.appSwitch)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
    }
}

/// One part of a settings sheet (.profile-sheet > .card): flat on the sheet, a hairline over it when it follows
/// another, its heading at 15 and a muted line under it.
struct ProfileSheetPart<Content: View>: View {
    var title: String?
    var text: String?
    var divided = false
    @ViewBuilder var content: Content

    init(_ title: String? = nil, text: String? = nil, divided: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.text = text
        self.divided = divided
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if title != nil || text != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let title {
                        Text(title)
                            .font(.app(.text, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if let text { ProfileFine(text) }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, divided ? 20 : 0)
        .overlay(alignment: .top) {
            if divided { Rectangle().fill(Palette.line).frame(height: 1) }
        }
    }
}

/// A muted small line (.muted.small).
struct ProfileFine: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.app(.small))
            .lineSpacing(2)
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Views in rows, as the web's flex-wrap: each beside the last while it fits, else on a new row, tops aligned. One
/// wider than a row gets the row to itself, offered the row's width (the largest text sizes).
struct ProfileWrap: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, subview) in subviews.enumerated() {
            let ideal = subview.sizeThatFits(.unspecified)
            if !row.items.isEmpty, row.width + spacing + ideal.width > width {
                rows.append(row)
                row = Row()
            }
            let size = ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
