import SwiftUI

extension String {
    /// The web's mark for a value there isn't: a dash, never a zero.
    static let emptyValue = "—"
}

/// A value there isn't, as the web shows it ("—" in the muted ink), read by VoiceOver as "No data".
struct EmptyValue: View {
    var body: some View {
        Text(String.emptyValue)
            .foregroundStyle(Palette.muted)
            .accessibilityLabel("No data")
    }
}

/// A page's intro (PageIntro.tsx): a heading and a line about the page, its actions (pills) beside them or, when
/// there's no room, under them, and an optional slot below for the page's tabs or range picker.
///
///     PageIntro("Vitals", sub: "Your heart, breathing and temperature.") {
///         Button("Manage sources") { … }.buttonStyle(.btn)
///     }
struct PageIntro<Actions: View, Slot: View>: View {
    var title: String?
    var sub: String?
    @ViewBuilder var actions: Actions
    @ViewBuilder var slot: Slot

    init(_ title: String? = nil, sub: String? = nil, @ViewBuilder actions: () -> Actions, @ViewBuilder slot: () -> Slot) {
        self.title = title
        self.sub = sub
        self.actions = actions()
        self.slot = slot()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    text
                    Spacer(minLength: 0)
                    HStack(spacing: 10) { actions }
                }
                VStack(alignment: .leading, spacing: 12) {
                    text
                    HStack(spacing: 10) { actions }
                }
            }
            slot
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.app(.reading, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            if let sub { Text(sub).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

extension PageIntro where Slot == EmptyView {
    init(_ title: String? = nil, sub: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.init(title, sub: sub, actions: actions) { EmptyView() }
    }
}

extension PageIntro where Actions == EmptyView, Slot == EmptyView {
    init(_ title: String? = nil, sub: String? = nil) {
        self.init(title, sub: sub, actions: { EmptyView() }) { EmptyView() }
    }
}
