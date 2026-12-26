import XCTest
@testable import HealthOSSync

/// Ask McFly's page (Dashboard/McFly.swift, AI/McFlyPage.swift) against the web's src/pages/McFly.tsx: its words, whose key answers or how many questions are left, why it can't answer
/// here and what to do about it, every step it read, Stop, and its answers' little Markdown.
@MainActor
final class McFlyTests: XCTestCase {
    private func web(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }

    private func status(_ json: String) throws -> McFlyStatus { try JSONDecoder().decode(McFlyStatus.self, from: Data(json.utf8)) }

    // MARK: Words

    func testThePagesWordsAreTheWebs() throws {
        let page = try web("src/pages/McFly.tsx")
        var words = [McFlyWords.tryThese, McFlyWords.thinking, McFlyWords.steps, McFlyWords.stopped, McFlyWords.noAnswer,
                     McFlyWords.couldNotAnswer, McFlyWords.unreachable, McFlyWords.connect, "New chat", "Stop", "Ask", "Your question", "Change AI", "Use your own key",
                     "You've reached today's question limit.", "Ask about your health data…", "You've reached today's limit on your own key.",
                     "No sleep, heart or activity readings yet", "McFly answers from your own data. Connect a watch, WHOOP or another source to ask about it.", "Connect a device",
                     McFlyWords.title(.off), McFlyWords.title(.notSetUp), " You can connect your own AI key: OpenAI, Claude or Gemini."]
        words += McFlyWords.starters.map(\.ask)
        for off in [McFlyUnavailable.off, .notSetUp] {
            for (admin, byok) in [(true, false), (false, true), (false, false)] {
                words.append(McFlyWords.text(off, admin: admin, byok: byok).replacingOccurrences(of: " You can connect your own AI key: OpenAI, Claude or Gemini.", with: ""))
            }
        }
        for w in words { XCTAssertTrue(page.contains(w), "“\(w)” isn't in McFly.tsx") }
        XCTAssertEqual(McFlyWords.starters.count, 5)
        XCTAssertTrue(page.contains("const PROVIDER = { anthropic: 'Claude', openai: 'OpenAI', gemini: 'Gemini' } as const;"))
        // The web has no button for it over Home any more.
        XCTAssertFalse(try web("src/App.tsx").contains("AskPill"))
    }

    /// What McFly may read, in the web's sentence, naming food and cycle only while that person has them on.
    func testWhatMcFlyReadsNamesFoodAndCycleOnlyWhileTheyreOn() throws {
        let rest = " McFly reads your data to answer. It isn't a doctor."
        XCTAssertTrue(try web("src/pages/McFly.tsx").contains("Questions about your own readings, workouts and blood results, and your food and cycle while those are on.\(rest)"))
        XCTAssertEqual(McFlyWords.reads(food: false, cycle: false), "Questions about your own readings, workouts and blood results." + rest)
        XCTAssertEqual(McFlyWords.reads(food: true, cycle: false), "Questions about your own readings, workouts and blood results, and your food." + rest)
        XCTAssertEqual(McFlyWords.reads(food: false, cycle: true), "Questions about your own readings, workouts and blood results, and your cycle." + rest)
        XCTAssertEqual(McFlyWords.reads(food: true, cycle: true), "Questions about your own readings, workouts and blood results, and your food and cycle." + rest)
    }

    /// A question to start with shows only when there are readings to answer it from.
    func testStartersFollowTheReadingsThereAre() {
        XCTAssertEqual(McFlyScreen.starters(nil).count, 5, "all of them until it's known")
        XCTAssertEqual(McFlyScreen.starters([:]), [])
        let point = [Point(date: "2026-10-18", value: 1)]
        XCTAssertEqual(McFlyScreen.starters(["steps": point, "sleep_hours": []]), [McFlyWords.starters[3].ask])
        XCTAssertEqual(McFlyScreen.starters(["sleep_hours": point]), [McFlyWords.starters[0].ask, McFlyWords.starters[4].ask])
    }

    func testWhatToDoWhenMcFlyCantAnswerHere() {
        XCTAssertEqual(McFlyWords.text(.off, admin: false, byok: false), "Ask the admin to turn it on.")
        XCTAssertEqual(McFlyWords.text(.notSetUp, admin: false, byok: true),
                       "There's no shared assistant on this server. You can connect your own AI key: OpenAI, Claude or Gemini.")
        XCTAssertEqual(McFlyWords.text(.off, admin: true, byok: true),
                       "Set a daily question limit above 0 in Admin → Settings. You can connect your own AI key: OpenAI, Claude or Gemini.")
    }

