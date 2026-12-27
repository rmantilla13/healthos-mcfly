import XCTest
@testable import HealthOSSync

/// The welcome (Onboarding/): its rules against the web's own (src/pages/onboardingFlow.ts, through
/// test/onboarding-ui.test.ts and a fixture made by running that file), the page's moves (Onboarding.tsx go() and
/// skip(): what each step and each tab saves, the age it stops for, a refusal), and its words against the web's file.
@MainActor
final class OnboardingTests: XCTestCase {
    // MARK: Helpers

    /// A file of the web app, next to the iPhone app in the repository.
    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }

    private func fixture(_ name: String, _ ext: String = "json") throws -> Data {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: ext)
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).\(ext)")
        return try Data(contentsOf: url)
    }

    private func settings(_ json: String) throws -> ServerStatus.Settings? {
        try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"settings":\#(json)}"#.utf8)).settings
    }

    private func answers(_ perspective: Perspective = .portrait, gender: Gender? = nil, figure: FigureVariant? = nil, age: String = "", peer: Bool = false) -> OnboardingAnswers {
        OnboardingAnswers(perspective: perspective, gender: gender, figure: figure, age: age, peer: peer)
    }

    /// A body as JSON with sorted keys, as PUT /api/settings sends it (nulls included).
    private func json(_ body: [String: Any]) throws -> String {
        String(decoding: try APIClient.settingsBody(body), as: UTF8.self)
    }

    private func step(_ n: Any?) -> OnboardingStep? { (n as? Int).flatMap(OnboardingStep.init(rawValue:)) }

    private func mode(_ s: Any?) -> OnboardingMode { (s as? String) == "edit" ? .edit : .new }

    private func answers(fromWeb a: [String: Any]) -> OnboardingAnswers {
        OnboardingAnswers(perspective: Perspective(rawValue: a["perspective"] as? String ?? "") ?? .portrait,
                          gender: (a["gender"] as? String).flatMap(Gender.init(rawValue:)),
                          figure: (a["figure"] as? String).flatMap(FigureVariant.init(rawValue:)),
                          age: a["age"] as? String ?? "", peer: a["peer"] as? Bool ?? false)
    }

    // MARK: test/onboarding-ui.test.ts, assertion for assertion

    func testANewAccountResumesAtItsStepAndEditingStartsAtTheFirst() {
        XCTAssertEqual(OnboardingFlow.startStep(onboarding: 2, mode: .new), .about)
        XCTAssertEqual(OnboardingFlow.startStep(onboarding: 3, mode: .new), .community)
        XCTAssertEqual(OnboardingFlow.startStep(onboarding: nil, mode: .new), .perspective)
        XCTAssertEqual(OnboardingFlow.startStep(onboarding: 3, mode: .edit), .perspective)
    }

    func testTheStepsStartFromTheSettingsAsTheyAre() throws {
        let a = OnboardingFlow.answers(from: try settings(#"{"perspective":"stats","gender":"nonbinary","figure":"woman","age":33,"peerComparison":true}"#))
        XCTAssertEqual(a, answers(.stats, gender: .nonbinary, figure: .woman, age: "33", peer: true))
        // An older server without the fields: the defaults.
        XCTAssertEqual(OnboardingFlow.answers(from: try settings("{}")), answers())
        XCTAssertEqual(OnboardingFlow.answers(from: nil), answers())
    }

    func testAnAgeIsAWholeNumberOfYearsFrom1To120() {
        XCTAssertEqual(OnboardingFlow.parseAge("33"), 33)
        XCTAssertEqual(OnboardingFlow.parseAge(" 7 "), 7)
        for bad in ["", "0", "121", "33.5", "3x", "-4", "1000"] { XCTAssertNil(OnboardingFlow.parseAge(bad), bad) }
        // JavaScript's \d is ASCII only: other digits aren't an age there either.
        XCTAssertNil(OnboardingFlow.parseAge("٣٣"))
        XCTAssertFalse(OnboardingFlow.canJoinPeers(17))
        XCTAssertTrue(OnboardingFlow.canJoinPeers(18))
        XCTAssertFalse(OnboardingFlow.canJoinPeers(nil))
    }

    func testEachStepSavesItsOwnAnswersAndForANewAccountTheNextStep() throws {
        XCTAssertEqual(try json(OnboardingFlow.stepSave(.perspective, answers(.digital), mode: .new, to: .about)), #"{"onboarding":2,"perspective":"digital"}"#)
        XCTAssertEqual(try json(OnboardingFlow.stepSave(.about, answers(gender: .woman, figure: .man, age: "40"), mode: .new, to: .community)),
                       #"{"age":40,"figure":null,"gender":"woman","onboarding":3}"#)
        XCTAssertEqual(try json(OnboardingFlow.stepSave(.about, answers(gender: .unsaid, figure: .woman, age: "40"), mode: .new, to: .community)),
                       #"{"age":40,"figure":"woman","gender":"unsaid","onboarding":3}"#)
        // No gender chosen: neither it nor the figure is sent. An unreadable age is never sent as null (which deletes).
        XCTAssertEqual(try json(OnboardingFlow.stepSave(.about, answers(figure: .woman, age: "x"), mode: .new, to: .community)), #"{"onboarding":3}"#)
        XCTAssertEqual(try json(OnboardingFlow.stepSave(.community, answers(age: "40", peer: true), mode: .new, to: nil)),
                       #"{"onboarding":null,"peerComparison":true}"#)
    }

    func testEditingFromProfileNeverTouchesTheOnboardingMarker() {
        for step in OnboardingStep.allCases {
            XCTAssertNil(OnboardingFlow.stepSave(step, answers(age: "40"), mode: .edit, to: nil)["onboarding"], "step \(step.rawValue)")
        }
    }

    func testAStepTabThatJumpsAheadSavesEveryStepItPassesInOneRequest() throws {
        // Step 2 edited, Back to step 1 (nothing saved), then the 03 tab: the gender and age go with step 1's view.
        let a = answers(.digital, gender: .man, age: "40", peer: true)
        XCTAssertEqual(OnboardingFlow.stepsLeft(from: .perspective, to: .community), [.perspective, .about])
        XCTAssertEqual(try json(OnboardingFlow.forwardSave(from: .perspective, a, mode: .edit, to: .community)),
                       #"{"age":40,"figure":null,"gender":"man","perspective":"digital"}"#)
        XCTAssertEqual(try json(OnboardingFlow.forwardSave(from: .perspective, a, mode: .new, to: .community)),
                       #"{"age":40,"figure":null,"gender":"man","onboarding":3,"perspective":"digital"}"#)
        // Continue saves only the step it leaves, and finishing from step 3 only step 3.
        XCTAssertEqual(OnboardingFlow.stepsLeft(from: .perspective, to: .about), [.perspective])
        XCTAssertEqual(try json(OnboardingFlow.forwardSave(from: .perspective, a, mode: .edit, to: .about)), #"{"perspective":"digital"}"#)
        XCTAssertEqual(OnboardingFlow.stepsLeft(from: .community, to: nil), [.community])
        XCTAssertEqual(try json(OnboardingFlow.forwardSave(from: .community, a, mode: .edit, to: nil)), #"{"peerComparison":true}"#)
        // From step 2 to finish: steps 2 and 3, the age before the switch.
        XCTAssertEqual(try json(OnboardingFlow.forwardSave(from: .about, a, mode: .new, to: nil)),
                       #"{"age":40,"figure":null,"gender":"man","onboarding":null,"peerComparison":true}"#)
        XCTAssertTrue(OnboardingFlow.stepsLeft(from: .perspective, to: .community).contains(.about))
        XCTAssertFalse(OnboardingFlow.stepsLeft(from: .perspective, to: .about).contains(.about))
    }

    func testTakingPartIsOnlyEverSentOnWithAnAdultAge() {
        XCTAssertEqual(OnboardingFlow.stepSave(.community, answers(age: "16", peer: true), mode: .new, to: nil)["peerComparison"] as? Bool, false)
        XCTAssertEqual(OnboardingFlow.stepSave(.community, answers(age: "", peer: true), mode: .edit, to: nil)["peerComparison"] as? Bool, false)
        XCTAssertEqual(OnboardingFlow.stepSave(.community, answers(age: "18", peer: false), mode: .edit, to: nil)["peerComparison"] as? Bool, false)
    }

    func testTheDigitalHumanFollowsWomanAndManAndIsChosenForAnyOtherAnswer() {
        XCTAssertEqual(OnboardingFlow.figureOf(gender: .woman, figure: .man), .woman)
        XCTAssertEqual(OnboardingFlow.figureOf(gender: .man, figure: nil), .man)
        XCTAssertEqual(OnboardingFlow.figureOf(gender: .nonbinary, figure: .woman), .woman)
        XCTAssertEqual(OnboardingFlow.figureOf(gender: .unsaid, figure: nil), .man)
        XCTAssertEqual(OnboardingFlow.figureOf(gender: nil, figure: nil), .man)
    }

    // MARK: The web's own answers (Fixtures/onboarding-flow.json, from onboarding-flow.gen.mjs)

    func testThePortGivesTheWebsAnswersForEveryCaseInTheFixture() throws {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("onboarding-flow")) as? [String: Any])
        let all = try XCTUnwrap(root["answers"] as? [[String: Any]]).map(answers(fromWeb:))
        func rows(_ key: String) throws -> [[String: Any]] { try XCTUnwrap(root[key] as? [[String: Any]], key) }

        for row in try rows("startStep") {
            XCTAssertEqual(OnboardingFlow.startStep(onboarding: row["onboarding"] as? Int, mode: mode(row["mode"])).rawValue, row["step"] as? Int, "\(row)")
        }
        for row in try rows("answersFrom") {
            let s = try JSONDecoder().decode(ServerStatus.Settings.self, from: JSONSerialization.data(withJSONObject: row["settings"] as Any))
            XCTAssertEqual(OnboardingFlow.answers(from: s), answers(fromWeb: try XCTUnwrap(row["answers"] as? [String: Any])), "\(row)")
        }
        for row in try rows("parseAge") {
            XCTAssertEqual(OnboardingFlow.parseAge(row["text"] as? String ?? ""), row["age"] as? Int, "\(row)")
        }
        for row in try rows("figureOf") {
            let v = OnboardingFlow.figureOf(gender: (row["gender"] as? String).flatMap(Gender.init(rawValue:)), figure: (row["figure"] as? String).flatMap(FigureVariant.init(rawValue:)))
            XCTAssertEqual(v.rawValue, row["variant"] as? String, "\(row)")
        }
        for row in try rows("stepSave") {
            let a = all[try XCTUnwrap(row["a"] as? Int)]
            let body = OnboardingFlow.stepSave(try XCTUnwrap(step(row["step"])), a, mode: mode(row["mode"]), to: step(row["to"]))
            XCTAssertEqual(try json(body), try json(try XCTUnwrap(row["body"] as? [String: Any])), "\(row)")
        }
        for row in try rows("forwardSave") {
            let a = all[try XCTUnwrap(row["a"] as? Int)]
            let from = try XCTUnwrap(step(row["from"]))
            XCTAssertEqual(OnboardingFlow.stepsLeft(from: from, to: step(row["to"])).map(\.rawValue), row["left"] as? [Int], "\(row)")
            let body = OnboardingFlow.forwardSave(from: from, a, mode: mode(row["mode"]), to: step(row["to"]))
            XCTAssertEqual(try json(body), try json(try XCTUnwrap(row["body"] as? [String: Any])), "\(row)")
        }
    }

    // MARK: The page's moves (Onboarding.tsx go())

    private final class Sent {
        var bodies: [String] = []
        var finishing: [Bool] = []
        var finished = 0
        var refuse: String?
        /// The settings the server answers with (nil: as they were).
        var answer: ServerStatus.Settings?
    }

    private func model(_ mode: OnboardingMode, _ settingsJSON: String) throws -> (OnboardingModel, Sent) {
        let sent = Sent()
        let model = OnboardingModel(mode: mode, settings: try settings(settingsJSON), save: { body, finishing in
            if let refuse = sent.refuse { throw APIError.network(refuse) }
            sent.bodies.append(String(decoding: try APIClient.settingsBody(body), as: UTF8.self))
            sent.finishing.append(finishing)
            return sent.answer
        }, finish: { sent.finished += 1 })
        return (model, sent)
    }

    func testANewAccountResumesAtTheStepItReachedAndEditingHasEveryTabOpen() throws {
        let (resumed, _) = try model(.new, #"{"perspective":"portrait","onboarding":2,"age":40}"#)
        XCTAssertEqual(resumed.step, .about)
        XCTAssertEqual(resumed.furthest, .about)
        XCTAssertEqual(resumed.nextTitle, "Continue")
        let (edit, _) = try model(.edit, #"{"perspective":"stats","onboarding":null,"age":40}"#)
        XCTAssertEqual(edit.step, .perspective)
        XCTAssertEqual(edit.furthest, .community)
        XCTAssertEqual(edit.answers.perspective, .stats)
    }

    func testContinueSavesTheStepItLeavesAndBackSavesNothing() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":1}"#)
        m.answers.perspective = .digital
        await m.next()
        XCTAssertEqual(sent.bodies, [#"{"onboarding":2,"perspective":"digital"}"#])
        XCTAssertEqual(m.step, .about)
        XCTAssertEqual(m.furthest, .about)
        await m.go(.perspective)
        XCTAssertEqual(m.step, .perspective)
        XCTAssertEqual(sent.bodies.count, 1, "Back saves nothing")
        XCTAssertEqual(m.furthest, .about, "a step reached stays open")
    }

    func testAnAgeThatCantBeReadStopsYouOnStep2AndAnEmptyOneDoesnt() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":2}"#)
        m.answers.gender = .woman
        m.setAge("0")
        await m.next()
        XCTAssertEqual(sent.bodies, [], "nothing is sent with an age that can't be read")
        XCTAssertEqual(m.step, .about)
        XCTAssertTrue(m.ageError)
        XCTAssertTrue(m.focusAge, "the age field takes the focus")
        m.setAge("4a2")
        XCTAssertEqual(m.answers.age, "42", "digits only")
        XCTAssertFalse(m.ageError, "a whole number of years clears it")
        m.setAge("999")
        await m.next()
        XCTAssertTrue(m.ageError)
        m.setAge("")
        XCTAssertFalse(m.ageError, "with none saved, an empty one is fine")
        await m.next()
        XCTAssertEqual(sent.bodies, [#"{"figure":null,"gender":"woman","onboarding":3}"#], "an empty age isn't sent")
        XCTAssertEqual(m.step, .community)
    }

    func testASavedAgeThatsEmptiedIsStillAskedFor() async throws {
        let (m, sent) = try model(.edit, #"{"perspective":"portrait","age":40}"#)
        await m.go(.about)
        m.setAge("")
        await m.next()
        XCTAssertTrue(m.ageError)
        XCTAssertEqual(m.step, .about)
        XCTAssertEqual(sent.bodies.count, 1)
        // Saved on the way (the server's answer), so it's asked for from then on.
        let (new, sentNew) = try model(.new, #"{"perspective":"portrait","onboarding":2}"#)
        sentNew.answer = try settings(#"{"perspective":"portrait","onboarding":3,"age":30}"#)
        new.setAge("30")
        await new.next()
        await new.go(.about)
        new.setAge("")
        XCTAssertFalse(new.ageError)
        await new.next()
        XCTAssertTrue(new.ageError)
        XCTAssertEqual(new.step, .about)
    }

    /// Skip sends only the marker, and puts the step's answers back as they're saved.
    func testSkipSavesOnlyTheMarker() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":1}"#)
        m.seeBody(false)
        await m.skip()
        XCTAssertEqual(m.answers.perspective, .portrait)
        XCTAssertEqual(m.step, .about)
        m.answers.gender = .nonbinary
        m.answers.figure = .woman
        m.setAge("0")
        await m.next()
        XCTAssertTrue(m.ageError)
        await m.skip()
        XCTAssertFalse(m.ageError)
        XCTAssertEqual(m.answers, answers())
        XCTAssertEqual(m.step, .community)
        m.answers.peer = true
        sent.refuse = "No."
        await m.skip()
        XCTAssertEqual(m.error, "No.")
        XCTAssertTrue(m.answers.peer, "nothing goes back when it wasn't saved")
        sent.refuse = nil
        await m.skip()
        XCTAssertEqual(sent.bodies, [#"{"onboarding":2}"#, #"{"onboarding":3}"#, #"{"onboarding":null}"#])
        XCTAssertEqual(sent.finishing, [false, false, true])
        XCTAssertEqual(sent.finished, 1)
    }

    func testThe3DBodyKeepsTheOlderDigitalForSomeoneWhoHadIt() throws {
        let (m, _) = try model(.edit, #"{"perspective":"digital"}"#)
        m.seeBody(false)
        XCTAssertEqual(m.answers.perspective, .stats)
        m.seeBody(true)
        XCTAssertEqual(m.answers.perspective, .digital)
        let (stats, _) = try model(.edit, #"{"perspective":"stats"}"#)
        stats.seeBody(true)
        XCTAssertEqual(stats.answers.perspective, .portrait)
    }

    /// Onboarding.tsx's step effect: every new step starts at its top with the heading focused, unless that very move
    /// sent the person to step 2 for its age (focusAge, set only when the step changes). The age error itself stays
    /// after Back, as on the web, and mustn't count.
    func testAnAgeErrorLeftFromBeforeDoesntStopStep2OpeningAtItsHeading() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":2}"#)
        m.setAge("0")
        await m.next()
        XCTAssertTrue(m.ageError)
        XCTAssertFalse(m.takeSentForAge(), "already on step 2: the field takes the focus and no step opens")
        await m.go(.perspective)
        XCTAssertFalse(m.takeSentForAge())
        await m.next()
        XCTAssertEqual(sent.bodies, [#"{"onboarding":2,"perspective":"portrait"}"#], "only step 1 is left behind")
        XCTAssertEqual(m.step, .about)
        XCTAssertTrue(m.ageError, "the error still shows, as on the web")
        XCTAssertFalse(m.takeSentForAge(), "a plain move forward: step 2 opens at its top, VoiceOver on its heading")
    }

    func testATabThatJumpsPastStep2WithAnUnreadableAgeOpensItForTheAgeOnce() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":3}"#)
        await m.go(.about)
        m.setAge("0")
        await m.go(.perspective)
        await m.go(.community)
        XCTAssertEqual(m.step, .about, "sent to step 2 for its age")
        XCTAssertEqual(sent.bodies, [#"{"onboarding":2,"perspective":"portrait"}"#], "what's behind step 2 is saved")
        XCTAssertTrue(m.focusAge)
        XCTAssertTrue(m.takeSentForAge(), "the field takes the focus, not the heading")
        XCTAssertFalse(m.takeSentForAge(), "once only")
    }

    /// A status left from the person signed out before (a step's save that answered after their Sign out) names them,
    /// not who signs in next: the welcome shows nothing on it, and is built again from the signed-in person's own.
    func testTheWelcomeReadsOnlyTheSignedInPersonsOwnStatus() throws {
        let stale = try JSONDecoder().decode(ServerStatus.self, from: Data(
            #"{"user":{"id":"u-sam","email":"sam@example.test","role":"member"},"settings":{"perspective":"digital","onboarding":2,"age":44,"gender":"man"}}"#.utf8))
        XCTAssertEqual(stale.user?.id, "u-sam")
        XCTAssertFalse(OnboardingFlow.statusIsTheirs(statusUser: stale.user?.id, signedIn: "u-alex"), "Sam's answers never show on Alex's welcome")
        XCTAssertTrue(OnboardingFlow.statusIsTheirs(statusUser: stale.user?.id, signedIn: "u-sam"))
        XCTAssertTrue(OnboardingFlow.statusIsTheirs(statusUser: nil, signedIn: "u-alex"), "an older server's status names nobody")
        XCTAssertTrue(OnboardingFlow.statusIsTheirs(statusUser: "u-sam", signedIn: nil), "the server couldn't say who signed in")
        XCTAssertTrue(OnboardingFlow.personChanged(from: "u-sam", to: "u-alex"), "built again from Alex's own")
        XCTAssertFalse(OnboardingFlow.personChanged(from: "u-alex", to: "u-alex"), "a step's save keeps the steps where they are")
        XCTAssertFalse(OnboardingFlow.personChanged(from: nil, to: "u-alex"))
        XCTAssertFalse(OnboardingFlow.personChanged(from: "u-alex", to: nil))
    }

    func testATabThatJumpsPastStep2SavesBothStepsAtOnce() async throws {
        let (m, sent) = try model(.edit, #"{"perspective":"portrait","onboarding":null}"#)
        // Editing: every tab is open, and no age is needed to pass step 2.
        await m.go(.community)
        XCTAssertEqual(m.step, .community)
        await m.go(.about)
        m.setAge("40")
        m.answers.gender = .man
        await m.go(.perspective)
        m.seeBody(false)
        await m.go(.community)
        XCTAssertEqual(sent.bodies, [#"{"perspective":"portrait"}"#, #"{"age":40,"figure":null,"gender":"man","perspective":"stats"}"#],
                       "one request each, no onboarding key")
        XCTAssertEqual(m.step, .community)
    }

    func testARefusalKeepsTheStepAndSaysWhy() async throws {
        let (m, sent) = try model(.new, #"{"perspective":"portrait","onboarding":3,"age":16}"#)
        sent.refuse = "Peer comparisons are for people aged 18 and over."
        await m.next()
        XCTAssertEqual(m.step, .community)
        XCTAssertEqual(m.error, "Peer comparisons are for people aged 18 and over.")
        XCTAssertFalse(m.busy, "Continue works again")
        XCTAssertEqual(sent.finished, 0)
        sent.refuse = nil
        await m.next()
        XCTAssertNil(m.error)
        XCTAssertEqual(sent.finished, 1)
    }

    func testANewAccountFinishesWithOnboardingNullAndAnEditNeverSendsIt() async throws {
        let (new, sentNew) = try model(.new, #"{"perspective":"portrait","onboarding":3,"age":30}"#)
        XCTAssertEqual(new.nextTitle, "Finish")
        new.answers.peer = true
        await new.next()
        XCTAssertEqual(sentNew.bodies, [#"{"onboarding":null,"peerComparison":true}"#])
        XCTAssertEqual(sentNew.finishing, [true], "the last save reads the dashboard again")
        XCTAssertEqual(sentNew.finished, 1)
        XCTAssertTrue(new.busy, "busy until the welcome has gone")

        let (edit, sentEdit) = try model(.edit, #"{"perspective":"portrait","age":30,"peerComparison":true}"#)
        await edit.go(.community)
        XCTAssertEqual(edit.nextTitle, "Save changes")
        await edit.next()
        XCTAssertEqual(sentEdit.bodies.last, #"{"peerComparison":true}"#)
        XCTAssertFalse(sentEdit.bodies.contains { $0.contains("onboarding") })
        XCTAssertEqual(sentEdit.finished, 1)
    }

    func testAnAgeUnder18TurnsTakingPartOff() throws {
        let (m, _) = try model(.edit, #"{"perspective":"portrait","age":40,"peerComparison":true}"#)
        XCTAssertTrue(m.answers.peer)
        m.setAge("16")
        XCTAssertFalse(m.answers.peer)
        m.setAge("1234")
        XCTAssertEqual(m.answers.age, "123", "three digits at most")
    }

    // MARK: Words against the web's file

    func testTheStepsWordsAreTheWebs() throws {
        // JSX text runs over several lines on the web: compare with its whitespace folded and its constants filled in.
        let page = try web("src/pages/Onboarding.tsx").replacing(/\s+/, with: " ").replacing("{' '}", with: "").replacing(/\ {2,}/, with: " ")
            .replacing("${PEER_MIN_AGE}", with: "\(Peers.minAge)").replacing("{PEER_WINDOW_DAYS}", with: "\(Peers.windowDays)")
            .replacing("{PEER_MIN_OTHERS}", with: "\(Peers.minOthers)").replacing("{PEER_MIN_DAYS}", with: "\(Peers.minDays)")
        for step in OnboardingStep.allCases {
            XCTAssertTrue(page.contains("label: '\(step.label)', title: '\(step.title)', lede: "), step.label)
            XCTAssertTrue(page.contains(step.lede), step.lede)
        }
        for gender in Gender.allCases { XCTAssertTrue(page.contains("{ id: '\(gender.rawValue)', label: '\(gender.label)' }"), gender.label) }
        for (name, value) in OnboardingWords.exampleRows { XCTAssertTrue(page.contains("['\(name)', '\(value)']"), name) }
        for words in [
            OnboardingWords.body, OnboardingWords.bodyNote, OnboardingWords.numbers, OnboardingWords.numbersNote, OnboardingWords.photoLater,
            OnboardingWords.example, OnboardingWords.genderQuestion, OnboardingWords.genderNote, OnboardingWords.showMeAs, OnboardingWords.ageLabel,
            OnboardingWords.ageError, OnboardingWords.ageOptional, OnboardingWords.ageNote, OnboardingWords.peersText, OnboardingWords.consentTitle,
            OnboardingWords.consentText, OnboardingWords.consentNeedsAge, OnboardingWords.consentAdults, OnboardingWords.peersNote,
        ] { XCTAssertTrue(page.contains(words), words) }
        XCTAssertTrue(page.contains("{waiting ? 'Saving…' : next ? 'Continue' : mode === 'edit' ? 'Save changes' : 'Finish'}"))
    }
}
