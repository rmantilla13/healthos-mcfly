import SwiftUI

/// Text with the app's own healthos:// links ("Change it in [your Profile](healthos://profile).") opening their page.
struct LinkedText: View {
    let markdown: String
    @Environment(Dashboard.self) private var dashboard

    init(_ markdown: String) { self.markdown = markdown }

    /// The links underlined, as the web's text links are.
    static func underlined(_ markdown: String) -> AttributedString {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil { text[run.range].underlineStyle = .single }
        return text
    }

    var body: some View {
        Text(Self.underlined(markdown))
            .tint(Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in dashboard.open(url: url) ? .handled : .systemAction })
    }
}
