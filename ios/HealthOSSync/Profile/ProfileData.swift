import SwiftUI

// Profile's Data tab (src/pages/Profile.tsx): your data, deleting it, your account (ProfileAccount.swift), and This
// iPhone (ProfileThisIPhone.swift), which only the app has.

struct YourDataPanel: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let job = ProfileExportJob.shared
        Panel("Your data") {
            VStack(spacing: 0) {
                PanelRow("Integrations", note: "Where your readings come from, and adding more", icon: AppPage.integrations.symbol) { dashboard.open(.integrations) }
                    .accessibilityIdentifier("manageSources")
                Hairline()
                // A server older than own keys has no export either: they came together.
                if !dashboard.availability.aiMissing {
                    PanelRow("Export your data", note: ProfileWords.exportLine, icon: "arrow.down.to.line") {
                        if !job.missing {
                            Button(job.busy ? "Preparing…" : "Download") { job.start(dashboard) }
                                .buttonStyle(.btn(small: true))
                                .disabled(job.busy)
                                .accessibilityIdentifier("exportData")
                                // Where the share sheet points from as a popover (the open iPhone Duo).
                                .background(ProfileExportAnchorView().accessibilityHidden(true))
                        }
                    }
                    Hairline()
                }
                PanelRow("Privacy", note: "How files, food descriptions and recordings are handled", icon: "checkmark.shield") {
                    Button("Open") { dashboard.showWeb("privacy.html") }
                        .buttonStyle(.btn(small: true))
                        .accessibilityLabel("Open the privacy page")
                        .accessibilityIdentifier("privacyDetails")
                }
            }
            if let result = job.result {
                Group { if result.ok { ProfileSaid(result.text) } else { Problem(result.text) } }.accessibilityIdentifier("exportResult")
            }
        }
    }
}

extension APIClient {
    /// POST /api/cycle/delete or /api/nutrition/delete: everything of that kind the server stores for the person.
    /// Answers how many rows went.
    func profileDeleteAll(_ path: String) async throws -> Int {
        struct Reply: Decodable { let deleted: Double? }
        let reply: Reply = try await sendJSON("POST", path)
        return Int(reply.deleted ?? 0)
    }
}

/// What can be deleted whole (DELETIONS).
enum ProfileDeletion: String, CaseIterable, Identifiable {
    case cycle, nutrition

    var id: String { rawValue }
    var path: String { "/\(rawValue)/delete" }
    var what: String { "\(rawValue) data" }
    var note: String { self == .cycle ? "Every cycle entry healthOS keeps for you" : "Every food total, and everything you logged here" }
    var more: String {
        switch self {
        case .cycle: "This removes every cycle entry healthOS keeps for you, and it can't be undone. Entries from Apple Health come back with your next import or iPhone sync, unless you delete them in the Health app or turn off healthOS's access to cycle data in iPhone Settings. Your Watch and WHOOP temperatures stay with your other health data."
        case .nutrition: "This removes every food total healthOS keeps for you and everything you logged here, whether nutrition is on or off, and it can't be undone. With nutrition on, your next import or iPhone sync brings back what's still in Apple Health."
        }
    }

    func done(_ deleted: Int) -> String { deleted > 0 ? "Your \(what) is deleted." : "There was nothing to delete." }

    /// The ones this server has.
    @MainActor
    static func offered(_ dashboard: Dashboard) -> [ProfileDeletion] {
        (dashboard.status?.settings?.cycleTracking != nil ? [.cycle] : []) + (dashboard.nutritionAvailable ? [.nutrition] : [])
    }
}

struct DeleteDataPanel: View {
    @Bindable var draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let offered = ProfileDeletion.offered(dashboard)
        Panel("Delete data") {
            if !offered.isEmpty {
                VStack(spacing: 0) {
                    ForEach(offered) { d in
                        if d != offered.first { Hairline() }
                        PanelRow("Delete all \(d.what)", note: d.note) {
                            Button("Delete") { draft.asking = d }
                                .buttonStyle(.btnDanger(small: true))
                                .disabled(draft.deleting)
                                .accessibilityLabel("Delete all \(d.what)")
                                .accessibilityIdentifier("delete-\(d.rawValue)")
                        }
                    }
                }
            }
            ProfileSaid(draft.deleteDone)
            Problem(draft.deleteError)
            ProfileFine(markdown: ProfileWords.elsewhere + (dashboard.signOutOffered ? ProfileWords.askAdmin : ""))
        }
    }
}

extension ProfileDraft {
    func delete(_ d: ProfileDeletion, _ dashboard: Dashboard) async {
        guard !deleting else { return }
        deleting = true
        deleteDone = ""
        deleteError = nil
        defer { deleting = false }
        do {
            deleteDone = d.done(try await dashboard.fetchForThisSession { try await $0.profileDeleteAll(d.path) })
            // Every page reads again, as the web's notifyDataChanged.
            await dashboard.load()
        } catch {
            if !APIClient.isCancellation(error), dashboard.phase == .ready { deleteError = error.localizedDescription }
        }
    }
}
