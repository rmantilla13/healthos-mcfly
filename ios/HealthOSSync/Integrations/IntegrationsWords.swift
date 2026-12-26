import Foundation

/// Integrations' words and the rules for what each source shows, from src/pages/Integrations.tsx and ImportSheet.tsx.
/// IntegrationsTests checks the web's own words against those files. Where the iPhone says something the web doesn't (it
/// *is* the iPhone app, and Safari is where WHOOP is connected and exports are read), the line is marked "the iPhone's".
enum IntegrationsWords {
    static let title = "Where your readings come from"
    static let note = "Every reading keeps its source and date. Disconnecting stops access; previously imported measurements stay in your records. Nutrition logs do not measure glucose, inflammation or water retention."

    // The ?whoop= notices (the web's redirect back from WHOOP).
    static let whoopConnected = "WHOOP connected. Your last year is syncing now."
    static let whoopFailedMember = "WHOOP didn't connect. Try connecting again."
    static func whoopFailed(_ message: String?) -> String {
        let reason = message ?? "no reason given"
        return "WHOOP connection failed: \(reason.hasSuffix(".") ? String(reason.dropLast()) : reason). Try connecting again."
    }
    static let whoopNotConfiguredLocal = "Add your WHOOP client ID and secret to .env first. The steps are under Set up, next to WHOOP."
    static let whoopNotConfiguredAdmin = "WHOOP isn't set up yet. Add WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET to the Vercel project, then redeploy."
    static let whoopNotConfiguredMember = "WHOOP isn't available here yet."

    // WHOOP.
    static let whoopBrings = "Recovery, strain, sleep, heart rate, heart rate variability, breathing rate, blood oxygen, skin temperature, steps and workouts."
    static let whoopImports = " Imports your last year right away, then the rest of your history."
    /// The iPhone's: where Connect goes. The connection needs the web's session, which only Safari has.
    static let whoopInSafari = "Connect opens healthOS in Safari. Sign in there if it asks, connect WHOOP, then come back here."
    static let whoopNeedsApp = "Needs a WHOOP developer app."
    static let whoopAdminSetup = "Add WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET to the Vercel project, then redeploy."
    static let whoopMemberOff = "WHOOP isn't turned on here yet. Ask the admin if you'd like to use it."
    static let whoopDeveloperApp = "Set up a WHOOP developer app"
    static let whoopStepSignIn = "with your WHOOP account and create an app."
    static let whoopStepRedirect = "Add this redirect URL to the app:"
    static let whoopStepScopes = "Select every read scope (recovery, cycles, sleep, workout, profile, body measurement)."
    static let whoopStepEnv = "Copy .env.example to .env, paste the client ID and secret, then restart npm run dev."
    static func whoopLastError(_ error: String) -> String { "Last sync failed: \(error)" }

    // The exports: a WHOOP strap read by NOOP, and Fitbit / Google Health.
    static let noopTitle = "WHOOP strap with NOOP"
    static let noopBrings = "Recovery, strain, sleep, heart rate, heart rate variability, breathing rate, blood oxygen and workouts, with no WHOOP account."
    static let noopLink = "https://github.com/ryanbr/noop"
    /// After its link: "[NOOP] reads the strap over Bluetooth, …".
    static let noopHow = "reads the strap over Bluetooth, with no WHOOP account. Its scores are its own estimates."
    static let noopStepExport = "In NOOP, sync your strap. Then open Settings, Backup & restore, Export CSV."
    static let noopStepSave = "Save the .zip to Files, then choose it in Safari."
    static let noopSends = "per-day readings, each night's sleep times and your workouts"
    static let noopRemoveAsk = "Remove all imported NOOP data from healthOS? NOOP, your strap and the export file are not affected."
    static let noopRemoveSynced = " This also removes what the iPhone app sent, and it may not send the older days again."
    static let fitbitTitle = "Fitbit / Google Health"
    static let fitbitBrings = "Sleep, steps, heart rate, heart rate variability, breathing rate, blood oxygen, weight and body fat, from your data export."
    static let fitbitHow = "Automatic sync needs an approved Google Health app, so your readings come from an export."
    static let fitbitStepAsk = "Choose only Fitbit, or Google Health if your account moved to Google."
    static let fitbitStepChoose = "Save it to Files, then choose the .zip in Safari. A large export comes as several .zip files: choose them all at once."
    static let fitbitSends = "per-day readings and each night's sleep times and stages"
    static let fitbitRemoveAsk = "Remove all imported Fitbit data from healthOS? Your Fitbit account and the export file are not affected."
    /// The iPhone's: the website reads an export in the browser, and Safari's file picker reaches Files.
    static let importInSafari = "Import in Safari"
    static func importStays(_ sends: String) -> String {
        "healthOS reads the export in Safari; only \(sends) are sent to your account. Nothing else about the file leaves this device."
    }

