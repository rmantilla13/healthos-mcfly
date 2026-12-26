import SwiftUI

/// "Choose what Home shows" (src/components/shell/EditWidgets.tsx): the same choices as Profile's, for Home only.
struct EditWidgetsSheet: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss

    static let intro = "Hiding something only changes the page. Your data stays."

    var body: some View {
        SheetScaffold(title: "Choose what Home shows", size: .sm) {
            Text(Self.intro).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            CardChoices(page: .home)
        } footer: {
            Button("Every page's choices") {
                dismiss()
                dashboard.open(AppRoute(.profile, query: ["tab": "show"]))
            }
            .buttonStyle(.btnPlain)
            .accessibilityIdentifier("everyPagesCards")
            Button("Done") { dismiss() }
                .buttonStyle(.btnPrimary)
                .accessibilityIdentifier("editWidgetsDone")
        }
    }
}