    // MARK: Status

    func testWhyItCantAnswerFollowsTheServersStatus() throws {
        let fixture = try JSONDecoder().decode(McFlyStatus.self, from: Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/mcfly.json")))
        XCTAssertEqual(fixture.unavailable, .notSetUp, "a local server with no assistant")
        XCTAssertEqual(try status(#"{"configured":true,"limit":0,"usedToday":0,"provider":"anthropic","source":"shared","limited":true}"#).unavailable, .off)
        XCTAssertNil(try status(#"{"configured":true,"limit":200,"usedToday":0,"provider":"gemini","source":"own","limited":false}"#).unavailable)
        XCTAssertNil(try status(#"{"configured":true,"limit":30,"usedToday":30}"#).unavailable, "out of questions is still on")
        // The same as Availability's McFlyState, which other pages read.
        for json in [#"{"configured":false,"limit":50,"usedToday":0}"#, #"{"configured":true,"limit":0,"usedToday":0,"source":"shared"}"#,
                     #"{"configured":true,"limit":0,"usedToday":0,"source":"own"}"#, #"{"configured":true,"limit":5,"usedToday":1}"#] {
            let s = try status(json)
            switch McFlyState(s) {
            case .available: XCTAssertNil(s.unavailable, json)
            case .off: XCTAssertEqual(s.unavailable, .off, json)
            case .notSetUp: XCTAssertEqual(s.unavailable, .notSetUp, json)
            case .unknown: XCTFail(json)
            }
        }
    }

    func testAnOwnKeyNamesItsProviderNeverTheCapAsQuestionsLeft() throws {
        let own = try status(#"{"configured":true,"limit":200,"usedToday":3,"provider":"openai","source":"own","limited":false}"#)
        XCTAssertEqual(McFlyWords.leftLine(own), "Answers come from your OpenAI key.")
        XCTAssertNil(own.questionsLeft)
        XCTAssertEqual(McFlyWords.leftLine(try status(#"{"configured":true,"limit":200,"usedToday":0,"provider":"anthropic","source":"own"}"#)), "Answers come from your Claude key.")
        XCTAssertEqual(McFlyWords.leftLine(try status(#"{"configured":true,"limit":200,"usedToday":0,"source":"own"}"#)), "Answers come from your key.")
        let capped = try status(#"{"configured":true,"limit":200,"usedToday":200,"provider":"gemini","source":"own","limited":false}"#)
        XCTAssertEqual(capped.questionsLeft, 0)
        XCTAssertEqual(McFlyWords.leftLine(capped), "You've reached today's limit on your own key.")
        XCTAssertEqual(McFlyWords.placeholder(capped), "You've reached today's question limit.")
        XCTAssertFalse(McFlyWords.leftLine(own).contains("question"), "never “197 questions left today”")
    }

    func testTheSharedKeyCountsDownTodaysQuestions() throws {
        let s = try status(#"{"configured":true,"limit":30,"usedToday":4,"provider":"anthropic","source":"shared","limited":true}"#)
        XCTAssertEqual(McFlyWords.leftLine(s), "26 questions left today.")
        XCTAssertEqual(McFlyWords.leftLine(try status(#"{"configured":true,"limit":30,"usedToday":29}"#)), "1 question left today.")
        let out = try status(#"{"configured":true,"limit":30,"usedToday":31}"#)
        XCTAssertEqual(out.questionsLeft, 0)
        XCTAssertEqual(McFlyWords.leftLine(out), "0 questions left today.")
        XCTAssertEqual(McFlyWords.placeholder(out), "You've reached today's question limit.")
        XCTAssertEqual(McFlyWords.placeholder(s), "Ask about your health data…")
        XCTAssertNil(try status(#"{"configured":true,"limit":0,"usedToday":0}"#).questionsLeft)
    }

    // MARK: An answer

    func testTheMarkSaysWhatMcFlyIsDoing() {
        var m = McFlyMessage(role: .assistant, content: "", pending: true)
        XCTAssertEqual(m.working, McFlyWords.thinking, "nothing read or said yet")
        m.apply(.tool("Looking at your sleep"))
        m.apply(.tool("Comparing with the week before"))
        XCTAssertEqual(m.steps, ["Looking at your sleep", "Comparing with the week before"])
        XCTAssertEqual(m.working, "Comparing with the week before", "the one it's on")
        m.apply(.text("You slept"))
        XCTAssertEqual(m.working, "", "once words come, the mark alone says there's more")
        m.finishAnswer()
        XCTAssertFalse(m.pending)
        XCTAssertNil(m.error)
    }

    func testStopKeepsWhatArrivedAndSaysStopped() {
        for words in ["", "Your steps were up", "\n\n"] {
            var m = McFlyMessage(role: .assistant, content: "", pending: true)
            m.apply(.tool("Looking at your steps"))
            if !words.isEmpty { m.apply(.text(words)) }
            m.stop()
            m.finishAnswer()
            XCTAssertNil(m.error, "stopping isn't a failure")
            XCTAssertEqual(m.note, "Stopped.")
            XCTAssertEqual(m.content, words)
        }
        var partly = McFlyMessage(role: .assistant, content: "", pending: true)
        partly.apply(.text("Your steps were up"))
        partly.stop()
        partly.finishAnswer()
        let turns = McFlyMessage.history([McFlyMessage(role: .user, content: "Steps?"), partly], question: "And sleep?")
        XCTAssertEqual(turns.map(\.content), ["Steps?", "Your steps were up", "And sleep?"], "and McFly reads it back, as the web's does")
    }

    func testStopEndsTheRequestAndTheConversationCarriesOn() async throws {
        let saved = UserDefaults.standard.string(forKey: "serverURL")
        defer { if let saved { UserDefaults.standard.set(saved, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") } }
        Config.serverText = "http://127.0.0.1:9" // nothing listens here
        let chat = McFlyChat()
        chat.send("How did I sleep?")
        XCTAssertTrue(chat.streaming, "streaming from the tap, so Stop shows at once")
        chat.send("Again?")
        chat.stop()
        for _ in 0..<200 where chat.streaming { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(chat.streaming)
        XCTAssertEqual(chat.messages.map(\.content), ["How did I sleep?", ""], "a second tap while it streams sends nothing")
        XCTAssertEqual(chat.messages.last?.note, "Stopped.")
        XCTAssertNil(chat.messages.last?.error)
        XCTAssertEqual(chat.messages.last?.pending, false)

        // Not stopped: a server that can't be reached says so under the question.
        chat.send("And my steps?")
        for _ in 0..<500 where chat.streaming { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(chat.streaming)
        XCTAssertEqual(chat.messages.count, 4)
        XCTAssertEqual(chat.messages.last?.error, McFlyWords.unreachable)
        XCTAssertEqual(chat.draft, "And my steps?", "the question goes back in the box, to send again")

        // Forgotten (signed out) while asking: the request ends and nothing is left.
        chat.send("One more?")
        chat.forget()
        XCTAssertFalse(chat.streaming)
        XCTAssertTrue(chat.messages.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(chat.messages.isEmpty, "an answer on its way never lands in the next person's conversation")
        chat.stop() // nothing streaming: nothing happens
        XCTAssertFalse(chat.streaming)
    }

    func testAFailedStatusReadKeepsWhatWasKnown() async {
        let saved = UserDefaults.standard.string(forKey: "serverURL")
        defer { if let saved { UserDefaults.standard.set(saved, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") } }
        Config.serverText = "http://127.0.0.1:9"
        let chat = McFlyChat()
        let known = McFlyStatus(configured: true, limit: 30, usedToday: 2, provider: "anthropic", source: "shared", limited: true)
        chat.status = known
        await chat.refreshStatus()
        XCTAssertEqual(chat.status, known, "offline isn't “not set up”")
        chat.forget()
        XCTAssertNil(chat.status)
    }

    // MARK: Against a server (AIStubServer: made-up answers on 127.0.0.1)

    /// Points the app at `server` for one test, putting the address back after.
    private func use(_ server: AIStubServer) {
        let saved = UserDefaults.standard.string(forKey: "serverURL")
        addTeardownBlock {
            server.stop()
            if let saved { UserDefaults.standard.set(saved, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
        }
        Config.serverText = server.url.absoluteString
    }

    /// Waits for `condition`, failing the test if it doesn't come within `seconds`.
    private func expect(_ message: String = "", within seconds: Double = 5, file: StaticString = #filePath, line: UInt = #line,
                        _ condition: () -> Bool) async {
        let held = await AIStubServer.wait(seconds, until: condition)
        XCTAssertTrue(held, message, file: file, line: line)
    }

    private let sharedStatus = #"{"configured":true,"limit":30,"usedToday":30,"provider":"anthropic","source":"shared","limited":true}"#

    private func signedIn() -> Dashboard {
        let d = Dashboard()
        d.phase = .ready
        d.mcfly.status = McFlyStatus(configured: true, limit: 30, usedToday: 2, provider: "anthropic", source: "shared", limited: true)
        var answer = McFlyMessage(role: .assistant, content: "")
        answer.apply(.text("About 7 hours."))
        answer.finishAnswer()
        d.mcfly.messages = [McFlyMessage(role: .user, content: "How did I sleep?"), answer]
        return d
    }

    func testA401FromTheChatBringsUpSignInAndForgetsTheConversation() async throws {
        let server = try await AIStubServer.start(["POST /api/mcfly/chat": .json(401, #"{"error":"Sign in required"}"#)])
        use(server)
        let d = signedIn()
        d.mcfly.attach(to: d)
        d.mcfly.send("And my resting heart rate?")
        await expect("a 401 from the chat brings up sign-in at once, as the web's healthos:signin") { d.phase == .signIn }
        XCTAssertFalse(d.mcfly.streaming)
        XCTAssertTrue(d.mcfly.messages.isEmpty, "nothing of the conversation stays, never “Sign in to see your dashboard.” under it")
        XCTAssertNil(d.mcfly.status)
        XCTAssertEqual(server.requests("POST /api/mcfly/chat").count, 1)
        let sent = try JSONDecoder().decode([String: [[String: String]]].self, from: try XCTUnwrap(server.requests("POST /api/mcfly/chat").first).body)
        XCTAssertEqual(sent, ["messages": [["role": "user", "content": "How did I sleep?"], ["role": "assistant", "content": "About 7 hours."],
                                           ["role": "user", "content": "And my resting heart rate?"]]], "the history and the new question, as the web sends them")
        XCTAssertEqual(server.requests("POST /api/mcfly/chat").first?.headers["x-healthos"], "1")

        // With no dashboard attached (a conversation on its own), a 401 still leaves nothing of it.
        let chat = McFlyChat()
        chat.messages = [McFlyMessage(role: .user, content: "Steps?")]
        chat.send("And sleep?")
        await expect { !chat.streaming }
        XCTAssertTrue(chat.messages.isEmpty)
    }

    func testA401FromTheStatusBringsUpSignIn() async throws {
        let server = try await AIStubServer.start(["GET /api/mcfly": .json(401, #"{"error":"Sign in required"}"#)])
        use(server)
        let d = signedIn()
        d.mcfly.attach(to: d)
        await d.mcfly.refreshStatus()
        XCTAssertEqual(d.phase, .signIn, "as the web's useApi('/mcfly') does on a 401")
        XCTAssertTrue(d.mcfly.messages.isEmpty)
        XCTAssertNil(d.mcfly.status)

        // Only a dashboard's own conversation goes to its sign-in.
        let other = McFlyChat()
        other.attach(to: signedIn())
        XCTAssertNil(other.onSignInRequired)
    }

    func testAskComesBackAsSoonAsTheAnswerIsInNotWhenTheStatusIs() async throws {
        let server = try await AIStubServer.start([
            "POST /api/mcfly/chat": .events([("tool", #"{"label":"Looking at your sleep"}"#), ("text", #"{"text":"You slept well."}"#), ("done", "{}")]),
            "GET /api/mcfly": .json(200, sharedStatus, delay: 2.5),
        ])
        use(server)
        let chat = McFlyChat()
        chat.send("How did I sleep?")
        // The status read takes 2.5 seconds here; Ask, New chat and the suggestions don't wait for it.
        await expect("Stop stays up only while the answer streams", within: 1.5) { !chat.streaming }
        XCTAssertEqual(chat.messages.last?.content, "You slept well.")
        XCTAssertEqual(chat.messages.last?.steps, ["Looking at your sleep"])
        XCTAssertFalse(chat.messages.last?.pending ?? true)
        XCTAssertNil(chat.status, "the status read is still on its way")
        // And it's read: the questions left today follow the answer.
        await expect(within: 5) { chat.status != nil }
        XCTAssertEqual(chat.status?.questionsLeft, 0)
    }

    func testAfterStopTheQuestionsLeftAreReadAgain() async throws {
        // One question left; McFly starts answering, then Stop. The server counted it (words were written).
        let server = try await AIStubServer.start([
            "POST /api/mcfly/chat": .events([("text", #"{"text":"Your sleep was"}"#)], holdOpen: true),
            "GET /api/mcfly": .json(200, sharedStatus),
        ])
        use(server)
        let chat = McFlyChat()
        chat.status = McFlyStatus(configured: true, limit: 30, usedToday: 29, provider: "anthropic", source: "shared", limited: true)
        XCTAssertEqual(McFlyWords.leftLine(try XCTUnwrap(chat.status)), "1 question left today.")
        chat.send("How did I sleep?")
        await expect("the answer is streaming") { chat.messages.last?.content == "Your sleep was" }
        XCTAssertTrue(chat.streaming)
        XCTAssertTrue(server.requests("GET /api/mcfly").isEmpty)
        chat.stop()
        await expect { !chat.streaming }
        XCTAssertNil(chat.messages.last?.error, "what arrived stands as the answer")
        await expect("read again after Stop, as the web's reload() after an abort") { chat.status?.usedToday == 30 }
        XCTAssertEqual(server.requests("GET /api/mcfly").count, 1)
        XCTAssertEqual(McFlyWords.leftLine(try XCTUnwrap(chat.status)), "0 questions left today.")
        XCTAssertEqual(McFlyWords.placeholder(chat.status), "You've reached today's question limit.")
    }

    func testReturnSendsAndPastedLinesStay() {
        XCTAssertTrue(McFlyScreen.returnPressed(old: "How did I sleep?", new: "How did I sleep?\n"))
        XCTAssertTrue(McFlyScreen.returnPressed(old: "How did I sleep?", new: "How did\n I sleep?"), "Return anywhere sends")
        XCTAssertFalse(McFlyScreen.returnPressed(old: "How did I sleep", new: "How did I sleep?"))
        XCTAssertFalse(McFlyScreen.returnPressed(old: "Line one", new: "Line one\nLine two"), "a paste keeps its lines")
        XCTAssertFalse(McFlyScreen.returnPressed(old: "Hi\n", new: "Hi"))
        XCTAssertTrue(McFlyScreen.returnPressed(old: "", new: "\n"))
    }

    // MARK: Answers' Markdown

    func testAnswersReadTheWebsLittleMarkdown() {
        XCTAssertEqual(McFlyAnswer.blocks("Hello\nthere\n\n- one\n* two\n• three\n\n1. first\n2) second\n\n## Sleep\nok\n\n\n"), [
            .paragraph(["Hello", "there"]),
            .bullets(["one", "two", "three"]),
            .numbered(1, ["first", "second"]),
            .paragraph(["Sleep", "ok"]),
        ])
        XCTAssertEqual(McFlyAnswer.blocks("Two things:\n- one\nthen"), [.paragraph(["Two things:"]), .bullets(["one"]), .paragraph(["then"])], "line by line")
        XCTAssertEqual(McFlyAnswer.blocks("1. first\n\n2. second\n- why\n3. third"), [.numbered(1, ["first", "second"]), .bullets(["why"]), .numbered(3, ["third"])],
                       "an empty line doesn't end a list, and one cut in two goes on counting")
        XCTAssertEqual(McFlyAnswer.blocks("  \n "), [])
    }

    func testOnlyBoldIsDrawnNeverALink() {
        let s = McFlyAnswer.inline("Your **resting heart rate** fell. See [this](https://example.com) and *that*.")
        XCTAssertEqual(String(s.characters), "Your resting heart rate fell. See [this](https://example.com) and *that*.")
        let bold = s.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(s[$0.range].characters) }
        XCTAssertEqual(bold, ["resting heart rate"])
        XCTAssertTrue(s.runs.allSatisfy { $0.link == nil }, "an answer's text never becomes a link")
    }
}
