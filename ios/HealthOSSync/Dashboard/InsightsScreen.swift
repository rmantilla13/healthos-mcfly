import SwiftUI

/// McFly's weekly digest, a short recap of last week (GET /api/mcfly/digest), under More and from the Monday
/// notification. Only the iPhone has it. What else this page held is on Sleep now (patterns) or gone, as on the web.
struct InsightsScreen: View {
    var body: some View {
        PhaseGate { DigestLoader() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page)
    }
}

private struct DigestLoader: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var reply: DigestReply?
    @State private var loaded = false
    @State private var error: String?
    @State private var tries = 0

    var body: some View {
        DigestPage(reply: reply, loaded: loaded, error: error) { tries += 1 }
            .refreshable { await dashboard.load() }
            .task(id: "\(dashboard.generation)|\(tries)") {
                error = nil
                do {
                    // nil (404): the server is older than the digest.
                    reply = try await dashboard.digest()
                    loaded = true
                } catch {
                    // A failed read keeps the digest that's up.
                    if reply == nil, !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
    }
}

/// The page from what DigestLoader read (drawn tests draw it from a fixture).
struct DigestPage: View {
    let reply: DigestReply?
    let loaded: Bool
    var error: String?
    var retry: (() -> Void)?

    var body: some View {
        DuoPage(side: .leadingOfFold) { _ in
            DuoScroll {
                Panel("Your weekly digest", note: week) {
                    if let digest = reply?.digest {
                        McFlyAnswer(text: digest.text)
                    }
                    if loaded {
                        if let note = Self.note(reply) {
                            Text(note).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Loading(error: error, what: "your weekly digest", retry: retry)
                    }
                }
                .padding(.vertical, 16)
            }
        }
    }

    /// "Oct 6 to Oct 12".
    private var week: String? {
        guard let d = reply?.digest, FamilyText.isDay(d.weekStart), FamilyText.isDay(d.weekEnd) else { return nil }
        return "\(Fmt.day(d.weekStart)) to \(Fmt.day(d.weekEnd))"
    }

    /// Why there's no digest, or why it's an older week's.
    static func note(_ reply: DigestReply?) -> String? {
        guard let reply else { return "This server doesn't write weekly digests yet." }
        if !reply.configured || reply.reason == "not_configured" { return "McFly writes the digest, and Ask McFly isn't set up yet." }
        if reply.reason == "off" { return "McFly writes the digest, and Ask McFly is turned off." }
        if reply.reason == "limit" {
            return reply.digest == nil ? "McFly has reached today's limit. Last week's digest will be here tomorrow."
                : "McFly has reached today's limit, so this is the last digest it wrote."
        }
        return reply.digest == nil ? "Last week didn't have enough data for a digest. It needs at least three days with readings." : nil
    }
}
