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

/// One of a few, chosen from a menu (a select.input on the web).
struct MenuField<Value: Hashable>: View {
    let label: String
    @Binding var value: Value
    let options: [(value: Value, label: String)]

    var body: some View {
        let chosen = options.first { $0.value == value }?.label ?? ""
        Menu {
            Picker(label, selection: $value) { ForEach(options, id: \.value) { Text($0.label).tag($0.value) } }
        } label: {
            HStack(spacing: 8) {
                Text(chosen).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
            }
            .inputBox()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(chosen)
    }
}
