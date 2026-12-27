import SwiftUI

/// Says so when parts of a page are hidden by choice, so nothing is missing without a word (HiddenHere in the web's
/// CardChoices.tsx). `ids`: the choices the page follows.
struct HiddenHere: View {
    let ids: [String]
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let off = ids.filter { !dashboard.cardShown($0) }.count
        if dashboard.status?.settings != nil, off > 0, let page = Cards.all.first(where: { $0.id == ids[0] })?.page {
            WrapLayout(spacing: 4, lineSpacing: 0) {
                Text(off == 1 ? "1 part of this page is hidden." : "\(off) parts of this page are hidden.").foregroundStyle(Palette.muted).frame(minHeight: 44)
                Button("Choose what shows") { dashboard.open(AppRoute(.profile, query: ["tab": "show", "page": page.rawValue])) }
                    .buttonStyle(.plain).underline().foregroundStyle(Palette.ink).frame(minHeight: 44)
            }
            .font(.app(.small))
            .duoOneSide()
        }
    }
}
