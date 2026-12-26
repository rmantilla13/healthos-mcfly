import SwiftUI

/// A card that opens in place (Profile's .profile-collapse): an icon, a sage title with a muted line under it, and a
/// + or − on the right. Its body is built only while it's open, as on the web.
///
///     Collapsible("Your age group", meta: "Off", systemImage: "person.3") {
///         PeersSection()
///     }
struct Collapsible<Content: View>: View {
    let title: String
    var meta: String?
    var systemImage: String?
    @ViewBuilder var content: Content
    @State private var open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, meta: String? = nil, systemImage: String? = nil, startsOpen: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.meta = meta
        self.systemImage = systemImage
        self.content = content()
        _open = State(initialValue: startsOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    if let systemImage { RowIcon(systemName: systemImage, width: 22) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.app(.text, weight: .medium)).foregroundStyle(Palette.accent)
                        if let meta, !meta.isEmpty { Text(meta).font(.app(.small)).foregroundStyle(Palette.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: open ? "minus" : "plus")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityHint(open ? "Closes this section" : "Opens this section")
            .accessibilityAddTraits(.isHeader)

            if open {
                VStack(alignment: .leading, spacing: 14) { content }
                    .font(.app(.small))
                    .padding(.horizontal, 18)
                    .padding(.top, 2)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }
}