    // Apple Health.
    static let appleTitle = "Apple Health"
    static let appleBrings = "Sleep, steps, workouts, heart rate, heart rate variability, breathing rate, blood oxygen, temperature, weight, blood pressure, glucose and cycle records, through the healthOS iPhone app, which syncs on its own."
    static let appleRemoveAsk = "This removes everything healthOS has from Apple Health. Your iPhone is not affected."
    /// The iPhone's, when it's this iPhone that syncs: removing resets its sync, so its history goes up again by itself.
    static let appleRemoveResends = " This iPhone then sends its Apple Health history again from the start, the next time it syncs."
    static let appleRemoveElsewhere = " To send it again, choose Upload all history again in the iPhone app's Profile."
    static let appleUploading = "Uploading your export…"
    static func appleReading(_ records: Double) -> String { "Reading records… \(Fmt.number(records))" }
    static func appleFailed(_ error: String) -> String { "The last import failed: \(error)" }
    static let appleWaiting = "Open the healthOS app on your iPhone to send Apple Health."
    /// The iPhone's, for the same on the iPhone that syncs: here it is the app.
    static let appleWaitingHere = "Sync now in Profile sends Apple Health from this iPhone."
    static func appleSynced(_ ago: String) -> String { "Synced from iPhone \(ago)" }
    static let appleExportOnMac = "Importing an export file works from healthOS on your Mac."
    static let appleAdminImport = " To import a full export.zip into your own account, run healthOS on your Mac against this database (vercel env pull .env.local, then npm run import:apple -- ~/Downloads/export.zip)."
    static let appleOpenServer = "The healthOS iPhone app can send Apple Health here on its own. The README's part on the iPhone app says how to set it up."

    // The iPhone app token (IphoneApp).
    static let phoneTitle = "The iPhone app"
    static let setUpPhone = "Set up this iPhone"
    static let tokenSet = "Token set. The app can send your Apple Health data here."
    static let noToken = "No token yet."
    static let tokenScope = "The token lets the app write to your account only. It can't read anything back or sign in to the dashboard."
    static let tokenShownOnce = "The token is shown only now."
    /// The iPhone's: what Set up this iPhone did.
    static let tokenSavedHere = "Saved on this iPhone, which now sends your Apple Health data here. For another device, use these. "
    static let thisPhoneSetUp = "This iPhone sends your Apple Health data to your account."
    static let newTokenAsk = "Create a new token? The iPhone app stops syncing until you paste the new one."
    static let revokeAsk = "Revoke the iPhone app token? The app stops syncing until you create a new one."

    // The demo panel.
    static let demoTitle = "Demo data"
    static let demoAuto = "On automatic, the demo turns off once your own readings arrive."
    static func demoLine(showing demo: Bool) -> String { (demo ? "Showing made-up data. " : "Showing your data. ") + demoAuto }
    static let demoModes: [Segmented<String>.Option] = [.init(value: "auto", label: "Automatic"), .init(value: "on", label: "Always"), .init(value: "off", label: "Off")]

    // MARK: Times and dates, as the web writes them

