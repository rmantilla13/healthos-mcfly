import SwiftUI

/// Profile's AI tab (AiSettings in src/components/ai/AiSheets.tsx): what answers in Ask McFly, and what reads meals,
/// voice notes and portraits, each with its key sheet. A server older than own keys says it isn't set up.
struct AskMcFlyPanel: View {
    let open: (ProfileSheet) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Panel("Ask McFly") {
            if let ai = dashboard.availability.ai.value {
                VStack(alignment: .leading, spacing: 4) {
                    (Text(AIWords.using(ai)).foregroundStyle(Palette.ink) + Text(ai.chat?.model.map { " (\($0))" } ?? "").font(.app(.small)).foregroundStyle(Palette.muted))
                    if let chat = ai.chat, let choice = ChatChoice(chat.source == "shared" ? "shared" : chat.provider) { ProfileFine(AIWords.whereQuestionsGo(choice)) }
                }
                .fixedSize(horizontal: false, vertical: true)
                if ai.byok {
                    Button("Change who answers") { open(.chatbot) }.buttonStyle(.btn).accessibilityIdentifier("manageChatbot")
                }
            } else {
                AINotRead(what: "your AI settings")
            }
        }
    }
}

struct MealsAndVoicePanel: View {
    let open: (ProfileSheet) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if let ai = dashboard.availability.ai.value {
            let on = Self.runsOn(ai)
            Panel("Meals, voice notes and portraits") {
                VStack(spacing: 0) {
                    PanelRow("Meal photos and descriptions", note: "Estimates what's in a meal", icon: "fork.knife") { value(on.meals) }
                    Hairline()
                    PanelRow("Voice notes", note: "Turns what you say into words", icon: "mic") { value(on.voice) }
                    Hairline()
                    PanelRow("Portraits", note: "Makes a picture of you from your photo", icon: "photo") { value(on.portraits) }
                }
                if ai.byok {
                    Button(ai.key("openai") == nil ? "Connect your OpenAI key" : "Change your OpenAI key") { open(.openai) }
                        .buttonStyle(.btn)
                        .accessibilityIdentifier("manageOpenAI")
                } else {
                    ProfileFine("Storing your own AI keys isn't set up on this server.")
                }
            }
        }
    }

    private func value(_ text: String) -> some View { Text(text).font(.app(.small)).foregroundStyle(Palette.muted).multilineTextAlignment(.leading) }

    /// What reads meals, and what voice notes and portraits run on, in a few words each (runsOn).
    static func runsOn(_ s: AiStatus) -> (meals: String, voice: String, portraits: String) {
        let openai = { (on: Bool) in !on ? (s.byok ? "Needs an OpenAI key" : "Not set up") : s.key("openai") != nil ? "Your OpenAI key" : "This server's OpenAI key" }
        let meals = s.estimate.map { $0.source == "shared" ? "healthOS's shared Claude" : "Your \(AIProvider.label($0.provider) ?? $0.provider) key" }
        return (meals ?? (s.byok ? "Needs an OpenAI or Claude key" : "Not set up"), openai(s.voice), openai(s.portraits))
    }
}

/// Before GET /api/ai has answered, or when it couldn't: loading, what went wrong with Try again, or that this server has
/// none.
private struct AINotRead: View {
    let what: String
    @Environment(Dashboard.self) private var dashboard
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if dashboard.availability.aiMissing {
                ProfileFine("Storing your own AI keys isn't set up on this server.")
            } else {
                Loading(error: error, what: what) { attempt += 1 }
            }
        }
        .task(id: attempt) {
            error = nil
            await dashboard.loadAI(force: attempt > 0)
            guard !Task.isCancelled, dashboard.availability.ai == .unknown else { return }
            // loadAI keeps quiet about a failure, so ask once more for its words.
            do { _ = try await dashboard.fetchForThisSession { try await $0.aiStatus() } } catch {
                if !APIClient.isCancellation(error) { self.error = error.localizedDescription }
            }
        }
    }
}
