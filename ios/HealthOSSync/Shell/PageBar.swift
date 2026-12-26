import SwiftUI

extension View {
    /// What every page's bar has besides its title (Shell.tsx .bar): that the readings are made up, on a demo, and Search
    /// once it's built (`SearchScreen.ready`), which gives way first in the iPhone Duo's vertical bar (O2, O8). Home
    /// hides the bar and has its own (HomeBar).
    func pageBar() -> some View { modifier(PageBar()) }
}

private struct PageBar: ViewModifier {
    @Environment(Dashboard.self) private var dashboard

    func body(content: Content) -> some View {
        content.toolbar {
            if SearchScreen.ready {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dashboard.searchOpen = true } label: { Label("Search", systemImage: "magnifyingglass") }.accessibilityIdentifier("search")
                }
                .duoVisibilityPriority(.normal)
            }
            if dashboard.phase == .ready, dashboard.status?.demo == true {
                if #available(iOS 26, *) {
                    // The chip is its own shape: no glass bubble around it.
                    ToolbarItem(placement: .topBarTrailing) { DemoChip() }.sharedBackgroundVisibility(.hidden).duoVisibilityPriority(.high)
                } else {
                    ToolbarItem(placement: .topBarTrailing) { DemoChip() }.duoVisibilityPriority(.high)
                }
            }
        }
    }
}

/// "Demo data", to Integrations where it's turned off.
struct DemoChip: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Button { dashboard.open(.integrations) } label: {
            Chip("Demo data", tone: .quiet).fixedSize().frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Integrations")
        .accessibilityIdentifier("demoChip")
    }
}

/// The line under every page on the web; here under Home and More.
struct PageFooter: View {
    var body: some View {
        Text("healthOS shows your own measurements. It doesn't diagnose.")
            .font(.app(.small))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}