    /// ago(): "just now", "12 min ago", "5 h ago", "3 days ago", else the day.
    static func ago(_ iso: String, now: Date = Date()) -> String? {
        guard let date = ISO8601DateFormatter.lenient(iso) else { return nil }
        let mins = Int((now.timeIntervalSince(date) / 60).rounded())
        if mins < 1 { return "just now" }
        if mins < 60 { return "\(mins) min ago" }
        if mins < 48 * 60 { return "\(Int((Double(mins) / 60).rounded())) h ago" }
        let day = Day.of(date)
        return mins < 6 * 24 * 60 ? Fmt.relativeDay(day, today: Day.of(now)) : Fmt.day(day, "MMMdy")
    }

    /// span(): ", Mar 2021 to Oct 2026", or nothing without both ends.
    static func span(_ first: String?, _ last: String?) -> String {
        guard let first, let last else { return "" }
        let a = Fmt.day(first, "MMMy"), b = Fmt.day(last, "MMMy")
        return a == b ? ", \(a)" : ", \(a) to \(b)"
    }

    /// "1 day", "1,204 days".
    static func count(_ n: Double, _ one: String) -> String { "\(Fmt.number(n)) \(one)\(n == 1 ? "" : "s")" }
}

/// What each source shows, from the status alone. A part the status doesn't have (an older server, or a read that
/// failed) shows nothing: never "not set up" because something couldn't be read.
enum IntegrationsRules {
    /// One source's row (the web's Source): how it stands in a word, when it last sent something, what went wrong.
    struct Row: Equatable {
        var state: String
        var when: String?
        var brings: String
        var problem: String?
        /// Its one button, or none.
        var button: String?
    }

    // MARK: WHOOP

    static func whoopSynced(_ w: ServerStatus.Whoop, hosted: Bool, now: Date = Date()) -> String {
        if w.syncing == true { return "Syncing now…" }
        let last = w.lastSync.flatMap { IntegrationsWords.ago($0, now: now) }.map { "Synced \($0)" } ?? "Not synced yet"
        return last + ". Syncs every hour" + (hosted ? "" : " while healthOS is running") + "."
    }

    static func whoop(_ w: ServerStatus.Whoop, hosted: Bool, admin: Bool, now: Date = Date()) -> Row {
        let problem = w.lastError.flatMap { $0.isEmpty ? nil : IntegrationsWords.whoopLastError($0) }
        if w.connected == true {
            return Row(state: "Connected", when: whoopSynced(w, hosted: hosted, now: now), brings: IntegrationsWords.whoopBrings, problem: problem, button: "Manage")
        }
        if w.configured == true {
            return Row(state: "Not connected", when: IntegrationsWords.whoopInSafari, brings: IntegrationsWords.whoopBrings + IntegrationsWords.whoopImports,
                       problem: problem, button: "Connect")
        }
        let (state, when) = !hosted ? ("Not set up", IntegrationsWords.whoopNeedsApp)
            : admin ? ("Not set up", IntegrationsWords.whoopAdminSetup) : ("Not available yet", IntegrationsWords.whoopMemberOff)
        return Row(state: state, when: when, brings: IntegrationsWords.whoopBrings, problem: problem, button: hosted ? nil : "Set up")
    }

