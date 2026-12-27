import SwiftUI

/// The More tab (TabBar in Shell.tsx): the pages the tab bar has no room for, then what's yours rather than the app's:
/// Profile, Integrations, Admin for admins, the privacy page and signing out. Always there, signed in or not, so Profile
/// (and the server address on it) can be reached before sign-in.
struct MoreScreen: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        // One column, as on the phone: full width upright on the open iPhone Duo, and on the leading side of the fold when
        // it's open sideways (§7), where nothing tappable meets the fold.
        DuoPage(side: .leadingOfFold) { _ in
            DuoScroll {
                VStack(alignment: .leading, spacing: 14) {
                    group(dashboard.morePages.map { page in
                        Row(id: "more.\(page.rawValue)", title: page.title, icon: page.symbol) { dashboard.open(AppRoute(page)) }
                    })
                    group(yours)
                    PageFooter()
                }
                .padding(.vertical, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
    }

    private struct Row: Identifiable {
        let id: String, title: String, icon: String
        let run: () -> Void
    }

    private var yours: [Row] {
        let pages: [AppPage] = [.profile, .integrations] + (dashboard.isAdmin ? [.admin] : [])
        return pages.map { page in Row(id: "more.\(page.rawValue)", title: page.title, icon: page.symbol) { dashboard.open(AppRoute(page)) } }
            // Public and static on every server: no sign-in needed in the web view.
            + [Row(id: "more.privacy", title: "Privacy", icon: "checkmark.shield") { dashboard.showWeb("privacy.html") }]
            + (dashboard.signOutOffered ? [Row(id: "signOut", title: "Sign out", icon: "rectangle.portrait.and.arrow.right") { Task { await dashboard.signOut() } }] : [])
    }

    private func group(_ rows: [Row]) -> some View {
        Panel {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline() }
                    PanelRow(row.title, icon: row.icon, open: row.run) { EmptyView() }.accessibilityIdentifier(row.id)
                }
            }
        }
    }
}
