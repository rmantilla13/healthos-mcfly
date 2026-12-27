import SwiftUI
import XCTest
@testable import HealthOSSync

/// Integrations (slice M, G54 and G55): the words against the web's own files, what each source shows from the status,
/// the token made for this iPhone (kept as the signed-in account's, never after a sign-out), Remove Apple Health data
/// resetting this iPhone's sync, and Revoke. Nothing here reaches a server, the Keychain token or the sync state of the
/// app on this simulator: the page's requests and its reach into the phone are the tests' own.
@MainActor
final class IntegrationsTests: XCTestCase {
    private var savedServer: String?
    /// Nothing listens here; requests never go to it (the tests answer in the server's place).
    private let base = URL(string: "http://127.0.0.1:9")!

    override func setUp() async throws {
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        Config.serverText = base.absoluteString
    }

    override func tearDown() async throws {
        SummaryCache.clear(for: base)
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    /// A file of the web app, its runs of spaces made one and its JSX markup (`<code>`, `{' '}`) taken out, so text
    /// that wraps reads as the sentence it is.
    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "{' '}", with: "")
            .replacingOccurrences(of: #"</?(code|b)>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    static func status(_ json: String) throws -> ServerStatus { try JSONDecoder().decode(ServerStatus.self, from: Data(json.utf8)) }

    private func whoop(_ json: String) throws -> ServerStatus.Whoop {
        try XCTUnwrap(try Self.status(#"{"whoop":\#(json)}"#).whoop)
    }

    private func apple(_ json: String) throws -> ServerStatus.Apple {
        try XCTUnwrap(try Self.status(#"{"apple":\#(json)}"#).apple)
    }

    private func person(_ id: String) -> AuthState.User { AuthState.User(id: id, email: "\(id)@example.test", name: nil, role: "member") }

    private let now = ISO8601DateFormatter.lenient("2026-10-27T12:00:00Z")!

    // MARK: Words

    func testTheWordsAreTheWebsOwn() throws {
        let page = try web("src/pages/Integrations.tsx") + web("src/pages/ImportSheet.tsx")
        typealias W = IntegrationsWords
        let words = [
            W.title, W.note, W.whoopConnected, W.whoopFailedMember, "WHOOP connection failed: ", "'no reason given'", ". Try connecting again.",
            W.whoopNotConfiguredLocal, W.whoopNotConfiguredAdmin, W.whoopNotConfiguredMember, W.whoopBrings, W.whoopImports, W.whoopNeedsApp, W.whoopAdminSetup,
            W.whoopMemberOff, W.whoopDeveloperApp, W.whoopStepSignIn, W.whoopStepRedirect, W.whoopStepScopes, W.whoopStepEnv, W.whoopLastError(""),
            "developer.whoop.com", W.noopTitle, W.noopBrings, W.noopLink, W.noopHow, "In NOOP, sync your strap. Then open Settings, Backup &amp; restore, Export CSV.",
            W.noopSends, W.noopRemoveAsk, W.noopRemoveSynced, W.fitbitTitle, W.fitbitBrings, W.fitbitHow, W.fitbitStepAsk, W.fitbitSends, W.fitbitRemoveAsk,
            "Nothing else about the file leaves this device.", W.appleTitle, "glucose and cycle records, ", "through the healthOS iPhone app, which syncs on its own",
            W.appleRemoveAsk, W.appleRemoveElsewhere, W.appleUploading, "Reading records… ", W.appleFailed(""), W.appleWaiting, W.appleSynced(""), W.appleExportOnMac,
            W.appleOpenServer, W.phoneTitle, W.tokenSet, W.noToken, W.tokenScope, W.tokenShownOnce, W.newTokenAsk, W.revokeAsk,
            W.demoTitle, W.demoAuto, "Showing made-up data. ", "Showing your data. ",
            // States, rows and buttons.
            "Needs attention", "'Connected'", "'Not connected'", "'Not set up'", "'Not available yet'", "'Not connected yet'", "'Importing'", "'Imported'",
            "Syncing now…", "Synced ", "Not synced yet", ". Syncs every hour", " while healthOS is running", "Manage", "Connect<", "Set up ", "'Set up'", "'Import'",
            "Get the latest readings", "Sync now", "Get the last year again", "If days are missing or look wrong", "Re-sync full year",
            "Stop reading from WHOOP", "Measurements already imported stay in your records", "Disconnect", "Remove NOOP data", "Remove Fitbit data",
            "Remove Apple Health data", "Imported ${ago(", "'record')} across ${count(", ", with ${count(workouts, 'workout')}", "Create a new token", "Create token", "Revoke the token",
            "Copy redirect URL", "Copy server address", "Copy token",
        ]
        for w in words { XCTAssertTrue(page.contains(w), "the web says \"\(w)\"") }
        for mode in W.demoModes { XCTAssertTrue(page.contains("value: '\(mode.value)', label: '\(mode.label)'"), mode.label) }
        // The web's names in its order.
        let at = ["<Whoop ", "<Apple ", "from=\"noop\"", "from=\"fitbit\""].compactMap { page.range(of: $0)?.lowerBound }
        XCTAssertEqual(at.count, 4)
        XCTAssertEqual(at, at.sorted())
    }

    // MARK: Times and dates

    func testAgoIsTheWebs() {
        let now = ISO8601DateFormatter.lenient("2026-10-27T12:00:00Z")!
        XCTAssertEqual(IntegrationsWords.ago("2026-10-27T11:59:40.000Z", now: now), "just now")
        XCTAssertEqual(IntegrationsWords.ago("2026-10-27T11:48:00Z", now: now), "12 min ago")
        XCTAssertEqual(IntegrationsWords.ago("2026-10-27T07:00:00Z", now: now), "5 h ago")
        XCTAssertEqual(IntegrationsWords.ago("2026-10-25T13:00:00Z", now: now), "47 h ago")
        XCTAssertEqual(IntegrationsWords.ago("2026-10-24T12:00:00Z", now: now), "3 days ago")
        XCTAssertEqual(IntegrationsWords.ago("2026-10-20T12:00:00Z", now: now), Fmt.day("2026-10-20", "MMMdy"))
        XCTAssertNil(IntegrationsWords.ago("not a time", now: now))
    }

    func testSpansAndCounts() {
        XCTAssertEqual(IntegrationsWords.count(1, "day"), "1 day")
        XCTAssertEqual(IntegrationsWords.count(1204, "record"), "\(1204.formatted()) records")
        XCTAssertEqual(IntegrationsWords.span("2021-03-02", "2026-10-20"), ", \(Fmt.day("2021-03-02", "MMMy")) to \(Fmt.day("2026-10-20", "MMMy"))")
        XCTAssertEqual(IntegrationsWords.span("2026-10-02", "2026-10-20"), ", \(Fmt.day("2026-10-02", "MMMy"))", "one month said once")
        XCTAssertEqual(IntegrationsWords.span("2021-03-02", nil), "")
    }

    // MARK: WHOOP

    func testWhoopFollowsTheStatus() throws {
        func row(_ json: String, hosted: Bool = true, admin: Bool = false) throws -> IntegrationsRules.Row {
            IntegrationsRules.whoop(try whoop(json), hosted: hosted, admin: admin, now: now)
        }
        let failed = try row(#"{"configured":true,"connected":true,"lastError":"WHOOP said no"}"#)
        XCTAssertEqual(failed.problem, "Last sync failed: WHOOP said no")
        XCTAssertEqual(failed.button, "Manage")
        XCTAssertNil(try row(#"{"configured":true,"connected":true,"lastError":""}"#).problem)
        let away = try row(#"{"configured":true,"connected":false}"#)
        XCTAssertEqual([away.state, away.button], ["Not connected", "Connect"])
        XCTAssertTrue(away.brings.hasSuffix(IntegrationsWords.whoopImports))
        let member = try row(#"{"configured":false,"connected":false}"#)
        XCTAssertEqual([member.state, member.when, member.button], ["Not available yet", IntegrationsWords.whoopMemberOff, nil], "a member on the hosted server")
        let admin = try row(#"{"configured":false,"connected":false}"#, admin: true)
        XCTAssertEqual([admin.state, admin.when, admin.button], ["Not set up", IntegrationsWords.whoopAdminSetup, nil])
        let local = try row(#"{"configured":false,"connected":false}"#, hosted: false)
        XCTAssertEqual([local.state, local.when, local.button], ["Not set up", "Needs a WHOOP developer app.", "Set up"])
    }

    func testWhoopSaysWhenItSynced() throws {
        func when(_ json: String, hosted: Bool = true) throws -> String { IntegrationsRules.whoopSynced(try whoop(json), hosted: hosted, now: now) }
        XCTAssertEqual(try when(#"{"connected":true,"syncing":true}"#), "Syncing now…")
        XCTAssertEqual(try when(#"{"connected":true,"lastSync":"2026-10-27T11:48:00Z"}"#, hosted: false), "Synced 12 min ago. Syncs every hour while healthOS is running.")
        XCTAssertEqual(try when(#"{"connected":true}"#), "Not synced yet. Syncs every hour.")
    }

    /// Connect WHOOP opens the web's Integrations page in Safari: /api/whoop/connect needs the web's session cookie,
    /// which the app's session isn't.
    func testConnectOpensTheWebsIntegrationsPage() {
        XCTAssertEqual(IntegrationsRules.connectURL(server: URL(string: "http://localhost:8801")!)?.absoluteString, "http://localhost:8801/#/integrations")
        XCTAssertEqual(IntegrationsRules.connectURL(server: URL(string: "https://health.example.test/")!)?.absoluteString,
                       "https://health.example.test/#/integrations")
    }

    func testWhoopBanners() {
        XCTAssertEqual(IntegrationsRules.banner(query: ["whoop": "connected"], hosted: true, admin: false)?.good, true)
        XCTAssertEqual(IntegrationsRules.banner(query: ["whoop": "error", "message": "bad code"], hosted: true, admin: false)?.text,
                       IntegrationsWords.whoopFailedMember, "WHOOP's own words only for admins")
        XCTAssertEqual(IntegrationsRules.banner(query: ["whoop": "error", "message": "bad code"], hosted: true, admin: true)?.text,
                       "WHOOP connection failed: bad code. Try connecting again.")
        XCTAssertEqual(IntegrationsWords.whoopFailed("It said no."), "WHOOP connection failed: It said no. Try connecting again.", "one full stop")
        XCTAssertEqual(IntegrationsWords.whoopFailed(nil), "WHOOP connection failed: no reason given. Try connecting again.")
        XCTAssertEqual(IntegrationsRules.banner(query: ["whoop": "not-configured"], hosted: false, admin: false)?.text, IntegrationsWords.whoopNotConfiguredLocal)
        XCTAssertNil(IntegrationsRules.banner(query: [:], hosted: true, admin: false))
        XCTAssertNil(IntegrationsRules.banner(query: ["whoop": "something new"], hosted: true, admin: false))
    }

    // MARK: Fitbit and Apple Health

    func testFitbitShowsWhatWasImported() throws {
        let none = try XCTUnwrap(try Self.status(#"{"fitbit":{"lastImport":null}}"#).fitbit)
        XCTAssertEqual([IntegrationsRules.fitbit(none).state, IntegrationsRules.fitbit(none).when, IntegrationsRules.fitbit(none).button], ["Not connected", nil, "Import"])
        XCTAssertNil(IntegrationsRules.fitbitHeld(none))
        let some = try XCTUnwrap(try Self.status(#"{"fitbit":{"lastImport":{"days":1,"firstDate":"2026-10-01","lastDate":"2026-10-01","metrics":[],"importedAt":"2026-10-27T10:00:00Z"}}}"#).fitbit)
        let row = IntegrationsRules.fitbit(some, now: now)
        XCTAssertEqual([row.state, row.when, row.button], ["Imported", "2 h ago", "Manage"])
        XCTAssertEqual(IntegrationsRules.fitbitHeld(some, now: now), .init(title: "Imported 2 h ago", note: "1 day, \(Fmt.day("2026-10-01", "MMMy"))"))
        XCTAssertNil(try Self.status(#"{"hosted":true}"#).fitbit, "an older server's status has no fitbit, so its row doesn't show")
    }

    /// A WHOOP strap read by NOOP, with made-up figures: an export's days and workouts, or what this app read itself.
    func testNoopShowsWhatWasImportedOrSynced() throws {
        func noop(_ json: String) throws -> ServerStatus.Noop { try XCTUnwrap(try Self.status(#"{"noop":\#(json)}"#).noop) }
        let none = try noop(#"{"lastImport":null,"lastSync":null}"#)
        XCTAssertEqual([IntegrationsRules.noop(none).state, IntegrationsRules.noop(none).button], ["Not connected", "Import"])
        XCTAssertNil(IntegrationsRules.noopHeld(none))
        func note(_ json: String) throws -> String? { IntegrationsRules.noopHeld(try noop(#"{"lastImport":\#(json)}"#), now: now)?.note }
        XCTAssertEqual(try note(#"{"days":50,"firstDate":"2026-09-01","lastDate":"2026-10-20","metrics":["recovery"],"nights":47,"workouts":6,"importedAt":"2026-10-23T10:00:00Z"}"#),
                       "50 days\(IntegrationsWords.span("2026-09-01", "2026-10-20")), with 6 workouts")
        XCTAssertEqual(try note(#"{"days":1,"firstDate":null,"lastDate":null,"metrics":[],"nights":1,"workouts":1,"importedAt":"2026-10-23T10:00:00Z"}"#), "1 day, with 1 workout")
        XCTAssertEqual(try note(#"{"days":3,"firstDate":null,"lastDate":null,"metrics":[],"nights":3,"workouts":0,"importedAt":"2026-10-23T10:00:00Z"}"#), "3 days")
        let synced = try noop(#"{"lastImport":null,"lastSync":{"syncedAt":"2026-10-27T10:00:00Z","from":null,"to":null,"days":3,"nights":3,"workouts":0}}"#)
        XCTAssertEqual(IntegrationsRules.noop(synced, now: now).state, "Connected")
        XCTAssertEqual(IntegrationsRules.noop(synced, now: now).when, "Synced from iPhone 2 h ago")
        XCTAssertEqual(IntegrationsRules.noopHeld(synced, now: now), .init(title: "Synced from iPhone 2 h ago"))
        // Importing goes to the website's Integrations, where Safari picks NOOP's .zip from Files.
        XCTAssertTrue(IntegrationsWords.noopStepSave.contains("Safari") && IntegrationsWords.noopStepSave.contains("Files"))
    }

    /// Remove NOOP data: POST /api/noop/clear, then the status again; a refusal shows the server's words on the card.
    func testRemovingNoopData() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        let m = IntegrationsModel()
        let cleared = IntegrationsCounter()
        m.requests = IntegrationsRequests(clearNoop: { _ in cleared.n += 1 })
        await m.removeNoop(d)
        XCTAssertEqual(cleared.n, 1)
        XCTAssertNil(m.noopError)
        XCTAssertFalse(m.isBusy(.noopRemove))

        m.requests = IntegrationsRequests(clearNoop: { _ in throw APIClient.error(status: 500, message: "Something went wrong", path: "/noop/clear") })
        await m.removeNoop(d)
        XCTAssertEqual(m.noopError, "Server answered 500: Something went wrong")
        m.forget()
        XCTAssertNil(m.noopError, "another session sees none of it")
    }

    func testAppleSaysHowItStandsAndWhenRemoveShows() throws {
        func row(_ json: String, accounts: Bool = true, here: Bool = false) throws -> IntegrationsRules.Row {
            IntegrationsRules.apple(try apple(json), accounts: accounts, here: here, now: now)
        }
        let phone = #"{"lastSync":{"syncedAt":"2026-10-27T10:00:00Z"},"iphoneToken":true,"job":{"state":"idle"}}"#
        XCTAssertEqual([try row(phone).state, try row(phone).when, try row(phone).button], ["Connected", "Synced from iPhone 2 h ago.", "Manage"])
        // A token, but nothing sent yet: the iPhone that has it says what to do here, another the web's words.
        XCTAssertEqual([try row(#"{"iphoneToken":true}"#).state, try row(#"{"iphoneToken":true}"#).when], ["Not connected yet", IntegrationsWords.appleWaiting])
        XCTAssertEqual(try row(#"{"iphoneToken":true}"#, here: true).when, IntegrationsWords.appleWaitingHere)
        // Its token revoked, it has stopped, whatever it sent before.
        let stopped = try row(#"{"lastSync":{"syncedAt":"2026-10-20T10:00:00Z"},"iphoneToken":false}"#)
        XCTAssertEqual([stopped.state, stopped.button], ["Not connected", "Manage"])
        XCTAssertEqual(try row(#"{"lastSync":{"syncedAt":"2026-10-27T10:00:00Z"}}"#, accounts: false).state, "Connected", "no accounts, no token of its own")
        let running = try row(#"{"job":{"state":"parsing","records":12000}}"#)
        XCTAssertEqual([running.state, running.when], ["Importing", "Reading records… \(12_000.formatted())"])
        XCTAssertEqual(try row(#"{"job":{"state":"error","error":"Not a Health export"}}"#).problem, "The last import failed: Not a Health export")
        XCTAssertEqual([try row("{}").state, try row("{}").when, try row("{}").button], ["Not connected", nil, "Set up"])
        // Remove shows while the server holds Apple Health data: the iPhone's sync counts, not only an export's import.
        XCTAssertTrue(IntegrationsRules.showsRemoveApple(try apple(phone)))
        XCTAssertTrue(IntegrationsRules.showsRemoveApple(try apple(#"{"lastImport":{"importedAt":"2026-10-01T10:00:00Z"}}"#)))
        XCTAssertFalse(IntegrationsRules.showsRemoveApple(try apple(#"{"lastImport":{"importedAt":"2026-10-01T10:00:00Z"},"job":{"state":"uploading"}}"#)),
                       "not while an export import runs (the server answers 409)")
        XCTAssertFalse(IntegrationsRules.showsRemoveApple(try apple(#"{"iphoneToken":true}"#)), "a token, but nothing sent yet")
        XCTAssertFalse(IntegrationsRules.showsRemoveApple(nil), "no status part: nothing said")
    }

    func testAppleImportSaysItsRecordsAndSpan() throws {
        func held(_ json: String) throws -> IntegrationsRules.Held? { IntegrationsRules.appleHeld(try apple(json), now: now) }
        XCTAssertEqual(try held(#"{"lastImport":{"records":12345,"days":40,"workouts":3,"firstDate":"2021-03-02","lastDate":"2026-10-20","importedAt":"2026-10-27T10:00:00Z"}}"#),
                       .init(title: "Imported 2 h ago", note: "\(12345.formatted()) records across 40 days\(IntegrationsWords.span("2021-03-02", "2026-10-20"))"))
        XCTAssertEqual(try held(#"{"lastImport":{"importedAt":"2026-10-27T11:59:50Z"}}"#), .init(title: "Imported just now"), "an older server's import says what it sent")
        XCTAssertEqual(try held(#"{"lastSync":{"syncedAt":"2026-10-27T11:55:00Z"}}"#), .init(title: "Synced from iPhone 5 min ago"))
        XCTAssertNil(try held(#"{"lastImport":null}"#))
    }

    func testAppleWaitsAfterADayWithNothing() throws {
        func waits(_ json: String, accounts: Bool = true) throws -> Bool { IntegrationsRules.appleWaits(try apple(json), accounts: accounts, now: now) }
        let old = #"{"iphoneToken":true,"lastSync":{"syncedAt":"2026-10-25T10:00:00Z"}}"#
        XCTAssertTrue(try waits(old))
        XCTAssertFalse(try waits(old, accounts: false))
        XCTAssertFalse(try waits(#"{"iphoneToken":true,"lastSync":{"syncedAt":"2026-10-27T10:00:00Z"}}"#))
        XCTAssertTrue(try waits(#"{"iphoneToken":true}"#), "a token and nothing ever sent")
        XCTAssertFalse(try waits("{}"), "no iPhone")
    }

    func testTheSyncResetsOnlyForThisAccountsToken() {
        let sam = IngestTokenOwner.Account(server: "http://a", id: "u-sam", email: "sam@example.test")
        let alex = IngestTokenOwner.Account(server: "http://a", id: "u-alex", email: "alex@example.test")
        XCTAssertTrue(IntegrationsRules.resetsSync(tokenOwner: sam, signedIn: sam, tokenBefore: "t", tokenNow: "t"))
        XCTAssertTrue(IntegrationsRules.resetsSync(tokenOwner: nil, signedIn: sam, tokenBefore: "", tokenNow: ""), "no token: the next one starts over")
        XCTAssertFalse(IntegrationsRules.resetsSync(tokenOwner: alex, signedIn: sam, tokenBefore: "t", tokenNow: "t"), "another account's sync")
        XCTAssertFalse(IntegrationsRules.resetsSync(tokenOwner: sam, signedIn: sam, tokenBefore: "t", tokenNow: "u"), "a token set up since")
        XCTAssertFalse(IntegrationsRules.resetsSync(tokenOwner: sam, signedIn: nil, tokenBefore: "t", tokenNow: "t"))
    }

    func testSetUpThisIPhoneOnlyWithAccounts() {
        XCTAssertTrue(IntegrationsRules.showsPhoneSetup(authMode: "required", phase: .ready))
        XCTAssertFalse(IntegrationsRules.showsPhoneSetup(authMode: "open", phase: .ready), "no account row to hold a token")
        XCTAssertFalse(IntegrationsRules.showsPhoneSetup(authMode: nil, phase: .ready), "not known yet: nothing said")
        XCTAssertFalse(IntegrationsRules.showsPhoneSetup(authMode: "required", phase: .signIn))
    }

    func testDemoOnlyForTheLocalOwner() throws {
        XCTAssertTrue(IntegrationsRules.showsDemo(try Self.status(#"{"hosted":false,"user":{"id":"owner"}}"#)))
        XCTAssertFalse(IntegrationsRules.showsDemo(try Self.status(#"{"hosted":true,"user":{"id":"owner"}}"#)))
        XCTAssertFalse(IntegrationsRules.showsDemo(try Self.status(#"{"hosted":false,"user":{"id":"u-sam"}}"#)))
        XCTAssertFalse(IntegrationsRules.showsDemo(try Self.status(#"{"user":{"id":"owner"}}"#)), "hosted unknown: not shown")
    }

    // MARK: The model

    /// A phone that keeps its token in a MemoryTokenStore, as AppModel does in the Keychain: setting it tells the
    /// dashboard, which records the signed-in account as its owner.
    private final class FakePhone {
        let store: MemoryTokenStore
        var resets = 0
        var rejected: Bool? = true
        weak var dashboard: Dashboard?

        init(store: MemoryTokenStore) { self.store = store }

        @MainActor var phone: IntegrationsPhone {
            IntegrationsPhone(token: { self.store.token },
                              install: { self.store.token = $0; self.dashboard?.ingestTokenChanged() },
                              remove: { self.store.token = ""; self.dashboard?.ingestTokenChanged() },
                              resetSync: { self.resets += 1 },
                              tokenRejected: { _ in self.rejected })
        }
    }

    private func samSignedIn(_ store: MemoryTokenStore) -> Dashboard {
        let d = Dashboard(tokenStore: store)
        d.authMode = "required"
        d.account = person("u-sam")
        d.signedIn()
        return d
    }

    private let samsStatus = #"{"hosted":true,"user":{"id":"u-sam","email":"u-sam@example.test","role":"member"},"apple":{"lastSync":{"syncedAt":"2026-10-27T10:00:00Z"},"iphoneToken":true},"whoop":{"configured":true,"connected":true,"syncing":false},"fitbit":{"lastImport":null}}"#

    /// Set up this iPhone keeps the token here as the signed-in account's (so sign-out pauses it and anyone else's
    /// sign-in removes it), and shows it once.
    func testSetUpKeepsTheTokenAsThisAccounts() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        let fake = FakePhone(store: store)
        fake.dashboard = d
        let m = IntegrationsModel()
        m.phone = fake.phone
        let status = try Self.status(samsStatus)
        m.requests = IntegrationsRequests(status: { _ in status }, mint: { _ in "made-up-token" })
        m.follow(d.session)
        await m.setUpThisPhone(d)
        XCTAssertEqual(store.token, "made-up-token")
        XCTAssertEqual(d.ingestOwner.account?.id, "u-sam", "the token is Sam's")
        XCTAssertEqual(m.shown, IntegrationsModel.ShownToken(server: base.absoluteString, token: "made-up-token"))
        XCTAssertEqual(d.status?.apple?.iphoneToken, true, "the status read again")

        // Sign out: the sync waits, and nothing of the token stays on the page.
        d.ingestSignedOut()
        d.phase = .signIn
        m.follow(d.session)
        XCTAssertTrue(d.ingestOwner.paused)
        XCTAssertNil(m.shown)
        // Alex signs in on this phone: the token goes, so his Health data never reaches Sam's account.
        d.account = person("u-alex")
        d.signedIn()
        XCTAssertEqual(store.token, "", "removed")
        XCTAssertTrue(d.ingestOwner.setUpAgain)
    }

    /// A token whose answer lands after a sign-out (or anyone else's sign-in, or another server) is never kept or shown:
    /// it would send this phone's Health data to the last person's account.
    func testATokenAnsweredTooLateIsNeverKept() async throws {
        let cases: [(String, @MainActor (Dashboard) -> Void)] = [
            ("signed out", { d in d.phase = .signIn }),
            ("someone else", { d in
                d.phase = .signIn
                d.account = self.person("u-alex")
                d.signedIn()
            }),
            ("another server", { _ in Config.serverText = "http://127.0.0.1:10" }),
        ]
        for (name, meanwhile) in cases {
            Config.serverText = base.absoluteString
            let store = MemoryTokenStore()
            let d = samSignedIn(store)
            let fake = FakePhone(store: store)
            fake.dashboard = d
            let m = IntegrationsModel()
            m.phone = fake.phone
            m.requests = IntegrationsRequests(mint: { _ in
                try await Task.sleep(for: .milliseconds(300))
                return "made-up-token"
            })
            let task = Task { await m.setUpThisPhone(d) }
            try await Task.sleep(for: .milliseconds(60))
            meanwhile(d)
            await task.value
            XCTAssertEqual(store.token, "", name)
            XCTAssertNil(m.shown, name)
            XCTAssertNil(m.tokenError, "\(name): nothing to say")
        }
    }

    func testARefusedSetUpSaysTheServersWords() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        let m = IntegrationsModel()
        m.phone = FakePhone(store: store).phone
        m.requests = IntegrationsRequests(mint: { _ in
            throw APIClient.error(status: 400, message: "Set HEALTHOS_INGEST_TOKEN in .env for the iPhone app on this Mac.", path: "/me/ingest-token")
        })
        await m.setUpThisPhone(d)
        XCTAssertEqual(m.tokenError, "Set HEALTHOS_INGEST_TOKEN in .env for the iPhone app on this Mac.")
        XCTAssertEqual(store.token, "")
    }

    /// Remove Apple Health data: once the server says it's gone, this iPhone's sync starts again from the beginning, if
    /// the token here is this account's.
    func testRemovingAppleHealthResetsThisPhonesSync() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        let fake = FakePhone(store: store)
        fake.dashboard = d
        store.token = "sams-token"
        d.ingestTokenChanged()
        let m = IntegrationsModel()
        m.phone = fake.phone
        let cleared = try Self.status(#"{"hosted":true,"user":{"id":"u-sam"},"apple":{"lastSync":null,"lastImport":null,"iphoneToken":true}}"#)
        m.requests = IntegrationsRequests(clearApple: { _ in cleared })
        await m.removeAppleHealth(d)
        XCTAssertEqual(fake.resets, 1)
        XCTAssertNil(d.status?.apple?.lastSync, "the answer shows")
        XCTAssertNil(m.appleError)

        // Refused (an export import running): nothing reset, the server's words.
        m.requests = IntegrationsRequests(clearApple: { _ in throw APIClient.error(status: 409, message: "An import is running", path: "/apple/clear") })
        await m.removeAppleHealth(d)
        XCTAssertEqual(fake.resets, 1)
        XCTAssertEqual(m.appleError, "An import is running")
    }

    func testRemovingAppleHealthLeavesAnotherAccountsSyncAlone() async throws {
        let store = MemoryTokenStore()
        // The token here is Alex's (it would be removed at Sam's sign-in; here it's put back as if it weren't).
        store.token = "alexs-token"
        store.owner = IngestTokenOwner(account: IngestTokenOwner.Account(server: base.absoluteString, id: "u-alex", email: nil))
        let d = Dashboard(tokenStore: store)
        d.authMode = "required"
        d.account = person("u-sam")
        d.phase = .ready
        let fake = FakePhone(store: store)
        let m = IntegrationsModel()
        m.phone = fake.phone
        let cleared = try Self.status(#"{"user":{"id":"u-sam"},"apple":{}}"#)
        m.requests = IntegrationsRequests(clearApple: { _ in cleared })
        await m.removeAppleHealth(d)
        XCTAssertEqual(fake.resets, 0)
    }

    /// Revoke: the token here, Sam's, stops working on the server, so it goes from this iPhone too; one the server still
    /// takes (or that couldn't be checked) stays.
    func testRevokeRemovesThisPhonesDeadToken() async throws {
        let revoked = try Self.status(#"{"user":{"id":"u-sam"},"apple":{"iphoneToken":false}}"#)
        for (rejected, kept) in [(true as Bool?, false), (false, true), (nil, true)] {
            let store = MemoryTokenStore()
            let d = samSignedIn(store)
            let fake = FakePhone(store: store)
            fake.dashboard = d
            fake.rejected = rejected
            store.token = "sams-token"
            d.ingestTokenChanged()
            let m = IntegrationsModel()
            m.phone = fake.phone
            m.show(IntegrationsModel.ShownToken(server: base.absoluteString, token: "sams-token"))
            m.requests = IntegrationsRequests(revoke: { _ in revoked })
            await m.revoke(d)
            XCTAssertEqual(store.token.isEmpty, !kept, "rejected: \(String(describing: rejected))")
            XCTAssertNil(m.shown)
            XCTAssertEqual(d.status?.apple?.iphoneToken, false)
        }
    }

    func testWhoopActionsShowTheAnswerOrTheServersWords() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        let m = IntegrationsModel()
        let syncing = try Self.status(#"{"whoop":{"configured":true,"connected":true,"syncing":true}}"#)
        m.requests = IntegrationsRequests(syncNow: { _ in syncing },
                                          disconnect: { _ in throw APIClient.error(status: 500, message: "Something went wrong", path: "/whoop/disconnect") })
        await m.whoopSyncNow(d)
        XCTAssertEqual(d.status?.whoop?.syncing, true)
        await m.whoopDisconnect(d)
        XCTAssertEqual(m.whoopError, "Server answered 500: Something went wrong", "a failure, never \"not set up\"")
        XCTAssertEqual(d.status?.whoop?.connected, true, "nothing changed")
    }

    /// While WHOOP syncs, the status is read again until it's done.
    func testWatchingAWhoopSyncStopsWhenItsDone() async throws {
        let store = MemoryTokenStore()
        let d = samSignedIn(store)
        d.apply(status: try Self.status(#"{"whoop":{"configured":true,"connected":true,"syncing":true}}"#))
        let reads = IntegrationsCounter()
        let still = try Self.status(#"{"whoop":{"configured":true,"connected":true,"syncing":true}}"#)
        let done = try Self.status(#"{"whoop":{"configured":true,"connected":true,"syncing":false}}"#)
        let m = IntegrationsModel()
        m.requests = IntegrationsRequests(status: { _ in
            reads.n += 1
            return reads.n < 3 ? still : done
        })
        await m.watchWhoopSync(d, every: .milliseconds(10))
        XCTAssertEqual(reads.n, 3)
    }

    func testAnotherSessionForgetsEverything() {
        let d = Dashboard()
        d.authMode = "required"
        d.account = person("u-sam")
        d.signedIn()
        let m = IntegrationsModel(query: ["whoop": "connected"])
        m.follow(d.session)
        m.show(IntegrationsModel.ShownToken(server: "s", token: "t"))
        m.open(.apple)
        m.appleError = "x"
        m.follow(d.session)
        XCTAssertNotNil(m.shown, "the same session keeps it")
        d.account = person("u-alex")
        d.signedIn()
        m.follow(d.session)
        XCTAssertNil(m.shown)
        XCTAssertNil(m.appleError)
        XCTAssertEqual(m.query, [:])
        XCTAssertNil(m.sheet)
    }
}

/// A count a request closure can bump from wherever it runs.
final class IntegrationsCounter { var n = 0 }

// MARK: - Drawn on the iPhone Duo (duo/design.md §8.2)

/// The page and its Apple Health sheet drawn in the Duo's states, light and dark, default text and AX3, with nothing
/// tappable on the fold, and what it holds (the token shown once) kept across a fold. PNGs go to TEST_RUNNER_DUO_SHOTS:
/// d-*.png (a member syncing from this iPhone, WHOOP connected, NOOP and Fitbit imported), d-owner-*.png (a local
/// server's owner) and d-token-*.png (the Apple Health sheet with a made-up token shown once).
@MainActor
final class IntegrationsDuoTests: XCTestCase {
    private var savedServer: String?

    override func setUp() async throws {
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        Config.serverText = "http://127.0.0.1:9"
    }

    override func tearDown() async throws {
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    private static func iso(minutesAgo: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(-minutesAgo * 60)) }

    static var memberStatus: String {
        #"{"hosted":true,"demo":false,"user":{"id":"u-sam","email":"sam@example.test","name":"Sam","role":"member"},"settings":{"units":"metric","demo":"auto"},"apple":{"lastImport":null,"lastSync":{"syncedAt":"\#(iso(minutesAgo: 120))"},"job":{"state":"idle"},"iphoneToken":true},"whoop":{"configured":true,"connected":true,"redirectUri":"https://health.example.test/api/whoop/callback","syncing":false,"lastSync":"\#(iso(minutesAgo: 12))","lastError":null},"noop":{"lastImport":{"days":50,"firstDate":"2026-09-01","lastDate":"2026-10-20","metrics":["recovery","hrv_rmssd"],"nights":47,"workouts":6,"importedAt":"2026-10-22T09:00:00.000Z"},"lastSync":null},"fitbit":{"lastImport":{"days":1204,"firstDate":"2021-03-02","lastDate":"2026-10-20","metrics":["hr_avg"],"importedAt":"2026-10-23T10:00:00.000Z"}}}"#
    }

    static let ownerStatus = #"{"hosted":false,"demo":true,"user":{"id":"owner","email":null,"name":"Ricky","role":"admin"},"settings":{"demo":"auto"},"apple":{"lastImport":null,"lastSync":null,"job":{"state":"idle"},"iphoneToken":false},"whoop":{"configured":false,"connected":false,"redirectUri":"http://localhost:8801/api/whoop/callback","syncing":false,"lastSync":null,"lastError":null},"fitbit":{"lastImport":null}}"#

    /// A made-up token, shaped like the server's (24 random bytes, base64url).
    static let madeUpToken = "Zm9yLXRlc3RzLW9ubHktbm90LWEtdG9rZW4"

    private let reads = IntegrationsCounter()

    private func dashboard(_ json: String, authMode: String = "required") throws -> Dashboard {
        let status = try IntegrationsTests.status(json)
        let d = Dashboard()
        d.authMode = authMode
        d.account = status.user
        d.phase = .ready
        d.apply(status: status)
        return d
    }

    private func page(_ json: String, authMode: String = "required", model: IntegrationsModel? = nil) throws -> some View {
        let d = try dashboard(json, authMode: authMode)
        let status = try XCTUnwrap(d.status)
        let m = model ?? IntegrationsModel()
        let reads = reads
        m.requests = IntegrationsRequests(status: { _ in
            reads.n += 1
            return status
        })
        return IntegrationsScreen(model: m).environment(d)
    }

    private func appleSheet(_ json: String, token: Bool = true, authMode: String = "required", model: IntegrationsModel? = nil) throws -> some View {
        let m = model ?? IntegrationsModel()
        if token { m.show(IntegrationsModel.ShownToken(server: "https://health.example.test", token: Self.madeUpToken)) }
        return SourceSheet(source: .apple, model: m).environment(try dashboard(json, authMode: authMode))
    }

    /// Every state: outer, upright, landscape with the bar on either side, both split views, and the fold active.
    private static let states: [DuoState] = DuoState.all + [.innerLandscape(foldActive: true)]

    func testDrawnInTheDuosStates() async throws {
        for state in Self.states {
            for dark in [false, true] {
                for size: DynamicTypeSize in [.large, .accessibility3] {
                    try await DuoSnapshot.draw(try page(Self.memberStatus), as: state, dark: dark, typeSize: size, name: "d")
                    try await DuoSnapshot.draw(try page(Self.ownerStatus), as: state, dark: dark, typeSize: size, name: "d-owner")
                }
            }
        }
        for state: DuoState in [.outer, .innerLandscape(), .innerLandscape(bar: .leading)] {
            for dark in [false, true] {
                try await DuoSnapshot.draw(try appleSheet(Self.memberStatus), as: state, dark: dark, name: "d-token")
            }
        }
    }

    func testNothingTappableOnTheFold() async throws {
        for state in DuoState.folded {
            for size: DynamicTypeSize in [.large, .accessibility3] {
                try await DuoFoldAssertions.assertNothingTappableOnTheFold(try page(Self.memberStatus), state: state, typeSize: size)
                try await DuoFoldAssertions.assertNothingTappableOnTheFold(try page(Self.ownerStatus), state: state, typeSize: size)
            }
        }
    }

    /// The model is above the page (P4), so the token shown once stays through a fold, a question being asked may close
    /// but is never answered (P10), and the page doesn't read the status again.
    func testStateSurvivesAFold() async throws {
        let host = try await DuoHost(try page(Self.memberStatus), as: .outer)
        defer { host.close() }
        XCTAssertEqual(reads.n, 1, "read once as it opens")
        let model = IntegrationsModel()
        model.asking = .removeApple
        let sheet = try await DuoHost(try appleSheet(Self.memberStatus, model: model), as: .outer)
        defer { sheet.close() }
        for state: DuoState in [.innerLandscape(), .outer, .innerLandscape(bar: .leading), .innerPortrait(), .innerLandscape(foldActive: true)] {
            try await host.set(state)
            try await sheet.set(state)
            let labels = try await sheet.elements().compactMap(\.accessibilityLabel)
            XCTAssertTrue(labels.contains("Token, shown only now"), "the token shown once, in \(state)")
            XCTAssertTrue(labels.contains("Copy token"), "\(state)")
            XCTAssertFalse(labels.contains(Self.madeUpToken), "a secret isn't in the accessibility tree")
            XCTAssertTrue(model.asking == nil || model.asking == .removeApple, "\(state)")
            XCTAssertFalse(model.isBusy(.appleRemove), "a closed question removes nothing, in \(state)")
        }
        XCTAssertEqual(reads.n, 1, "no read again for a fold")
    }

    /// One column in the web's order everywhere, kept to the leading side of the open Duo's fold.
    func testTheSourcesInTheWebsOrder() async throws {
        let names = ["WHOOP", IntegrationsWords.appleTitle, IntegrationsWords.noopTitle, IntegrationsWords.fitbitTitle]
        for state: DuoState in [.outer, .innerPortrait(), .innerLandscape(), .innerLandscape(bar: .leading)] {
            let host = try await DuoHost(try page(Self.memberStatus), as: state)
            defer { host.close() }
            let elements = try await host.elements()
            let frames = try ([IntegrationsWords.title] + names).map { name in
                try XCTUnwrap(elements.first { $0.accessibilityLabel == name }?.accessibilityFrame, "\(name) in \(state)")
            }
            for (above, below) in zip(frames, frames.dropFirst()) { XCTAssertGreaterThan(below.minY, above.maxY, "\(state)") }
            if let fold = DuoFoldAssertions.band(state) { XCTAssertTrue(frames.allSatisfy { $0.maxX <= fold.lowerBound }, "\(state)") }
            // Every button names its source.
            let labels = elements.compactMap(\.accessibilityLabel)
            for name in names { XCTAssertTrue(labels.contains("Manage \(name)"), "\(name) in \(state)") }
        }
    }

    /// A server that doesn't name WHOOP, NOOP or Fitbit has no row for them; Apple Health always has one.
    func testOnlyTheSourcesTheStatusNames() async throws {
        let host = try await DuoHost(try page(#"{"hosted":true,"apple":{"lastSync":null}}"#), as: .outer)
        defer { host.close() }
        let labels = try await host.elements().compactMap(\.accessibilityLabel)
        XCTAssertTrue(labels.contains("Set up Apple Health"))
        for name in ["WHOOP", IntegrationsWords.noopTitle, IntegrationsWords.fitbitTitle] { XCTAssertFalse(labels.contains(name), name) }
    }

    /// A server without accounts has no Set up this iPhone.
    func testNoPhoneSetUpWithoutAccounts() async throws {
        for (authMode, shows) in [("open", false), ("required", true)] {
            let host = try await DuoHost(try appleSheet(Self.ownerStatus, token: false, authMode: authMode), as: .outer)
            defer { host.close() }
            let labels = try await host.elements().compactMap(\.accessibilityLabel)
            XCTAssertEqual(labels.contains(IntegrationsWords.setUpPhone), shows, authMode)
            XCTAssertEqual(labels.contains(IntegrationsWords.appleOpenServer), !shows, authMode)
        }
    }

    /// Every sheet fits a phone at every size, nothing off its side.
    func testEverySheetDraws() async throws {
        for (json, sources) in [(Self.memberStatus, [IntegrationsModel.Source.whoop, .apple, .noop, .fitbit]), (Self.ownerStatus, [.whoopSetup, .apple, .fitbit])] {
            for source in sources {
                for size: DynamicTypeSize in [.large, .accessibility3] {
                    let host = try await DuoHost(SourceSheet(source: source, model: IntegrationsModel()).environment(try dashboard(json)), as: .outer, typeSize: size)
                    defer { host.close() }
                    let elements = try await host.elements()
                    XCTAssertGreaterThan(elements.count, 3, "\(source)")
                    for e in elements { XCTAssertLessThanOrEqual(e.accessibilityFrame.maxX, host.window.bounds.maxX + 0.5, "\(source): \(e.accessibilityLabel ?? "")") }
                }
            }
        }
    }
}