    /// The web's Connect goes to /api/whoop/connect with the browser's session. The app's session isn't Safari's, so it
    /// opens the web's Integrations page there, where the person signs in (if Safari isn't already) and connects. An
    /// export is chosen there too: the page reads it in the browser.
    static func connectURL(server: URL) -> URL? {
        URL(string: server.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/#/integrations")
    }

    /// The ?whoop= notice: its words and whether it's good news.
    static func banner(query: [String: String], hosted: Bool, admin: Bool) -> (text: String, good: Bool)? {
        switch query["whoop"] {
        case "connected": (IntegrationsWords.whoopConnected, true)
        // The reason can be WHOOP's own technical wording, so only admins (and a local server) see it.
        case "error": (admin || !hosted ? IntegrationsWords.whoopFailed(query["message"]) : IntegrationsWords.whoopFailedMember, false)
        case "not-configured":
            (!hosted ? IntegrationsWords.whoopNotConfiguredLocal : admin ? IntegrationsWords.whoopNotConfiguredAdmin : IntegrationsWords.whoopNotConfiguredMember, false)
        default: nil
        }
    }

    // MARK: The exports

    /// What's here from a source already (the web's Held): "Imported 3 days ago", with what it covers.
    struct Held: Equatable {
        var title: String
        var note: String?
    }

    static func noop(_ n: ServerStatus.Noop, now: Date = Date()) -> Row {
        let synced = n.lastSync.flatMap { IntegrationsWords.ago($0.syncedAt, now: now) }.map(IntegrationsWords.appleSynced)
        return Row(state: n.lastSync != nil ? "Connected" : n.lastImport != nil ? "Imported" : "Not connected",
                   when: synced ?? n.lastImport.flatMap { IntegrationsWords.ago($0.importedAt, now: now) }, brings: IntegrationsWords.noopBrings,
                   button: n.lastImport != nil || n.lastSync != nil ? "Manage" : "Import")
    }

    static func noopHeld(_ n: ServerStatus.Noop, now: Date = Date()) -> Held? {
        if let last = n.lastImport { return held(last.importedAt, days: last.days, last.firstDate, last.lastDate, workouts: last.workouts, now: now) }
        return n.lastSync.flatMap { IntegrationsWords.ago($0.syncedAt, now: now) }.map { Held(title: IntegrationsWords.appleSynced($0)) }
    }

    static func fitbit(_ f: ServerStatus.Fitbit, now: Date = Date()) -> Row {
        Row(state: f.lastImport != nil ? "Imported" : "Not connected", when: f.lastImport.flatMap { IntegrationsWords.ago($0.importedAt, now: now) },
            brings: IntegrationsWords.fitbitBrings, button: f.lastImport != nil ? "Manage" : "Import")
    }

    static func fitbitHeld(_ f: ServerStatus.Fitbit, now: Date = Date()) -> Held? {
        f.lastImport.flatMap { held($0.importedAt, days: $0.days, $0.firstDate, $0.lastDate, workouts: nil, now: now) }
    }

    private static func held(_ importedAt: String, days: Double?, _ first: String?, _ last: String?, workouts: Double?, now: Date) -> Held? {
        guard let ago = IntegrationsWords.ago(importedAt, now: now) else { return nil }
        let with = workouts.flatMap { $0 > 0 ? ", with " + IntegrationsWords.count($0, "workout") : nil } ?? ""
        return Held(title: "Imported \(ago)", note: days.map { IntegrationsWords.count($0, "day") + IntegrationsWords.span(first, last) + with })
    }

    // MARK: Apple Health

    /// The Mac's export import is running (it can't be cleared meanwhile).
    static func appleBusy(_ a: ServerStatus.Apple?) -> Bool { ["uploading", "parsing"].contains(a?.job?.state ?? "") }

    static func appleProgress(_ a: ServerStatus.Apple?) -> String {
        a?.job?.state == "parsing" ? IntegrationsWords.appleReading(a?.job?.records ?? 0) : IntegrationsWords.appleUploading
    }

    /// The iPhone app is how this account syncs. With accounts it needs a token of its own, so without one it has
    /// stopped; an older server doesn't say whether there is one.
    static func phone(_ a: ServerStatus.Apple?, accounts: Bool) -> Bool { (accounts ? a?.iphoneToken : nil) ?? (a?.lastSync != nil) }

    /// `here`: the iPhone that syncs is this one.
    static func apple(_ a: ServerStatus.Apple?, accounts: Bool, here: Bool, now: Date = Date()) -> Row {
        let busy = appleBusy(a), phone = phone(a, accounts: accounts)
        var when: [String] = []
        if let synced = a?.lastSync.flatMap({ IntegrationsWords.ago($0.syncedAt, now: now) }) {
            when.append(IntegrationsWords.appleSynced(synced) + ".")
        } else if let imported = a?.lastImport.flatMap({ IntegrationsWords.ago($0.importedAt, now: now) }) {
            when.append(imported + ".")
        }
        if appleWaits(a, accounts: accounts, now: now) { when.append(here ? IntegrationsWords.appleWaitingHere : IntegrationsWords.appleWaiting) }
        return Row(state: busy ? "Importing" : phone && a?.lastSync != nil ? "Connected" : a?.lastImport != nil ? "Imported" : phone ? "Not connected yet" : "Not connected",
                   when: busy ? appleProgress(a) : when.isEmpty ? nil : when.joined(separator: " "),
                   brings: IntegrationsWords.appleBrings,
                   problem: a?.job?.state == "error" ? IntegrationsWords.appleFailed(a?.job?.error ?? "") : nil,
                   button: busy || phone || a?.lastSync != nil || a?.lastImport != nil ? "Manage" : "Set up")
    }

    /// An account that syncs from its iPhone and hasn't sent anything in a day.
    static func appleWaits(_ a: ServerStatus.Apple?, accounts: Bool, now: Date = Date()) -> Bool {
        guard accounts, phone(a, accounts: accounts) else { return false }
        guard let date = a?.lastSync.flatMap({ ISO8601DateFormatter.lenient($0.syncedAt) }) else { return true }
        return now.timeIntervalSince(date) > 86_400
    }

    /// What's here from Apple Health. An older server's import may not say its records or days.
    static func appleHeld(_ a: ServerStatus.Apple?, now: Date = Date()) -> Held? {
        if let last = a?.lastImport, let ago = IntegrationsWords.ago(last.importedAt, now: now) {
            let days = last.days.map { " across " + IntegrationsWords.count($0, "day") } ?? ""
            return Held(title: "Imported \(ago)", note: last.records.map { IntegrationsWords.count($0, "record") + days + IntegrationsWords.span(last.firstDate, last.lastDate) })
        }
        return a?.lastSync.flatMap { IntegrationsWords.ago($0.syncedAt, now: now) }.map { Held(title: IntegrationsWords.appleSynced($0)) }
    }

    /// Remove shows while the server holds Apple Health data for this account, an export's or the iPhone's sync; not
    /// while an export import runs, which the server refuses with a 409.
    static func showsRemoveApple(_ a: ServerStatus.Apple?) -> Bool {
        guard let a else { return false }
        return (a.lastImport != nil || a.lastSync != nil) && !appleBusy(a)
    }

    /// After the server removed this account's Apple Health data, this iPhone's sync starts again from the beginning
    /// (`SyncEngine.reset()`), or its anchors would send only what's new and the account would stay short of its history.
    /// Only when the token here is this account's (or has no owner: the next token is) and it's the one there was when
    /// Remove was tapped: another account's sync, or one set up since, is left alone.
    static func resetsSync(tokenOwner: IngestTokenOwner.Account?, signedIn: IngestTokenOwner.Account?, tokenBefore: String, tokenNow: String) -> Bool {
        guard tokenBefore == tokenNow else { return false }
        guard let tokenOwner else { return true }
        guard let signedIn else { return false }
        return tokenOwner.isSame(as: signedIn)
    }

    // MARK: The iPhone app token

    /// "Set up this iPhone" shows only signed in on a server with accounts: one without has no account row to hold a
    /// token (it answers 400) and uses HEALTHOS_INGEST_TOKEN instead. Not while the sign-in mode isn't known.
    static func showsPhoneSetup(authMode: String?, phase: Dashboard.Phase) -> Bool { authMode == "required" && phase == .ready }

    /// The token on this iPhone is the signed-in account's.
    static func phoneIsThisAccounts(hasToken: Bool, tokenOwner: IngestTokenOwner.Account?, signedIn: IngestTokenOwner.Account?) -> Bool {
        guard hasToken, let tokenOwner, let signedIn else { return false }
        return tokenOwner.isSame(as: signedIn)
    }

    // MARK: The demo panel

    /// Demo rows are seeded only in a local database, for the owner.
    static func showsDemo(_ status: ServerStatus) -> Bool { status.hosted == false && status.user?.id == "owner" }
}

extension ISO8601DateFormatter {
    /// An ISO 8601 instant with or without fractional seconds.
    static func lenient(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
}
