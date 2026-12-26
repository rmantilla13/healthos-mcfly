import XCTest
@testable import HealthOSSync

/// Profile: its words against the web's own files, its links, what its forms and switches save, the password form's rule
/// and its answer, and the export's download, names and failures.
@MainActor
final class ProfileTests: XCTestCase {
    /// A file of the web app, next to the iPhone app in the repository, with its runs of spaces and line breaks made
    /// one space, so JSX text that wraps reads as the sentence it is.
    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// The same, with its links' tags and JSX's spaces taken out of the sentences around them.
    private func webText(_ path: String) throws -> String {
        try web(path).replacingOccurrences(of: #"<a [^>]*>|</a>"#, with: "", options: .regularExpression).replacingOccurrences(of: "{' '} ", with: " ")
    }

    private func settings(_ json: String) throws -> ServerStatus.Settings {
        try XCTUnwrap(try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"settings":\#(json)}"#.utf8)).settings)
    }

    // MARK: Words

    func testProfileWordsAreTheWebsOwn() throws {
        let profile = try webText("src/pages/Profile.tsx")
        var words = ProfileTab.allCases.map(\.label) + ProfileWords.numbersChoices.flatMap { [$0.title, $0.text] }
        words += [
            ProfileWords.trackCycle, ProfileWords.cycleOn, ProfileWords.cycleOff, ProfileWords.nutritionAbout, ProfileWords.targetsNote,
            ProfileWords.nutritionOff, ProfileWords.familyShare, ProfileWords.sharePhase, ProfileWords.familySees, ProfileWords.familyNoAccounts,
            ProfileWords.askAdmin, ProfileWords.noAccounts, ProfileWords.exportLine, ProfileWords.exportUnreachable, ProfileWords.exportFailed,
            ProfileWords.exportStopped, ProfileWords.passwordHint, ProfileWords.passwordsDiffer, ProfileWords.passwordChanged, AboutYouPanel.leaves,
            ProfileWords.elsewhere.replacingOccurrences(of: #"\]\([^)]*\)|\["#, with: "", options: .regularExpression),
        ]
        words += ProfileDeletion.allCases.flatMap { [$0.what, $0.note, $0.more] }
        for w in words { XCTAssertTrue(profile.contains(w), "Profile.tsx says \"\(w)\"") }
        XCTAssertTrue(profile.contains("next.length < \(ProfileWords.passwordMinimum)"))
        for c in ProfileWords.numbersChoices { XCTAssertTrue(profile.contains("{ value: '\(c.value)', label: '\(c.title)', note: '\(c.text)' }"), c.title) }
        // The web's own copy names "the healthOS iPhone app": on the iPhone, that's "this iPhone".
        XCTAssertTrue(profile.contains("What a food app logs comes in from the healthOS iPhone app (1.1, build 16 or later) at its next sync."))
        XCTAssertTrue(profile.contains("What a food app logs comes in with your next Health export, or from the healthOS iPhone app at its next sync."))
        XCTAssertEqual(ProfileWords.sharingWith(["Ana", "Ben", "Cleo"]), "You share with Ana, Ben and Cleo.")
        XCTAssertEqual(ProfileWords.sharingWith(["Ana"]), "You share with Ana.")
        XCTAssertNil(ProfileWords.sharingWith([]))
    }

    /// Titles, labels and buttons written where they're drawn: in the web's file and in the app's.
    func testTheLabelsAreTheWebsOwn() throws {
        let app = try ["ProfileYou", "ProfileShows", "ProfileSharing", "ProfileAI", "ProfileData", "ProfileAccount"].map { try web("ios/HealthOSSync/Profile/\($0).swift") }.joined()
        let profile = try web("src/pages/Profile.tsx"), ai = try web("src/components/ai/AiSheets.tsx")
        for w in ["Your figure", "Which body", "Woman's body", "Man's body", "About you", "Your family sees this, and nothing else here.", "Only for comparing with people your age.",
                  "How do you describe yourself?", "Only for the body you see, until you pick one.", "Sex, for blood results",
                  "Some have a different typical range for women and men.", "Steps a day", "Save goal", "Track my cycle", "Show my nutrition", "What you see",
                  "First, choose what you want to see", "Your own targets", "Save targets", "What each page shows", "Show all", "Turning a part off only hides it. Your data stays.",
                  "Share with family", "Show my cycle phase to family", "Your data", "Integrations", "Where your readings come from, and adding more", "Export your data", "Preparing…", "Download",
                  "Privacy", "How files, food descriptions and recordings are handled", "Delete data", "There was nothing to delete.", "You're an admin", "Change password", "This device", "Sign out",
                  "New password again"] {
            XCTAssertTrue(profile.contains(w), "Profile.tsx says \"\(w)\"")
            XCTAssertTrue(app.contains(w), "the app says \"\(w)\"")
        }
        for w in ["Ask McFly", "Change who answers", "Meals, voice notes and portraits", "Meal photos and descriptions", "Estimates what's in a meal", "Voice notes", "Turns what you say into words",
                  "Makes a picture of you from your photo", "Connect your OpenAI key", "Change your OpenAI key", "Needs an OpenAI key", "Needs an OpenAI or Claude key", "Your OpenAI key",
                  "This server's OpenAI key", "healthOS's shared Claude", "Storing your own AI keys isn't set up on this server.", "your AI settings"] {
            XCTAssertTrue(ai.contains(w), "AiSheets.tsx says \"\(w)\"")
            XCTAssertTrue(app.contains(w), "the app says \"\(w)\"")
        }
    }

    func testProvidersAndRangesAreTheServers() throws {
        let ai = try web("shared/ai.ts")
        for p in AIProvider.allCases { XCTAssertTrue(ai.contains("{ provider: '\(p.rawValue)', label: '\(p.label)' }"), p.label) }
        let query = try web("server/query.ts")
        XCTAssertTrue(query.contains("energy_kcal: [500, 10_000], protein_g: [10, 500], water_ml: [250, 8_000]"))
        XCTAssertEqual(NutritionTargetField.all.map { $0.range(.metric) }, [500...10_000, 10...500, 250...8_000])
        let app = try web("server/app.ts")
        XCTAssertTrue(app.contains("if (goal >= \(UnitsAndGoalPanel.range.lowerBound) && goal <= 100_000)"), "the goal the server keeps")
        XCTAssertEqual(UnitsAndGoalPanel.range.upperBound, 100_000)
        XCTAssertTrue(app.contains("body.name.trim().slice(0, 40)"))
        let auth = try web("server/auth.ts")
        XCTAssertTrue(auth.contains("export const MIN_PASSWORD = \(ProfileWords.passwordMinimum);"))
    }

    func testWhatMealsVoiceAndPortraitsRunOn() throws {
        func on(_ json: String) throws -> [String] {
            let r = MealsAndVoicePanel.runsOn(try JSONDecoder().decode(AiStatus.self, from: Data(json.utf8)))
            return [r.meals, r.voice, r.portraits]
        }
        XCTAssertEqual(try on(#"{"byok":true}"#), ["Needs an OpenAI or Claude key", "Needs an OpenAI key", "Needs an OpenAI key"])
        XCTAssertEqual(try on(#"{"byok":false}"#), ["Not set up", "Not set up", "Not set up"])
        XCTAssertEqual(try on(#"{"byok":true,"voice":true,"portraits":true,"estimate":{"provider":"anthropic","source":"shared"}}"#),
                       ["healthOS's shared Claude", "This server's OpenAI key", "This server's OpenAI key"])
        XCTAssertEqual(try on(#"{"byok":true,"voice":true,"portraits":true,"keys":[{"provider":"openai","last4":"wxyz"}],"estimate":{"provider":"openai","source":"own"}}"#),
                       ["Your OpenAI key", "Your OpenAI key", "Your OpenAI key"])
    }

    // MARK: Links

    func testLinksOpenTheirTab() {
        XCTAssertEqual(ProfileTab.of([:]), .you)
        XCTAssertEqual(ProfileTab.of(["tab": "show", "page": "body"]), .show)
        XCTAssertEqual(ProfileTab.of(["tab": "gone"]), .you)
        XCTAssertEqual(ProfileTab.of(["connect": "openai"]), .ai)
    }

    func testConnectLinksWaitForTheServersAnswerAboutKeys() throws {
        let link = ["connect": "openai"]
        let known = Availability.Read<AiStatus>.known(try JSONDecoder().decode(AiStatus.self, from: Data(#"{"byok":true}"#.utf8)))
        XCTAssertEqual(ProfileSheet.link([:], ready: true, settings: true, ai: known, asked: false), ProfileSheet.Link.none)
        // Not yet: nobody's signed in, or the status (with the settings) lands after the phase is ready.
        XCTAssertEqual(ProfileSheet.link(link, ready: false, settings: true, ai: known, asked: true), .wait)
        XCTAssertEqual(ProfileSheet.link(link, ready: true, settings: false, ai: known, asked: true), .wait)
        // GET /api/ai hasn't answered: asked first, so an older server's 404 can still keep the sheet shut.
        XCTAssertEqual(ProfileSheet.link(link, ready: true, settings: true, ai: .unknown, asked: false), .wait)
        XCTAssertEqual(ProfileSheet.link(link, ready: true, settings: true, ai: .missing, asked: true), .drop, "a server older than own keys")
        XCTAssertEqual(ProfileSheet.link(link, ready: true, settings: true, ai: known, asked: false), .open(.openai))
        // Asked and the read failed (offline): unknown isn't "not there", so the sheet opens and says what it can.
        XCTAssertEqual(ProfileSheet.link(["connect": "chatbot"], ready: true, settings: true, ai: .unknown, asked: true), .open(.chatbot))
        // What the task that decides waits on changes with each of these.
        XCTAssertEqual(Set([ProfileSheet.aiKnown(.unknown), ProfileSheet.aiKnown(.missing), ProfileSheet.aiKnown(known)]).count, 3)
    }

    func testConnectLinksOpenTheKeySheets() {
        XCTAssertEqual(ProfileSheet.linked(["connect": "openai"]), .openai)
        XCTAssertEqual(ProfileSheet.linked(["connect": "chatbot"]), .chatbot)
        XCTAssertNil(ProfileSheet.linked(["connect": "nutrition"]))
        XCTAssertNil(ProfileSheet.linked([:]))
        // The links the app's own text and routes make.
        XCTAssertEqual(AppRoute(url: URL(string: "healthos://profile?connect=openai")!).flatMap { ProfileSheet.linked($0.query) }, .openai)
        XCTAssertEqual(AppRoute(page: "settings", query: ["connect": "chatbot"]).flatMap { ProfileSheet.linked($0.query) }, .chatbot)
    }

    // MARK: What's typed

    func testAWholeNumberIsNeverReadWithoutItsPoint() {
        for (text, n) in ["8000": 8000, " 8,000 ": 8000, "8.000": 8000, "8 000": 8000, "100000": 100_000, "12": 12] { XCTAssertEqual(ProfileNumber.whole(text), n, text) }
        for text in ["12.5", "12,5", "8000.5", "", "ten", "1.2.3", "12345678901234567890"] { XCTAssertNil(ProfileNumber.whole(text), text) }
        XCTAssertEqual(ProfileNumber.between(UnitsAndGoalPanel.range), "whole number between 500 and 100,000")
    }

    func testAboutYouSendsAnAgeOnlyWhenItCanBeRead() throws {
        let stored = AboutYouPanel.stored(try settings(#"{"name":"Ada","age":33,"gender":"woman","sex":"female"}"#))
        XCTAssertEqual(AboutYouPanel.fields(stored, knowsAge: true) as NSDictionary?, ["name": "Ada", "age": 33, "gender": "woman", "sex": "female"])
        XCTAssertNil(AboutYouPanel.fields(stored.merging(["age": "12.5"]) { $1 }, knowsAge: true))
        XCTAssertNil(AboutYouPanel.fields(stored.merging(["age": "121"]) { $1 }, knowsAge: true))
        XCTAssertEqual(AboutYouPanel.fields(stored.merging(["name": " Ada L ", "age": "", "gender": "", "sex": ""]) { $1 }, knowsAge: true) as NSDictionary?,
                       ["name": "Ada L", "age": NSNull(), "gender": NSNull(), "sex": NSNull()], "blank clears it")
        XCTAssertEqual(AboutYouPanel.fields(stored, knowsAge: false) as NSDictionary?, ["name": "Ada", "sex": "female"], "a server older than the age")
    }

    func testTargetsTheServerWouldIgnoreAreAskedAbout() {
        let protein = NutritionTargetField.all[1], water = NutritionTargetField.all[2]
        XCTAssertEqual(protein.change("", from: nil, .metric), .none)
        XCTAssertEqual(protein.change("", from: 90, .metric), .to(nil), "blank clears it")
        XCTAssertEqual(protein.change("120", from: 90, .metric), .to(120))
        for text in ["5", "501", "12.5", "50.5", "1.5", "x"] { XCTAssertEqual(protein.change(text, from: 90, .metric), .bad, text) }
        XCTAssertEqual(water.change("1,200", from: 2000, .metric), .to(1200))
        XCTAssertEqual(water.change("1.5", from: 2000, .metric), .bad, "asked about, not 15")
        // One that reads the same isn't sent, whatever the server keeps after the point.
        XCTAssertEqual(water.text(2000, .imperial), "68")
        XCTAssertEqual(water.change("68", from: 2000, .imperial), .none)
        XCTAssertEqual(water.range(.imperial), 9...270)
        XCTAssertEqual(NutritionTargetField.shown(.noEnergy).map(\.key), ["protein_g", "water_ml"], "no calories anywhere")
        XCTAssertTrue(NutritionTargetField.shown(.none).isEmpty)
    }

    // MARK: Saving

    func testASwitchShowsAtOnceAndGoesBackWhenItCouldntBeSaved() async {
        let saver = ProfileSaver(), d = Dashboard()
        XCTAssertEqual(saver.shown("familySharing", false), false)
        let kept = await saver.put(["familySharing": true], d) { _ in
            XCTAssertEqual(saver.shown("familySharing", false), true, "as chosen, before the server answers")
            XCTAssertTrue(saver.busy)
            throw APIError.server(500, "Couldn't save that.")
        }
        XCTAssertFalse(kept)
        XCTAssertFalse(saver.busy)
        XCTAssertEqual(saver.shown("familySharing", false), false)
        // Nobody's signed in on this dashboard: nothing is said to whoever is here next.
        XCTAssertNil(saver.error)
        // A setting being cleared shows as none, not as what's stored.
        _ = await saver.put(["sex": NSNull()], d) { _ in
            let sex: String? = saver.shown("sex", "female")
            XCTAssertNil(sex)
            throw CancellationError()
        }
    }

    // MARK: Password

    func testPasswordFormRule() {
        XCTAssertFalse(ProfileWords.passwordReady(current: "", next: "0123456789", confirm: "0123456789"), "needs the current one")
        XCTAssertFalse(ProfileWords.passwordReady(current: "old", next: "012345678", confirm: "012345678"), "9 is too short")
        XCTAssertFalse(ProfileWords.passwordReady(current: "old", next: "0123456789", confirm: "0123456788"), "typed the same twice")
        XCTAssertTrue(ProfileWords.passwordReady(current: "old", next: "0123456789", confirm: "0123456789"))
    }

    func testPasswordRefusalsAreTheServersWords() {
        XCTAssertEqual(APIClient.error(status: 403, message: "Your current password is wrong.", path: "/auth/password").localizedDescription,
                       "Your current password is wrong.")
        XCTAssertEqual(APIClient.error(status: 400, message: "Use a password of at least 10 characters.", path: "/auth/password").localizedDescription,
                       "Use a password of at least 10 characters.")
        // A session already gone: the sign-in screen, not a wrong password.
        guard case .signInRequired = APIClient.error(status: 401, message: "Sign in required", path: "/auth/password") else {
            return XCTFail("a 401 from a password change is a session that ended")
        }
    }

    /// The server moves the session version on and answers with a new cookie for this phone: it's kept, so the phone
    /// stays signed in while every other device is signed out.
    func testThePasswordChangesNewSessionIsKept() throws {
        let saved = Keychain.read(service: "healthos.session")
        defer { Keychain.write(saved ?? "", service: "healthos.session") }
        let base = URL(string: "http://127.0.0.1:9")!
        let client = APIClient(base: base)
        SessionStore.update(from: "hos_session=v2.u1.1.111.old; Path=/; HttpOnly; Max-Age=600", url: base, base: base)
        XCTAssertEqual(SessionStore.cookie(for: base), "v2.u1.1.111.old")
        let answer = HTTPURLResponse(url: base.appendingPathComponent("api/auth/password"), statusCode: 200, httpVersion: "HTTP/1.1",
                                     headerFields: ["Set-Cookie": "hos_session=v2.u1.2.222.new; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000"])!
        _ = try client.checked(Data(#"{"ok":true}"#.utf8), answer, path: "/auth/password", sent: "v2.u1.1.111.old")
        XCTAssertEqual(SessionStore.cookie(for: base), "v2.u1.2.222.new")
    }

    /// A password change answered once its session is over (Sign out, or someone else signed in since) never puts that
    /// person's new session back: what's stored stays. A sign-in's cookie is always kept, whatever was stored.
    func testALateAnswersCookieNeverReplacesWhatsStoredSince() throws {
        let saved = Keychain.read(service: "healthos.session")
        defer { Keychain.write(saved ?? "", service: "healthos.session") }
        let base = URL(string: "http://127.0.0.1:9")!
        let client = APIClient(base: base)
        func answer(_ path: String, _ value: String) -> HTTPURLResponse {
            HTTPURLResponse(url: base.appendingPathComponent("api" + path), statusCode: 200, httpVersion: "HTTP/1.1",
                            headerFields: ["Set-Cookie": "hos_session=\(value); Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000"])!
        }
        let ok = Data(#"{"ok":true}"#.utf8)

        // Signed out since: nothing stored, and nothing is put back.
        SessionStore.clear()
        _ = try client.checked(ok, answer("/auth/password", "v2.alex.2.new"), path: "/auth/password", sent: "v2.alex.1.old")
        XCTAssertNil(SessionStore.cookie(for: base), "Alex signed out: their new session isn't kept")

        // Sam signed in since: Sam's session stays.
        SessionStore.update(from: "hos_session=v2.sam.1.s; Path=/; Max-Age=600", url: base, base: base)
        _ = try client.checked(ok, answer("/auth/password", "v2.alex.2.new"), path: "/auth/password", sent: "v2.alex.1.old")
        XCTAssertEqual(SessionStore.cookie(for: base), "v2.sam.1.s", "Sam stays Sam")

        // A sign-in, an invite and a reset link start a session: theirs is kept whatever was there.
        for (path, value) in [("/auth/login", "v2.alex.3.in"), ("/auth/invite", "v2.kim.1.in"), ("/auth/reset", "v2.lee.4.in")] {
            _ = try client.checked(ok, answer(path, value), path: path, sent: nil)
            XCTAssertEqual(SessionStore.cookie(for: base), value, path)
        }
    }

    /// A 401 drops the stored session only when it's the one the request carried. One that came for a session over
    /// since is quiet (a CancellationError) and leaves whoever is signed in now signed in.
    func testA401DropsOnlyTheSessionItCarried() throws {
        let saved = Keychain.read(service: "healthos.session")
        defer { Keychain.write(saved ?? "", service: "healthos.session") }
        let base = URL(string: "http://127.0.0.1:9")!
        let client = APIClient(base: base)
        let refused = HTTPURLResponse(url: base.appendingPathComponent("api/summary"), statusCode: 401, httpVersion: "HTTP/1.1", headerFields: nil)!
        let body = Data(#"{"error":"Sign in required"}"#.utf8)
        SessionStore.update(from: "hos_session=v2.sam.1.s; Path=/; Max-Age=600", url: base, base: base)

        XCTAssertThrowsError(try client.checked(body, refused, path: "/summary", sent: "v2.alex.1.old")) { error in
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(SessionStore.cookie(for: base), "v2.sam.1.s", "Alex's late 401 leaves Sam's session")

        XCTAssertThrowsError(try client.checked(body, refused, path: "/summary", sent: "v2.sam.1.s")) { error in
            guard case .signInRequired? = error as? APIError else { return XCTFail("\(error)") }
        }
        XCTAssertNil(SessionStore.cookie(for: base), "Sam's own 401 ends Sam's session")
    }

    // MARK: Export

    private let base = URL(string: "http://127.0.0.1:9")!

    private func answer(_ status: Int, _ body: String, headers: [String: String] = [:]) throws -> (URL, URLResponse) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-download-\(UUID().uuidString).tmp")
        try Data(body.utf8).write(to: file)
        return (file, HTTPURLResponse(url: base.appendingPathComponent("api/me/export"), statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }

    private func problem(_ download: @escaping ProfileExport.Download) async -> Error? {
        do {
            _ = try await ProfileExport.run(client: APIClient(base: base), download: download, today: "2026-10-26")
            return nil
        } catch {
            return error
        }
    }

    override func tearDown() async throws { ProfileExport.removeAll() }

    func testTheExportIsAFileOfItsOwnNamedAsTheServerNamesIt() async throws {
        var asked: URLRequest?
        var downloaded: URL?
        let body = #"{"format":"healthos-export","version":1}"#
        let file = try await ProfileExport.run(client: APIClient(base: base), download: { request in
            asked = request
            let a = try self.answer(200, body, headers: ["Content-Disposition": #"attachment; filename="healthos-export-2026-10-25.json""#])
            downloaded = a.0
            return a
        }, today: "2026-10-26")
        XCTAssertEqual(asked?.url?.path, "/api/me/export")
        XCTAssertEqual(asked?.httpMethod, "GET")
        XCTAssertEqual(asked?.timeoutInterval, 120)
        XCTAssertEqual(file.lastPathComponent, "healthos-export-2026-10-25.json")
        XCTAssertTrue(file.path.hasPrefix(ProfileExport.folder.path), "in the temporary folder, not Documents or a cache")
        XCTAssertFalse(file.path.contains("/Documents/"))
        XCTAssertFalse(file.path.contains("/Caches/"))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), body)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(downloaded).path), "moved, not copied")
        ProfileExport.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: ProfileExport.folder.path), "gone once shared")
    }

    func testTheExportsName() {
        XCTAssertEqual(ProfileExport.fileName(contentDisposition: #"attachment; filename="healthos-export-2026-10-25.json""#, today: "2026-10-26"),
                       "healthos-export-2026-10-25.json")
        XCTAssertEqual(ProfileExport.fileName(contentDisposition: nil, today: "2026-10-26"), "healthos-export-2026-10-26.json", "the web's own")
        XCTAssertEqual(ProfileExport.fileName(contentDisposition: "attachment", today: "2026-10-26"), "healthos-export-2026-10-26.json")
        XCTAssertEqual(ProfileExport.fileName(contentDisposition: #"attachment; filename="""#, today: "2026-10-26"), "healthos-export-2026-10-26.json")
        let odd = ProfileExport.fileName(contentDisposition: #"attachment; filename="../../x/export.json""#, today: "2026-10-26")
        XCTAssertFalse(odd.contains("/"), "never a path")
        XCTAssertFalse(odd.hasPrefix("."))
        XCTAssertTrue(odd.hasSuffix("export.json"))
    }

    func testARefusalSaysWhatTheServerSays() async throws {
        let busy = await problem { _ in
            try self.answer(429, #"{"error":"Your export was just prepared. Try again in a minute."}"#, headers: ["Retry-After": "42"])
        }
        XCTAssertEqual((busy as? ProfileExport.Problem)?.message, "Your export was just prepared. Try again in a minute.")
        let failed = await problem { _ in try self.answer(500, #"{"error":"Couldn't prepare your export. Try again in a moment."}"#) }
        XCTAssertEqual((failed as? ProfileExport.Problem)?.message, "Couldn't prepare your export. Try again in a moment.", "as sent, not 'Server answered 500'")
        let silent = await problem { _ in try self.answer(502, "") }
        XCTAssertEqual((silent as? ProfileExport.Problem)?.message, ProfileWords.exportFailed, "the web's words when the server sent none")
        XCTAssertFalse(FileManager.default.fileExists(atPath: ProfileExport.folder.path), "nothing kept from a refusal")
    }

    func testARefusalsBodyIsNotKept() async throws {
        var body: URL?
        _ = await problem { _ in
            let a = try self.answer(429, #"{"error":"Your export was just prepared. Try again in a minute."}"#)
            body = a.0
            return a
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(body).path))
    }

    func testAnOlderServerHasNoExport() async throws {
        let missing = await problem { _ in try self.answer(404, #"{"error":"Not found"}"#) } as? ProfileExport.Problem
        XCTAssertEqual(missing?.routeMissing, true)
        XCTAssertEqual(missing?.message, ProfileWords.exportNotHere)
    }

    func testSignedOutDropsToSignIn() async throws {
        let saved = Keychain.read(service: "healthos.session")
        defer { Keychain.write(saved ?? "", service: "healthos.session") }
        let error = await problem { _ in try self.answer(401, #"{"error":"Sign in required","signIn":true}"#) }
        guard case .signInRequired? = error as? APIError else { return XCTFail("a 401 is for dashboard.fetch to sign out: \(String(describing: error))") }
    }

    func testNoAnswerAndABrokenStreamAreNotAFile() async throws {
        let unreachable = await problem { _ in throw ProfileExport.Failure.unreachable }
        XCTAssertEqual((unreachable as? ProfileExport.Problem)?.message, "Couldn't reach healthOS. Check your connection and try again.")
        // The server breaks the connection rather than end a failing export as a short file: a failure, never a file.
        let stopped = await problem { _ in throw ProfileExport.Failure.stopped }
        XCTAssertEqual((stopped as? ProfileExport.Problem)?.message, "The download stopped before it finished. Try again in a minute.")
        let cancelled = await problem { _ in throw CancellationError() }
        XCTAssertTrue(cancelled is CancellationError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ProfileExport.folder.path))
    }

    func testANewExportClearsTheLastOne() async throws {
        let first = try await ProfileExport.run(client: APIClient(base: base), download: { _ in try self.answer(200, "{}") }, today: "2026-10-26")
        let second = try await ProfileExport.run(client: APIClient(base: base), download: { _ in try self.answer(200, "{}") }, today: "2026-10-26")
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }
}
