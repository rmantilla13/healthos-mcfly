import SwiftUI

// Profile's Sharing tab (src/pages/Profile.tsx): the Family board, and the comparison with people your age
// (Peers/AgeGroupPanel.swift).

struct FamilySharingPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let sharing = draft.family.shown("familySharing", settings.familySharing) == true
        let board = dashboard.familyBoard
        Panel("Family") {
            if dashboard.signOutOffered {
                VStack(spacing: 0) {
                    ProfileSwitch("Share with family", text: ProfileWords.familyShare, isOn: Binding(get: { sharing }, set: { put("familySharing", $0) }))
                        .accessibilityIdentifier("familySharing")
                    if sharing, settings.cycleTracking == true {
                        Hairline()
                        ProfileSwitch("Show my cycle phase to family", text: ProfileWords.sharePhase,
                                      isOn: Binding(get: { draft.family.shown("shareCyclePhase", settings.shareCyclePhase) == true }, set: { put("shareCyclePhase", $0) }))
                            .accessibilityIdentifier("shareCyclePhase")
                    }
                }
                Problem(draft.family.error)
                if sharing, let board, board.sharing, let others = ProfileWords.sharingWith(board.members.filter { !$0.isYou }.map(\.name)) {
                    Text(others).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                }
                ProfileFine(ProfileWords.familySees)
            } else if dashboard.authMode == "open" {
                Text(ProfileWords.familyNoAccounts).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: "\(dashboard.generation)|\(sharing)") { if sharing { await dashboard.loadFamily() } }
    }

    private func put(_ key: String, _ on: Bool) {
        Task { if await draft.family.put([key: on], dashboard) { await dashboard.loadFamily(force: true) } }
    }
}
