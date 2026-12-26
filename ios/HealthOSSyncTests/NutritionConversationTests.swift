import Network
import UIKit
import XCTest
@testable import HealthOSSync

/// The way to log food (src/pages/NutritionChat.tsx, src/hooks/useVoiceNote.ts): a correction's words, an estimate from
/// asking to saving, what the lines under the composer say, voice notes and links to the page, each against the web's own
/// words and cases. The server's food log (server/foodlog.ts) is the made-up fixture food-log-day.json.
@MainActor
final class NutritionConversationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func web(_ path: String) throws -> String {
        guard let text = try? String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json")))
    }

    private func entry(_ id: String, name: String = "Greek yogurt", portion: String = "1 cup (245 g)", quantity: Double = 1, time: String = "08:10",
                       date: String = "2026-10-23", values: [String: Double] = ["protein_g": 20, "carbs_g": 9]) -> FoodEntry {
        FoodEntry(id: id, date: date, time: time, name: name, portion: portion, quantity: quantity, values: values, method: "estimate", ref: nil,
                  version: 1, origin: "iphone")
    }

    private func day(drafts: [FoodEntry] = [], batch: String? = nil, entries: [FoodEntry] = []) throws -> FoodLogDay {
        let json: [String: Any] = [
            "numbers": "all", "today": "2026-10-24", "date": "2026-10-24", "entries": try entries.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) },
            "drafts": try drafts.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }, "draftBatch": batch as Any? ?? NSNull(),
            "balance": [:], "countedApp": NSNull(),
        ]
        return try JSONDecoder().decode(FoodLogDay.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: A correction

    func testACorrectionIsTheWebsWithinTheServersLimit() {
        // Each expected value is the web's corrected() run on the same words.
        XCTAssertEqual(NutritionChat.corrected("", ""), "")
        XCTAssertEqual(NutritionChat.corrected("pasta", ""), "pasta")
        XCTAssertEqual(NutritionChat.corrected("", "it was half"), "it was half")
        XCTAssertEqual(NutritionChat.corrected("a bowl of pasta.", "it was half"), "a bowl of pasta. Correction: it was half")
        XCTAssertEqual(NutritionChat.corrected("rice and beans . . .  ", "no beans"), "rice and beans. Correction: no beans")
        let long = NutritionChat.corrected(String(repeating: "x", count: 1200), "less oil")
        XCTAssertEqual(long.utf16.count, 1000)
        XCTAssertTrue(long.hasSuffix("xxxxxxxx. Correction: less oil"))
        XCTAssertEqual(NutritionChat.corrected(String(repeating: "y", count: 10), String(repeating: "z", count: 990)), String(repeating: "z", count: 990),
                       "a tail of 1,000 or more is the correction alone")
        let tight = NutritionChat.corrected(String(repeating: "y", count: 10), String(repeating: "z", count: 985))
        XCTAssertEqual(tight.utf16.count, 1000)
        XCTAssertTrue(tight.hasPrefix("y. Correction: z"))
        XCTAssertEqual(NutritionChat.corrected("ppppp", String(repeating: "q", count: 1200)), String(repeating: "q", count: 1000))
        // Counted as the web counts (UTF-16), and never splitting a character.
        let emoji = NutritionChat.prefix(String(repeating: "🍝", count: 600), utf16: 1000)
        XCTAssertEqual(emoji.utf16.count, 1000)
        XCTAssertEqual(NutritionChat.prefix("a🍝", utf16: 2), "a")
        // The words as one line, as the web collapses them.
        XCTAssertEqual(NutritionChat.words("  two eggs\n\n and   toast "), "two eggs and toast")
    }

    // MARK: An estimate, from asking to saving

    private func reads(_ day: @escaping () throws -> FoodLogDay?) -> NutritionReads {
        NutritionReads(day: { _, _ in try day() }, totals: { _, _, _ in nil }, log: { _, _ in nil })
    }

    private func estimate(_ drafts: [FoodEntry], batch: String?, note: String?) throws -> String {
        let json: [String: Any] = ["drafts": try drafts.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }, "batch": batch ?? NSNull(), "note": note ?? NSNull()]
        return String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
    }

    /// Asked, corrected on its own day with its photo, then saved: each request says what the web's says.
    func testAnEstimateIsCheckedAndCorrectedOnItsOwnDay() async throws {
        try await withServer { server in
            let d = Dashboard(), model = FoodDayModel()
            await model.read(d, reads { try self.day() })
            func asked() throws -> [String: Any] {
                let request = try XCTUnwrap(server.requests.last { $0.line.hasPrefix("POST /api/nutrition/estimate") })
                return try XCTUnwrap(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            }
            let jpeg = Data([0xFF, 0xD8, 0xFF, 0x01])
            model.text = "chicken bowl"
            let drafts = [entry("d1", name: "Chicken", portion: "150 g", time: "12:00", date: "2026-10-22"), entry("d2", name: "Rice", portion: "1 cup", time: "12:00", date: "2026-10-22")]
            server.reply(200, try estimate(drafts, batch: "b1", note: "Assumed a tablespoon of oil."))
            await model.estimate("chicken bowl", jpeg, at: FoodMoment(date: "2026-10-22", time: "12:00"), d)
            XCTAssertEqual(model.review?.kept.map(\.name), ["Chicken", "Rice"])
            XCTAssertEqual(model.made?.note, "Assumed a tablespoon of oil.")
            XCTAssertEqual(model.text, "", "what it was made from isn't left to be sent twice")
            XCTAssertNil(model.estimateError)

            // Correcting it, whatever day is viewed by then.
            model.date = "2026-10-24"
            model.change = " no  rice "
            server.reply(200, try estimate([drafts[0]], batch: "b2", note: nil))
            await model.correct(d)
            var body = try asked()
            XCTAssertEqual(body["description"] as? String, "chicken bowl. Correction: no rice")
            XCTAssertEqual([body["date"], body["time"]] as? [String], ["2026-10-22", "12:00"])
            XCTAssertEqual((body["image"] as? [String: String])?["data"], jpeg.base64EncodedString(), "its photo goes again")
            XCTAssertEqual(model.review?.batch, "b2")
            XCTAssertEqual(model.change, "")

            // Reading the day again keeps what's been changed in the review.
            model.review?.binding("d1", \.name).wrappedValue = "Grilled chicken"
            await model.read(d, reads { try self.day(drafts: [drafts[0]], batch: "b2") })
            XCTAssertEqual(model.review?.kept.first?.name, "Grilled chicken")

            // One the server says no more about keeps what was typed, and says why.
            model.reviewed()
            XCTAssertNil(model.review)
            model.text = "a photo of my desk"
            server.reply(200, try estimate([], batch: nil, note: "No food in the photo."))
            await model.estimate("a photo of my desk", nil, at: FoodMoment(date: "2026-10-24", time: "18:40"), d)
            XCTAssertNil(model.review)
            XCTAssertEqual(model.estimateError, "No food in the photo.")
            XCTAssertEqual(model.text, "a photo of my desk")
            let limit = "You've used McFly 30 times today, the daily limit (estimates count too)."
            server.reply(429, #"{"error":"\#(limit)"}"#)
            await model.estimate("soup", nil, at: FoodMoment(date: "2026-10-24", time: "18:41"), d)
            XCTAssertEqual(model.estimateError, limit)

            // An estimate waiting from the web, whose words this page never had, is corrected from its items.
            await model.read(d, reads { try self.day(drafts: drafts, batch: "web") })
            XCTAssertNil(model.made.flatMap { $0.batch == "web" ? $0 : nil })
            model.change = "no rice"
            await model.correct(d)
            body = try asked()
            XCTAssertEqual(body["description"] as? String, "Chicken (150 g); Rice (1 cup). Correction: no rice")
            XCTAssertNil(body["image"])
        }
        XCTAssertEqual(NutritionChat.itemText(entry("a", portion: "")), "Greek yogurt")
    }

    /// An answer about a day that isn't the one shown any more never takes its place.
    func testALateAnswerForAnotherDayIsDropped() async throws {
        let d = Dashboard(), model = FoodDayModel()
        await model.read(d, reads { try self.day(entries: [self.entry("today")]) })
        XCTAssertEqual(model.day.data?.entries.map(\.id), ["today"])
        model.date = "2026-10-20"
        await model.read(d, reads {
            model.date = nil
            return try self.day(entries: [self.entry("late")])
        })
        XCTAssertEqual(model.day.data?.entries.map(\.id), ["today"])
        // A server without it, and one that says no.
        await model.read(d, reads { nil })
        XCTAssertEqual(model.day.error, "This healthOS server is too old for the food log.")
        await model.read(d, reads { throw APIError.server(500, "The log couldn't be read.") })
        XCTAssertEqual(model.day.error, "The log couldn't be read.")
    }

    func testASpokenNoteGoesAfterWhatsTyped() {
        let model = FoodDayModel()
        model.speak("two eggs")
        XCTAssertEqual(model.text, "two eggs")
        XCTAssertEqual(model.focus, "composer")
        model.text += "  \n"
        model.speak("and toast")
        XCTAssertEqual(model.text, "two eggs and toast")
        model.speak(String(repeating: "x", count: 2000))
        XCTAssertEqual(model.text.utf16.count, 1000)
    }

    func testWhatsAddedGoesOnTheDayViewed() {
        let zone = TimeZone(identifier: "America/Chicago")!
        let now = ISO8601DateFormatter().date(from: "2026-10-24T18:05:00Z")!
        XCTAssertEqual(NutritionChat.when(viewing: "2026-10-24", today: "2026-10-24", now: now, zone: zone), FoodMoment(date: "2026-10-24", time: "13:05"))
        XCTAssertEqual(NutritionChat.when(viewing: "2026-10-20", today: "2026-10-24", now: now, zone: zone), FoodMoment(date: "2026-10-20", time: "12:00"))
        XCTAssertNil(AddFood.forDay("2026-10-24", today: "2026-10-24"))
        XCTAssertEqual(AddFood.forDay("2026-10-23", today: "2026-10-24"), "For \(Fmt.day("2026-10-23", "EEEEMMMMd"))")
    }

    func testABarcodesDigitsAreLookedUp() {
        for words in ["3017620422003", "0 12345 67890 5", "0123-4567"] { XCTAssertTrue(NutritionChat.isBarcode(words), words) }
        for words in ["2 eggs", "1234567", "3017620422003 spread", ""] { XCTAssertFalse(NutritionChat.isBarcode(words), words) }
    }

    // MARK: Under the composer

    func testTheHintSaysWhoReadsAnEstimate() throws {
        let typed = "McFly works out the amounts, and nothing is saved until you check it. A few words about oil, sauces or portion size help most."
        func can(_ provider: String?, _ source: String?, voice: Bool?) -> FoodLog.Can { FoodLog.Can(estimate: true, estimateProvider: provider, estimateSource: source, voice: voice) }
        XCTAssertNil(NutritionChat.hint(can: nil, mode: .all))
        XCTAssertNil(NutritionChat.hint(can: FoodLog.Can(estimate: false), mode: .all), "it can't estimate here")
        XCTAssertEqual(NutritionChat.hint(can: can("anthropic", "shared", voice: false), mode: .all),
                       "\(typed) Your words and photos go to Anthropic for that, and healthOS doesn't keep them. Each one counts as a McFly question.")
        XCTAssertEqual(NutritionChat.hint(can: can("openai", "own", voice: true), mode: .noEnergy),
                       "\(typed) Your words and photos go to OpenAI for that, and healthOS doesn't keep them. It uses your own OpenAI key.", "OpenAI is named already")
        XCTAssertEqual(NutritionChat.hint(can: can("gemini", "own", voice: true), mode: .none),
                       "McFly makes a list of what it was, and nothing is saved until you check it. Your words and photos go to Google for that, and healthOS doesn't keep them. It uses your own Gemini key. OpenAI writes down what you say first.")
        XCTAssertTrue(NutritionChat.hint(can: can(nil, nil, voice: nil), mode: .all)?.contains("go to Anthropic for that") == true, "an older server had only Claude")
        XCTAssertEqual(NutritionChat.company("mistral"), "mistral", "a provider this build doesn't know is never called another's name")

        // What an OpenAI key would add, only where a person can bring one.
        let key = "[Add your OpenAI key](healthos://profile?connect=openai) "
        XCTAssertEqual(NutritionChat.keyLine(can: FoodLog.Can(estimate: false), byok: true), key + "and McFly can work out the amounts from your words, your voice or a photo.")
        XCTAssertEqual(NutritionChat.keyLine(can: can("anthropic", "shared", voice: false), byok: true), key + "to say it out loud instead.")
        XCTAssertNil(NutritionChat.keyLine(can: can("openai", "own", voice: true), byok: true), "nothing missing")
        XCTAssertNil(NutritionChat.keyLine(can: FoodLog.Can(estimate: false), byok: false), "no key can be stored here")
        XCTAssertNil(NutritionChat.keyLine(can: FoodLog.Can(estimate: false), byok: nil), "not known yet")

        let chat = try web("src/pages/NutritionChat.tsx").replacing(/\s+/, with: " ")
        for words in ["works out the amounts", "makes a list of what it was", "nothing is saved until you check it", "A few words about oil, sauces or portion size help most.",
                      "healthOS doesn't keep them", "Each one counts as a McFly question.", "OpenAI writes down what you say first.", "Add your OpenAI key", "to say it out loud instead.",
                      "and McFly can work out the amounts from your words, your voice or a photo.", "anthropic: 'Anthropic', openai: 'OpenAI', gemini: 'Google'",
                      "anthropic: 'Claude', openai: 'OpenAI', gemini: 'Gemini'"] {
            XCTAssertTrue(chat.contains(words), words)
        }
    }

    // MARK: Reviewing an estimate

    private final class Writes {
        var changes: [(String, [String: Any])] = []
        var saved: [(String, [String])] = []
        var discarded: [String] = []
        var fail: Error?

        @MainActor var api: EstimateReview.Writes {
            EstimateReview.Writes(change: { e, body in
                if let fail = self.fail { throw fail }
                self.changes.append((e.id, body))
            }, save: { batch, ids in
                self.saved.append((batch, ids))
                return ids.map { FoodEntry(id: $0, date: "2026-10-24", time: "12:00", name: "x", portion: "", quantity: 1, values: [:], method: "estimate", ref: nil, version: 1, origin: "iphone") }
            }, discard: { self.discarded.append($0) })
        }
    }

    func testAReviewSendsOnlyWhatChangedThenSavesWhatsKept() async throws {
        let drafts = [entry("d1", name: "Chicken", portion: "150 g", quantity: 1, time: "12:30", values: ["energy_kcal": 250, "protein_g": 46]),
                      entry("d2", name: "Rice", portion: "1 cup", quantity: 1, time: "12:30", values: ["energy_kcal": 205, "carbs_g": 45]),
                      entry("d3", name: "Avocado", portion: "half", quantity: 1, time: "12:30", values: ["energy_kcal": 120])]
        let review = EstimateReview(drafts: drafts, batch: "b1")
        XCTAssertEqual(review.saveTitle, "Save 3 items")
        XCTAssertEqual(review.time, "12:30")
        review.binding("d1", \.name).wrappedValue = "  Grilled chicken "
        review.binding("d2", \.quantity).wrappedValue = "1,5"
        review.leaveOut("d3")
        XCTAssertEqual(review.saveTitle, "Save 2 items")
        XCTAssertEqual(review.line(review.kept[1], mode: .all, units: .metric).replacing("\u{a0}", with: " "), "308 kcal, 68 g carbs", "at the quantity typed")
        XCTAssertEqual(review.line(review.kept[1], mode: .none, units: .metric), "")
        XCTAssertEqual(review.altogether(mode: .all, units: .metric).replacing("\u{a0}", with: " "), "558 kcal, 46 g protein, 68 g carbs")
        review.time = "13:05"

        let writes = Writes()
        let n = await review.save(writes.api)
        XCTAssertEqual(n, 2)
        XCTAssertEqual(writes.changes.map(\.0), ["d1", "d2"])
        XCTAssertEqual(writes.changes[0].1["name"] as? String, "Grilled chicken")
        XCTAssertEqual(writes.changes[0].1["time"] as? String, "13:05")
        XCTAssertNil(writes.changes[0].1["quantity"])
        XCTAssertEqual(writes.changes[1].1["quantity"] as? Double, 1.5)
        XCTAssertNil(writes.changes[1].1["name"])
        XCTAssertEqual(writes.saved.first?.0, "b1")
        XCTAssertEqual(writes.saved.first?.1, ["d1", "d2"], "what's left out isn't named, so the server discards it")
        XCTAssertFalse(review.busy)

        // The server's own words for what it would refuse, before anything is sent.
        let bad = EstimateReview(drafts: drafts, batch: "b1")
        bad.binding("d1", \.name).wrappedValue = " "
        let refused = Writes()
        let unnamed = await bad.save(refused.api)
        XCTAssertNil(unnamed)
        XCTAssertEqual(bad.error, "Give it a name.")
        XCTAssertTrue(refused.saved.isEmpty)
        bad.binding("d1", \.name).wrappedValue = "Chicken"
        bad.binding("d1", \.quantity).wrappedValue = "60"
        let tooMany = await bad.save(refused.api)
        XCTAssertNil(tooMany)
        XCTAssertEqual(bad.error, "Choose an amount above 0 and up to 50.")
        XCTAssertTrue(try web("server/foodlog.ts").contains("Choose an amount above 0 and up to ${MAX_QUANTITY}."))

        // A refusal from the server shows as it is.
        let failing = Writes()
        failing.fail = APIError.server(409, "Turn on Nutrition to log food.")
        let third = EstimateReview(drafts: drafts, batch: "b1")
        third.time = "14:00"
        let refusedByServer = await third.save(failing.api)
        XCTAssertNil(refusedByServer)
        XCTAssertEqual(third.error, "Turn on Nutrition to log food.")

        let discarding = Writes()
        let gone = await EstimateReview(drafts: drafts, batch: "b9").discard(discarding.api)
        XCTAssertTrue(gone)
        XCTAssertEqual(discarding.discarded, ["b9"])
        XCTAssertEqual(EstimateReview(drafts: [drafts[0]], batch: "b").saveTitle, "Save it")
        XCTAssertEqual(EstimateReview(drafts: [drafts[0]], batch: "b").altogether(mode: .all, units: .metric), "", "one item needs no total")
    }

    // MARK: Voice notes

    private final class FakeRecorder: VoiceRecording {
        var problem: VoiceProblem?
        var audio: Data? = Data(repeating: 1, count: 2_000)
        var started = 0
        var stopped = 0
        var cancelled = 0
        /// Holds start() until let go, like a permission question.
        var gate: CheckedContinuation<Void, Never>?
        var waits = false

        func start() async throws {
            started += 1
            if waits { await withCheckedContinuation { gate = $0 } }
            if let problem { throw problem }
        }
        func stop() -> Data? {
            stopped += 1
            return audio
        }
        func cancel() { cancelled += 1 }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    private func settle(_ voice: VoiceNote) async {
        for _ in 0..<200 where voice.state == .transcribing { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func testAVoiceNoteIsWrittenDownIntoTheComposer() async {
        let recorder = FakeRecorder()
        let clock = Clock()
        var sent: [Data] = []
        let voice = VoiceNote(recorder: recorder, transcribe: { sent.append($0); return "  two eggs and toast " }, now: { clock.now })
        var words: [String] = []
        voice.onText = { words.append($0) }
        XCTAssertEqual(voice.label, "Hold to talk")

        await voice.start(.press)
        XCTAssertEqual(voice.state, .recording)
        clock.now = clock.now.addingTimeInterval(65)
        voice.release()
        XCTAssertEqual(voice.state, .transcribing)
        XCTAssertEqual(voice.label, "Writing it down")
        await settle(voice)
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(words, ["two eggs and toast"], "the words fill the composer, trimmed; nothing is sent on its own")
        XCTAssertEqual(sent, [recorder.audio!])
        XCTAssertNil(voice.error)

        // VoiceOver or a keyboard: activate to start, again to stop.
        await voice.start(.toggle)
        XCTAssertTrue(voice.label.hasPrefix("Press to stop, 0:0"), voice.label)
        clock.now = clock.now.addingTimeInterval(3)
        voice.toggle()
        await settle(voice)
        XCTAssertEqual(words.count, 2)
    }

    func testAVoiceNoteThatCantBeUsedSaysWhy() async throws {
        let recorder = FakeRecorder()
        let clock = Clock()
        var reply: () throws -> String = { "" }
        let voice = VoiceNote(recorder: recorder, transcribe: { _ in try reply() }, now: { clock.now })

        // A tap, not a note.
        await voice.start(.press)
        clock.now = clock.now.addingTimeInterval(0.3)
        voice.release()
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(voice.error, "Hold the button while you talk, then let go.")
        await voice.start(.toggle)
        clock.now = clock.now.addingTimeInterval(0.2)
        voice.toggle()
        XCTAssertEqual(voice.error, "That was too short to hear anything. Try again.")

        // Over the server's 4 MB.
        recorder.audio = Data(count: VoiceNote.maxBytes + 1)
        await voice.start(.press)
        clock.now = clock.now.addingTimeInterval(30)
        voice.release()
        XCTAssertEqual(voice.error, "That recording is too long. Keep voice notes to about a minute.")
        recorder.audio = Data(repeating: 1, count: 100)

        // Silence, and the server's own words.
        await voice.start(.press)
        clock.now = clock.now.addingTimeInterval(2)
        voice.release()
        await settle(voice)
        XCTAssertEqual(voice.error, "No words came through. Try again a little closer to the microphone.")
        reply = { throw APIError.misconfigured("Voice notes need an OpenAI key. Connect one in your Profile.") }
        await voice.start(.press)
        clock.now = clock.now.addingTimeInterval(2)
        voice.release()
        await settle(voice)
        XCTAssertEqual(voice.error, "Voice notes need an OpenAI key. Connect one in your Profile.")

        // The microphone.
        recorder.problem = .blocked
        await voice.start(.press)
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(voice.error, "The microphone is blocked for healthOS. Allow it in Settings, or type instead.")
        recorder.problem = nil

        // Let go while the microphone was still being asked for: nothing is recorded.
        recorder.waits = true
        let starting = Task { await voice.start(.press) }
        while recorder.gate == nil { await Task.yield() }
        XCTAssertEqual(voice.state, .starting)
        XCTAssertEqual(voice.label, "Starting")
        voice.release()
        recorder.gate?.resume()
        await starting.value
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(recorder.cancelled, 1)
        XCTAssertEqual(voice.error, "Hold the button while you talk, then let go.")
        recorder.waits = false

        // Leaving the page mid-recording throws it away.
        await voice.start(.press)
        voice.cancel()
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(recorder.cancelled, 2)

        // A touch taken away at once (the permission question, a scroll), before the start has even begun: the press
        // is already starting, so the release is heard and nothing records. (After leaving the page, the button is
        // ready again for the next note.)
        voice.press()
        XCTAssertEqual(voice.state, .starting)
        voice.release()
        for _ in 0..<200 where voice.state != .idle { await Task.yield() }
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(recorder.cancelled, 3)
        XCTAssertEqual(voice.error, "Hold the button while you talk, then let go.")

        let hook = try web("src/hooks/useVoiceNote.ts")
        for words in ["Hold the button while you talk, then let go.", "That was too short to hear anything. Try again.",
                      "That recording is too long. Keep voice notes to about a minute.", "No words came through. Try again a little closer to the microphone.",
                      "No microphone was found. Type what you had instead.", "The microphone is in use by another app. Try again, or type instead.",
                      "The microphone couldn't start. Type what you had instead.", "Couldn't reach healthOS. Check your connection and try again.",
                      "That recording couldn't be transcribed. Try again, or type it instead.", "MAX_MS = 60_000", "MIN_MS = 500", "MAX_BYTES = 4 * 1024 * 1024"] {
            XCTAssertTrue(hook.contains(words), words)
        }
        XCTAssertEqual(VoiceProblem.noMicrophone.message, "No microphone was found. Type what you had instead.")
        XCTAssertEqual(VoiceWords.unreachable, "Couldn't reach healthOS. Check your connection and try again.")
    }

    /// A transcription that comes back after its note was given up on (the page left and come back to, or the app
    /// sent to the background) and a new note started: it's dropped, and the new recording goes on and stops as usual.
    func testWordsForANoteGivenUpOnNeverTouchTheNextOne() async {
        let recorder = FakeRecorder()
        let clock = Clock()
        var answers: [CheckedContinuation<String, Never>] = []
        var sent = 0
        let voice = VoiceNote(recorder: recorder, transcribe: { _ in
            sent += 1
            return await withCheckedContinuation { answers.append($0) }
        }, now: { clock.now })
        var words: [String] = []
        voice.onText = { words.append($0) }

        await voice.start(.press)
        clock.now = clock.now.addingTimeInterval(3)
        voice.release()
        XCTAssertEqual(voice.state, .transcribing)
        while answers.isEmpty { await Task.yield() }

        // Away and back while it's written down, then a new note.
        voice.cancel()
        XCTAssertEqual(voice.state, .idle)
        await voice.start(.press)
        XCTAssertEqual(voice.state, .recording)

        // The first note's words arrive: nothing of them is used, and the recording isn't ended.
        answers[0].resume(returning: "the first note")
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(voice.state, .recording, "the new recording goes on")
        XCTAssertEqual(words, [])
        XCTAssertNil(voice.error)

        // Let go: the microphone stops (no stop is skipped), and the second note is written down.
        clock.now = clock.now.addingTimeInterval(2)
        voice.release()
        XCTAssertEqual(recorder.stopped, 2)
        XCTAssertEqual(voice.state, .transcribing)
        while answers.count < 2 { await Task.yield() }
        answers[1].resume(returning: "the second note")
        await settle(voice)
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(words, ["the second note"])
        XCTAssertEqual(sent, 2)
        XCTAssertEqual(recorder.cancelled, 0, "neither recording was cancelled: the first had already stopped")
    }

    /// The microphone's permission question makes the app inactive for a moment: a note started from VoiceOver waits
    /// for the answer and records. Given up on meanwhile, it stops its own recording when the answer comes, and no
    /// second start runs over it.
    func testANoteWaitingForTheMicrophoneEndsOnlyItself() async {
        let recorder = FakeRecorder()
        let clock = Clock()
        let voice = VoiceNote(recorder: recorder, transcribe: { _ in "words" }, now: { clock.now })

        recorder.waits = true
        let first = Task { await voice.start(.toggle) }
        while recorder.gate == nil { await Task.yield() }
        XCTAssertEqual(voice.state, .starting)
        recorder.gate?.resume()
        recorder.gate = nil
        await first.value
        XCTAssertEqual(voice.state, .recording, "Allow: it records")
        clock.now = clock.now.addingTimeInterval(2)
        voice.toggle()
        await settle(voice)
        XCTAssertEqual(voice.state, .idle)
        XCTAssertNil(voice.error)

        // Given up on (the background) while the question is up.
        let second = Task { await voice.start(.toggle) }
        while recorder.gate == nil { await Task.yield() }
        voice.cancel()
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(recorder.cancelled, 1)
        // Pressed again while that start still waits: nothing starts over it.
        voice.toggle()
        XCTAssertEqual(voice.state, .idle)
        XCTAssertEqual(recorder.started, 2)
        recorder.gate?.resume()
        await second.value
        XCTAssertEqual(voice.state, .idle, "the answer came for a note given up on")
        XCTAssertEqual(recorder.cancelled, 2, "it stopped its own recording")
        XCTAssertNil(voice.error, "and said nothing: the person had left")

        // The next note works as usual.
        recorder.waits = false
        await voice.start(.toggle)
        XCTAssertEqual(voice.state, .recording)
    }

    func testATranscriptionsRefusalSaysWhy() {
        // An older server without POST /ai/transcribe answers its catch-all; one that can't be reached, nothing.
        XCTAssertEqual(VoiceWords.error(APIError.server(404, "Not found")).localizedDescription, VoiceWords.notTranscribed)
        XCTAssertEqual(VoiceWords.error(APIError.server(404, "")).localizedDescription, VoiceWords.notTranscribed)
        XCTAssertEqual(VoiceWords.error(APIError.network("Can't reach localhost. Could not connect to the server.")).localizedDescription, VoiceWords.unreachable)
        // The server's own words otherwise (server/ai/routes.ts), as the web shows them.
        let limit = "You've used today's 20 voice notes on healthOS's shared key. Type what you had instead."
        XCTAssertEqual(VoiceWords.error(APIClient.error(status: 429, message: limit, path: "/ai/transcribe")).foodMessage, limit)
        let noKey = "Voice notes need an OpenAI key. Connect one in your Profile."
        XCTAssertEqual(VoiceWords.error(APIClient.error(status: 503, message: noKey, path: "/ai/transcribe")).foodMessage, noKey)
        // Signing in again and a cancellation stay what they are.
        guard case .signInRequired? = VoiceWords.error(APIError.signInRequired) as? APIError else { return XCTFail("a 401 drops to sign-in") }
        XCTAssertTrue(APIClient.isCancellation(VoiceWords.error(CancellationError())))
    }

    func testARecordingLeftBehindIsDeleted() throws {
        let leftover = FileManager.default.temporaryDirectory.appendingPathComponent("healthos-voice-test.m4a")
        try Data([1, 2, 3]).write(to: leftover)
        MicrophoneRecorder.removeLeftovers()
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
    }

    func testAMealPhotoIsSentSmall() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 2560, height: 1920), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { ctx in UIColor.orange.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 2560, height: 1920)) }
        let attached = try XCTUnwrap(AttachedPhoto(data: try XCTUnwrap(photo.pngData())))
        XCTAssertEqual(attached.preview.size.width * attached.preview.scale, 1280, "a meal photo is sent at 1,280 px on its long edge")
        XCTAssertEqual(Array(attached.jpeg.prefix(3)), [0xFF, 0xD8, 0xFF], "as a JPEG")
    }

    // MARK: The page

    func testTheTabsAreTheWebs() throws {
        XCTAssertEqual(NutritionTab.pageTabs.map(\.label), ["Log", "Over time"])
        // The names of the views there used to be: old links, and Profile's card places, still open the right tab.
        for old in ["trends", "macros", "hydration", "overview"] { XCTAssertEqual(NutritionTab.of(old), .trends, old) }
        for other in [nil, "today", "log", "soon"] { XCTAssertEqual(NutritionTab.of(other), .today) }
        let page = try web("src/pages/Nutrition.tsx")
        XCTAssertTrue(page.contains("Over time"))
        for id in ["macros", "hydration", "overview"] { XCTAssertTrue(page.contains(id), id) }
    }

    /// What's typed, spoken and photographed lives only in the page (memory only, as privacy.html promises), and the page
    /// is made anew for another person or another server: its key names both. Signed out, PhaseGate shows sign-in instead
    /// of the page, so nothing of it stays.
    func testTheConversationIsOnePersonsOnOneServer() throws {
        let one = URL(string: "http://localhost:8807"), other = URL(string: "http://192.168.1.20:8787")
        XCTAssertEqual(NutritionScreen.identity(server: one, user: "u1"), NutritionScreen.identity(server: one, user: "u1"))
        XCTAssertNotEqual(NutritionScreen.identity(server: one, user: "u1"), NutritionScreen.identity(server: one, user: "u2"), "another person")
        XCTAssertNotEqual(NutritionScreen.identity(server: one, user: "u1"), NutritionScreen.identity(server: other, user: "u1"), "another server")
        XCTAssertNotEqual(NutritionScreen.identity(server: one, user: nil), NutritionScreen.identity(server: one, user: "u1"))
        // Nothing typed, spoken or photographed is ever written or logged: none of the ways to keep or
        // log something appears in the code that holds them.
        for file in ["Nutrition/NutritionChatModel.swift", "Nutrition/FoodDayModel.swift", "Nutrition/FoodDayView.swift", "Nutrition/FoodComposer.swift", "Nutrition/FoodEntrySheet.swift",
                     "Nutrition/EstimateReview.swift", "Nutrition/MealPhoto.swift", "Dashboard/NutritionScreen.swift"] {
            let code = try String(contentsOf: Self.root.appendingPathComponent("ios/HealthOSSync/\(file)"), encoding: .utf8)
            for writer in ["UserDefaults.", "FileManager.", ".write(to:", "SecItem", "URLCache", "SummaryCache.", "print(", "Logger(", "os_log", "NSLog", "@AppStorage", "@SceneStorage"] {
                XCTAssertFalse(code.contains(writer), "\(file): \(writer)")
            }
        }
    }

    // MARK: Links to the page

    func testALinkIsAppliedOnce() throws {
        var link = NutritionLink()
        let trends = RouteRequest(route: AppRoute(.nutrition, query: ["tab": "trends"]), id: 4)
        let first = link.take(trends)
        XCTAssertEqual(first?.tab, .trends)
        XCTAssertEqual(first?.compose, false)
        XCTAssertNil(link.take(trends), "coming back to the page doesn't open Over time again")
        XCTAssertNil(link.take(nil))
        // Home's food row: the Log, with its composer, once.
        let log = RouteRequest(route: AppRoute(.nutrition, query: ["compose": "1", "tab": "trends"]), id: 5)
        let asked = link.take(log)
        XCTAssertEqual(asked?.tab, .today)
        XCTAssertEqual(asked?.compose, true)
        XCTAssertNil(link.take(log))
        // The same link opened again is a new request, and works again.
        XCTAssertEqual(link.take(RouteRequest(route: trends.route, id: 6))?.tab, .trends)
        XCTAssertEqual(link.take(RouteRequest(route: AppRoute(.nutrition, query: [:]), id: 7))?.tab, .today)
        XCTAssertTrue(try web("src/pages/Nutrition.tsx").contains("compose"))
    }

    // MARK: Older servers, against a server on this simulator

    private func withServer(_ body: (LoopbackServer) async throws -> Void) async throws {
        let server = try await LoopbackServer.start()
        defer { server.stop() }
        try await atServer(server.url.absoluteString) { try await body(server) }
    }

    /// The app's server set to `address` while `body` runs, then put back as it was (the tests run inside the app).
    private func atServer(_ address: String, _ body: () async throws -> Void) async throws {
        let saved = UserDefaults.standard.string(forKey: "serverURL")
        Config.serverText = address
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
        }
        try await body()
    }

    /// POST /nutrition/log/day is new on this branch. A server older than it answers its catch-all (server/app.ts),
    /// and the page says so; the route's own refusals aren't that.
    func testOneDayOnAnOlderServerIsNilAndOnThisOneReads() async throws {
        XCTAssertTrue(try web("server/app.ts").contains("app.use('/api', (_req, res) => void res.status(404).json({ error: 'Not found' }));"))
        try await withServer { server in
            let client = APIClient(base: server.url)
            server.reply(404, #"{"error":"Not found"}"#)
            let older = try await client.foodLogDay(date: "2026-10-20")
            XCTAssertNil(older, "an older server")
            let asked = try XCTUnwrap(server.requests.last)
            XCTAssertEqual(asked.line, "POST /api/nutrition/log/day HTTP/1.1")
            XCTAssertEqual(try JSONSerialization.jsonObject(with: asked.body) as? [String: String], ["date": "2026-10-20"], "the date in the body, never the address")
            XCTAssertEqual(asked.headers["x-healthos"], "1")
            server.reply(404, "")
            let oldest = try await client.foodLogDay(date: nil)
            XCTAssertNil(oldest, "older still: a 404 with no JSON")

            server.reply(404, #"{"error":"No such entry"}"#)
            do {
                _ = try await client.foodLogDay(date: nil)
                XCTFail("a route's own 404 isn't an older server")
            } catch {
                XCTAssertEqual((error as? APIError)?.routeMissing, false)
            }
            server.reply(409, #"{"error":"Turn on Nutrition to log food."}"#)
            do {
                _ = try await client.foodLogDay(date: nil)
                XCTFail("Nutrition off elsewhere is said, not hidden")
            } catch {
                XCTAssertEqual(error.foodMessage, "Turn on Nutrition to log food.")
            }

            server.reply(200, String(decoding: try fixture("food-log-day"), as: UTF8.self))
            let day = try await client.foodLogDay(date: nil)
            XCTAssertEqual(day?.date, "2026-10-23")
            XCTAssertEqual(day?.entries.map(\.id), ["e1", "e2"])
            XCTAssertEqual(try JSONSerialization.jsonObject(with: try XCTUnwrap(server.requests.last).body) as? [String: String], [:], "today: no date")
        }
    }

    /// A voice note's words through the dashboard, as the page asks for them: the recording sent as it is, and each
    /// refusal in the words the person sees.
    func testATranscriptionThroughTheDashboard() async throws {
        try await withServer { server in
            let d = Dashboard()
            let audio = Data([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70] + Array(repeating: 7, count: 64))
            server.reply(200, #"{"text":"two eggs and toast"}"#)
            let words = try await d.transcribe(audio)
            XCTAssertEqual(words, "two eggs and toast")
            let asked = try XCTUnwrap(server.requests.last)
            XCTAssertEqual(asked.line, "POST /api/ai/transcribe HTTP/1.1")
            XCTAssertEqual(asked.headers["content-type"], "audio/mp4")
            XCTAssertEqual(asked.body, audio, "the recording as it is, sent once")
            XCTAssertEqual(server.requests.count, 1)

            server.reply(404, #"{"error":"Not found"}"#)
            await assertRefused(VoiceWords.notTranscribed) { try await d.transcribe(audio) }
            let limit = "You've used today's 20 voice notes on healthOS's shared key. Type what you had instead."
            server.reply(429, #"{"error":"\#(limit)"}"#)
            await assertRefused(limit) { try await d.transcribe(audio) }
            server.reply(200, #"{"nothing":true}"#)
            await assertRefused(VoiceWords.notTranscribed) { try await d.transcribe(audio) }
        }
        // Nothing listening (the server stopped): the web's words for that.
        try await atServer("http://127.0.0.1:9") {
            await assertRefused(VoiceWords.unreachable) { try await Dashboard().transcribe(Data([1])) }
        }
    }

    private func assertRefused(_ words: String, file: StaticString = #filePath, line: UInt = #line, _ call: () async throws -> String) async {
        do {
            _ = try await call()
            XCTFail("expected: \(words)", file: file, line: line)
        } catch {
            XCTAssertEqual(error.foodMessage, words, file: file, line: line)
        }
    }
}

/// A web server on this simulator's loopback for a test: each request gets the reply set last, and what was asked is
/// kept. Nothing leaves the simulator.
final class LoopbackServer: @unchecked Sendable {
    struct Request {
        let line: String
        let headers: [String: String]
        let body: Data
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "loopback-server")
    private let lock = NSLock()
    private var answer = (status: 200, body: "{}")
    private var asked: [Request] = []
    let url: URL

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        url = URL(string: "http://127.0.0.1:\(port)")!
    }

    static func start() async throws -> LoopbackServer {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        let queue = DispatchQueue(label: "loopback-listener")
        let port: UInt16 = try await withCheckedThrowingContinuation { done in
            var resumed = false
            listener.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    done.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    resumed = true
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { $0.cancel() }
            listener.start(queue: queue)
        }
        let server = LoopbackServer(listener: listener, port: port)
        listener.newConnectionHandler = { [server] connection in server.serve(connection) }
        return server
    }

    func reply(_ status: Int, _ body: String) {
        lock.withLock { answer = (status, body) }
    }

    var requests: [Request] { lock.withLock { asked } }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ sofar: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, done, error in
            var got = sofar
            if let data { got.append(data) }
            if let request = Self.parse(got) {
                let (status, body) = lock.withLock { () -> (Int, String) in
                    asked.append(request)
                    return (answer.status, answer.body)
                }
                let bytes = Data(body.utf8)
                let head = "HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))\r\nContent-Type: application/json\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
            } else if done || error != nil {
                connection.cancel()
            } else {
                read(connection, got)
            }
        }
    }

    /// A whole request (its head, and as much body as its Content-Length says), or nil while more is to come.
    private static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        return Request(line: lines.first ?? "", headers: headers, body: Data(body.prefix(length)))
    }
}
