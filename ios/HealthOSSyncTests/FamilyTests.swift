import SwiftUI
import UIKit
import XCTest
@testable import HealthOSSync

// The Family board: what it shows and how it lays out (slice N's FamilyScreen.swift), and the Dashboard's family
// state behind it (the foundation's DashboardModel.swift). Slice N owns this file; a foundation change to the family
// state updates FamilyStateTests here.

/// The Family board (GET /api/family). family.json is written by hand from shared/types.ts FamilyBoard: Sam (you, WHOOP,
/// off), Ana (Apple Watch, all good, luteal phase shared), Leo (phone only: no status) and Maria (quiet, a day ahead).
final class FamilyBoardTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        // Fixtures added since the last `xcodegen generate` aren't in the bundle yet; read those next to this file.
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try XCTUnwrap(try? Data(contentsOf: url), "missing fixture \(name).json")
    }

    private func board() throws -> FamilyBoard { try JSONDecoder().decode(FamilyBoard.self, from: fixture("family")) }

    private func member(_ json: String) throws -> FamilyMember { try JSONDecoder().decode(FamilyMember.self, from: Data(json.utf8)) }

    func testDecodesTheBoard() throws {
        let b = try board()
        XCTAssertTrue(b.sharing)
        XCTAssertEqual(b.today, "2026-10-17")
        XCTAssertEqual(b.members.map(\.name), ["Sam", "Ana", "Leo", "Maria"])
        let sam = b.members[0]
        XCTAssertEqual(sam.devices, ["whoop", "iphone"])
        XCTAssertEqual(sam.readiness?.kind, "recovery")
        XCTAssertEqual(sam.readiness?.usual, 68)
        XCTAssertEqual(sam.restingHr?.status, "normal")
        XCTAssertEqual(sam.steps?.source, "whoop")
        XCTAssertNil(sam.steps?.asOfHour)
        XCTAssertEqual(sam.avatarKey, "1760700000000", "an integer in the avatar URL, never 1.7607e+12")
        XCTAssertNil(sam.cyclePhase)
        let ana = b.members[1]
        XCTAssertEqual(ana.readiness?.metric, "hrv_sdnn")
        XCTAssertEqual(ana.cyclePhase, "luteal")
        XCTAssertNil(ana.avatarKey)
        let leo = b.members[2]
        XCTAssertNil(leo.status, "phone only: nothing to compare")
        XCTAssertNil(leo.readiness)
        XCTAssertEqual(leo.sleep?.inBed, true)
        XCTAssertEqual(leo.steps?.usualByNow, 7420)
        let maria = b.members[3]
        XCTAssertEqual(maria.status, "quiet")
        XCTAssertEqual(maria.quietSince, "2026-10-13")
        XCTAssertNil(maria.sleep)
        XCTAssertNil(maria.steps)

        let off = try JSONDecoder().decode(FamilyBoard.self, from: Data(#"{"sharing":false}"#.utf8))
        XCTAssertFalse(off.sharing)
        XCTAssertNil(off.today)
        XCTAssertTrue(off.members.isEmpty)
    }

    func testYouComeFirst() throws {
        let b = try board()
        XCTAssertEqual(b.members.filter(\.isYou).map(\.id), ["u1"])
        XCTAssertTrue(b.members.first?.isYou ?? false, "the server puts you first")
        XCTAssertEqual(b.members.map(FamilyText.name), ["Sam", "Ana", "Leo", "Maria"])
    }

    func testHowTheyStandReadsLikeTheWeb() throws {
        XCTAssertEqual(try board().members.map(FamilyText.standing),
                       ["Recovery below your usual", "Within their usual", "Heart readings need a watch or WHOOP", "Last data was 5 days ago"])
        func standing(_ rest: String, you: Bool = false) throws -> String? {
            FamilyText.standing(try member(#"{"id":"a","name":"Ana","isYou":\#(you),"today":"2026-10-17",\#(rest)}"#))
        }
        // Fresh phone data, but nothing from a watch or WHOOP since Monday.
        XCTAssertEqual(try standing(#""status":"quiet","latestDataDate":"2026-10-17","quietSince":"2026-10-12""#), "Last watch or WHOOP data was 5 days ago")
        XCTAssertEqual(try standing(#""status":"quiet","latestDataDate":"2026-10-16","quietSince":"2026-10-16""#), "Last data was yesterday")
        XCTAssertEqual(try standing(#""status":"quiet","latestDataDate":null,"quietSince":null"#), "No data yet")
        XCTAssertEqual(try standing(#""status":"learning""#), "No usual yet")
        XCTAssertEqual(try standing(#""status":"good""#, you: true), "Within your usual")
        XCTAssertEqual(try standing(#""status":"off","reasons":["resting_hr"]"#), "Resting heart rate above their usual")
        XCTAssertEqual(try standing(#""status":"check","reasons":["hrv","resting_hr","sleep"]"#, you: true),
                       "Heart rate variability and sleep below and resting heart rate above your usual")
    }

    /// The web's own words, next to the app: a change there shows here.
    func testTheWordsAreTheWebsOwn() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let web = try? String(contentsOf: url.appendingPathComponent("src/pages/Family.tsx"), encoding: .utf8),
              let app = try? String(contentsOf: url.appendingPathComponent("ios/HealthOSSync/Dashboard/FamilyScreen.swift"), encoding: .utf8) else { throw XCTSkip("the sources aren't next to the app") }
        for words in ["No one else is sharing yet", "Other people with an account here show up once they share.", "Invite someone",
                      "Each person is compared only with their own last 30 days. A reading outside someone's usual can be a reason to check in with them.",
                      "Everyone chooses what they share. ", "Change what you share", "This person isn't on the Family board right now.", "Everyone",
                      "Heart readings need a watch or WHOOP", "No data yet", "the night before last", "None for last night", "None yet today",
                      "So far today, since waking", "So far today", ", usually about ", "Active energy", "Time in bed", "Last 30 days",
                      "Nothing recorded in the last 30 days", "This is what the others on the board can see. ", "own average over the 30 days before. ",
                      "Open your full dashboard", "Family is off", "You don't see anyone, and nobody sees you.",
                      "Everyone who shares sees each other's sleep last night, recovery or heart rate variability, steps today, resting heart rate and training load, the last 30 days of each, and how they compare with their usual.",
                      "Turn on sharing", "Couldn't check for changes. ", "Period", "Follicular phase", "Luteal phase", "Demo data"] {
            XCTAssertTrue(web.contains(words), "web: \(words)")
            XCTAssertTrue(app.contains(words), "app: \(words)")
        }
    }

    func testAnUnknownStatusOrFieldDoesNotBreakTheBoard() throws {
        let odd = try member(#"""
        {"id":"x","name":"Kai","isYou":false,"today":"2026-10-17","status":"resting","devices":["whoop","ring",3],
         "reasons":["sleep","stress"],"cyclePhase":"ovulation","readiness":{"kind":"readiness_v2","value":3},
         "sleep":"unexpected","avatar":"soon","steps":{"value":1200,"source":"apple","asOfHour":8,"usualByNow":2950},"somethingNew":true}
        """#)
        XCTAssertEqual(odd.status, "resting", "kept as a string")
        XCTAssertNil(FamilyText.standing(odd), "nothing for a status the app doesn't know")
        XCTAssertEqual(odd.devices, ["whoop", "ring"])
        XCTAssertEqual(FamilyText.fresh(odd, today: "2026-10-17"), "WHOOP")
        XCTAssertEqual(FamilyText.outside(odd), ["sleep"])
        XCTAssertNil(FamilyText.phase(odd.cyclePhase), "only period, follicular or luteal, ever")
        XCTAssertNil(odd.sleep)
        XCTAssertNil(odd.avatar)
        let r = FamilyReading.of(odd)
        XCTAssertEqual(r.map(\.name), ["Sleep", "Recovery", "Resting heart rate", "Steps"])
        XCTAssertNil(r[1].value, "a kind the app doesn't know isn't shown as another")
        XCTAssertEqual(r[3].note, "So far, by \(DayMath.hourLabel(9)), usually about 3,000", "2,950 rounds half up to 3,000, as on the web")
        // Off, for a reason only a newer app knows.
        let newer = try member(#"{"id":"n","name":"N","isYou":false,"today":"2026-10-17","status":"off","reasons":["stress"]}"#)
        XCTAssertEqual(FamilyText.standing(newer), "Outside their usual")

        // A member without an id drops only itself.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("family")) as? [String: Any])
        var members = try XCTUnwrap(json["members"] as? [Any])
        members.insert(["name": "No id"], at: 1)
        members.append("unexpected")
        json["members"] = members
        json["somethingNew"] = [1, 2]
        let b = try JSONDecoder().decode(FamilyBoard.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(b.members.map(\.id), ["u1", "u2", "u3", "u4"])
    }

    func testTheRowReadsLikeTheWeb() throws {
        let b = try board()
        let (sam, ana, leo, maria) = (b.members[0], b.members[1], b.members[2], b.members[3])
        XCTAssertEqual(FamilyText.fresh(sam, today: "2026-10-17"), "WHOOP and iPhone, last data today")
        XCTAssertEqual(FamilyText.fresh(leo, today: "2026-10-17"), "iPhone, last data today", "its own small i")
        XCTAssertEqual(FamilyText.fresh(maria, today: "2026-10-17"), "Apple Watch. It's Sunday there", "quiet: the line above says when")
        XCTAssertEqual(FamilyText.fresh(try member(#"{"id":"n","name":"New","isYou":false,"today":"2026-10-17","devices":[]}"#), today: "2026-10-17"), "")
        XCTAssertEqual(FamilyText.phase(ana.cyclePhase), "Luteal phase")
        XCTAssertNil(FamilyText.phase(sam.cyclePhase))
        XCTAssertEqual(FamilyText.initial("ana"), "A")
        XCTAssertEqual(FamilyText.initial(""), "·")

        func row(_ m: FamilyMember) -> [String] { FamilyReading.of(m).map { "\($0.name)|\($0.said($0.value))|\($0.note)|\($0.outside)" } }
        XCTAssertEqual(row(sam), ["Sleep|6h 24m|Usual 7h 30m|false", "Recovery|41%|Usual 68%|true", "Resting heart rate|57 bpm|Usual 55 bpm|false",
                                  "Steps|5,234|So far today, since waking|false", "Strain|6.1 of 21|So far today|false"])
        XCTAssertEqual(row(ana), ["Sleep|7h 12m|Usual 7h 00m|false", "Heart rate variability|48 ms|Usual 45 ms|false", "Resting heart rate|52 bpm|Usual 56 bpm|false",
                                  "Steps|8,120|So far, by \(DayMath.hourLabel(16))|false", "Active energy|380 kcal|So far today|false"])
        XCTAssertEqual(row(leo), ["Time in bed|7h 54m|From the iPhone|false", "Heart rate variability|—||false", "Resting heart rate|—||false",
                                  "Steps|9,800|So far, by \(DayMath.hourLabel(17)), usually about 7,400|false", "Active energy|260 kcal|So far today|false"])
        XCTAssertEqual(FamilyReading.of(leo).prefix(4).filter(\.known).map(\.name), ["Time in bed", "Steps"], "one with nothing in the 30 days isn't shown")
        // Nothing today: the last of the 30 days, with its day, and no usual to go with it.
        XCTAssertEqual(row(maria), ["Sleep|—|None for last night|false", "Heart rate variability|41 ms|5 days ago|false", "Resting heart rate|59 bpm|5 days ago|false",
                                    "Steps|—|None yet today|false"])

        func sleep(_ json: String, history: String = "") throws -> String {
            FamilyReading.of(try member(#"{"id":"s","name":"S","isYou":false,"today":"2026-10-17","sleep":\#(json)\#(history)}"#))[0].note
        }
        XCTAssertEqual(try sleep(#"{"hours":7.1,"date":"2026-10-16","usual":7.0,"inBed":false}"#), "The night before last, usual 7h 00m")
        XCTAssertEqual(try sleep(#"{"hours":8.6,"date":"2026-10-17","usual":null,"inBed":true}"#), "In bed, from the iPhone", "the phone filled in for a watch")
        XCTAssertEqual(try sleep(#"{"hours":7,"date":"2026-10-17","usual":null,"inBed":false}"#), "")
        let noHours = try member(#"{"id":"t","name":"T","isYou":false,"today":"2026-10-17","steps":{"value":300,"source":"apple","asOfHour":null,"usualByNow":null}}"#)
        XCTAssertEqual(FamilyReading.of(noHours)[3].note, "So far today")
    }

    // MARK: The last 30 days

    /// The fixture as an older server sends it: no history, and resting heart rate as a verdict only.
    private func olderBoard() throws -> FamilyBoard {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("family")) as? [String: Any])
        json["members"] = (json["members"] as? [[String: Any]])?.map { m -> [String: Any] in
            var m = m
            m["history"] = nil
            if var r = m["restingHr"] as? [String: Any] {
                r["value"] = nil
                r["usual"] = nil
                m["restingHr"] = r
            }
            return m
        }
        return try JSONDecoder().decode(FamilyBoard.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testDecodesTheirThirtyDays() throws {
        let b = try board()
        let (sam, ana, leo, maria) = (b.members[0], b.members[1], b.members[2], b.members[3])
        let h = try XCTUnwrap(sam.history)
        XCTAssertEqual(h.sleep?.inBed, false)
        XCTAssertEqual(h.sleep?.points.count, 10)
        XCTAssertEqual(h.sleep?.points.first, Point(date: "2026-10-08", value: 7.2), "oldest first")
        XCTAssertEqual(h.readiness?.kind, "recovery")
        XCTAssertEqual(h.readiness?.points.last?.value, 41)
        XCTAssertEqual(h.steps.map(\.value), [8200, 10400, 7600, 5234])
        XCTAssertEqual(h.restingHr.count, 5)
        XCTAssertEqual(h.load?.kind, "strain")
        XCTAssertEqual(sam.restingHr?.value, 57)
        XCTAssertEqual(sam.restingHr?.usual, 55)

        XCTAssertEqual(ana.history?.readiness?.kind, "hrv_sdnn")
        XCTAssertEqual(ana.history?.load?.kind, "energy")
        XCTAssertEqual(leo.history?.sleep?.inBed, true, "phone only: time in bed, marked as such")
        XCTAssertNil(leo.history?.readiness, "null on the wire")
        XCTAssertEqual(leo.history?.restingHr, [])
        XCTAssertNil(maria.history?.load)
        XCTAssertEqual(maria.history?.steps, [])
    }

    func testAnOlderServerStillShowsTheRow() throws {
        let b = try olderBoard()
        XCTAssertEqual(b.members.map(\.name), ["Sam", "Ana", "Leo", "Maria"])
        for m in b.members {
            XCTAssertNil(m.history)
            XCTAssertTrue(FamilyReading.of(m).allSatisfy(\.points.isEmpty), "nothing to chart without history")
        }
        XCTAssertEqual(b.members[0].restingHr?.status, "normal")
        // A verdict without its number isn't a reading.
        XCTAssertEqual(FamilyReading.of(b.members[0]).filter(\.known).map(\.name), ["Sleep", "Recovery", "Steps"])
        XCTAssertTrue(FamilyReading.of(b.members[3]).filter(\.known).isEmpty)
    }

    func testOddHistoryDropsOnlyTheOddPart() throws {
        let m = try member(#"""
        {"id":"x","name":"Kai","isYou":false,"today":"2026-10-17","devices":[],
         "history":{"sleep":"unexpected","readiness":{"kind":"readiness_v3","points":[{"date":"2026-10-16","value":5},{"date":"2026-10-17","value":6}]},
                    "steps":[{"date":"2026-10-16","value":"many"},{"date":"2026-10-17","value":4000},{"date":"17 Oct","value":1},{"value":3}],
                    "restingHr":null,"load":{"points":[{"date":"2026-10-17","value":3}]},"somethingNew":[1]}}
        """#)
        let h = try XCTUnwrap(m.history, "one odd part doesn't lose the rest")
        XCTAssertNil(h.sleep)
        XCTAssertEqual(h.readiness?.kind, "readiness_v3", "kept as a string")
        XCTAssertEqual(h.steps.map(\.date), ["2026-10-17", "17 Oct"], "unreadable points drop themselves")
        XCTAssertEqual(FamilyReading.clean(h.steps).map(\.date), ["2026-10-17"], "and a date that isn't a day never reaches a chart")
        XCTAssertEqual(h.restingHr, [])
        XCTAssertNil(h.load, "no kind: nothing to say what it is")
        let r = FamilyReading.of(m)
        XCTAssertEqual(r.map(\.name), ["Sleep", "Heart rate variability", "Resting heart rate", "Steps"])
        XCTAssertTrue(r[1].points.isEmpty, "not drawn: the app doesn't know that kind")

        let noInBed = try member(#"{"id":"y","name":"Y","isYou":false,"today":"2026-10-17","history":{"sleep":{"points":[{"date":"2026-10-17","value":7}]}}}"#)
        XCTAssertEqual(noInBed.history?.sleep?.inBed, false)
        XCTAssertEqual(noInBed.history?.steps, [])
        let notAnObject = try member(#"{"id":"z","name":"Z","isYou":false,"today":"2026-10-17","history":"soon"}"#)
        XCTAssertNil(notAnObject.history)
        // A day that can't be read (lenient decoding allows "") never crashes the date maths.
        let noToday = try member(#"{"id":"w","name":"W","isYou":false,"today":"","history":{"restingHr":[{"date":"2026-10-12","value":60},{"date":"2026-10-13","value":61}]}}"#)
        XCTAssertEqual(FamilyReading.of(noToday)[2].points.count, 2)
        XCTAssertEqual(FamilyReading.of(noToday)[2].note, "2026-10-13")
    }

    func testRecoveryOrVariabilityFallsBackToTheThirtyDays() throws {
        // No reading today: the 30 days say which it is, before the devices do.
        func name(_ devices: String, _ readiness: String) throws -> String {
            FamilyReading.of(try member(#"{"id":"r","name":"R","isYou":false,"today":"2026-10-17","devices":["\#(devices)"],"readiness":null,"history":{"readiness":\#(readiness)}}"#))[1].name
        }
        XCTAssertEqual(try name("watch", #"{"kind":"recovery","points":[]}"#), "Recovery")
        XCTAssertEqual(try name("whoop", #"{"kind":"hrv_rmssd","points":[]}"#), "Heart rate variability")
        XCTAssertEqual(try name("whoop", "null"), "Recovery")
        XCTAssertEqual(try name("watch", "null"), "Heart rate variability")
    }

    func testThePersonPagesTableHoldsEveryLane() throws {
        let b = try board()
        let sam = FamilyReading.of(b.members[0]).filter { !$0.points.isEmpty }
        XCTAssertEqual(sam.map(\.total), [false, false, false, true, true], "levels are lines, the day's totals bars")
        let table = FamilyReading.table(sam, today: "2026-10-17")
        XCTAssertEqual(table.columns, ["Day", "Sleep", "Recovery", "Resting heart rate", "Steps", "Strain"])
        XCTAssertEqual(table.rows.count, 10, "every day any of them has")
        XCTAssertEqual(table.rows.last, [Fmt.day("2026-10-17", "EEEMMMd"), "6h 24m", "41%", "57 bpm", "5,234 so far", "6.1 of 21 so far"])
        XCTAssertEqual(table.rows.first, [Fmt.day("2026-10-08", "EEEMMMd"), "7h 12m", "", "", "", ""])
        XCTAssertEqual(FamilyReading.of(b.members[2]).filter { !$0.points.isEmpty }.map(\.name), ["Time in bed", "Steps", "Active energy"])
        XCTAssertEqual(sam[0].tick(8, 2), "8h")
        XCTAssertEqual(sam[1].tick(50, 25), "50%")
        XCTAssertEqual(sam[3].tick(12_000, 4000), "12K")
    }

    func testThePersonPagesFoot() throws {
        let b = try board()
        XCTAssertEqual(String(FamilyText.foot(b.members[0]).characters),
                       "This is what the others on the board can see. Usual is your own average over the 30 days before. Open your full dashboard")
        XCTAssertEqual(String(FamilyText.foot(b.members[1]).characters), "Only what Ana shares is here. Usual is their own average over the 30 days before. ")
        XCTAssertEqual(String(FamilyText.foot(b.members[3]).characters), "Only what Maria shares is here. ", "nothing compared with a usual")
        // A name is only a name, whatever is typed in it.
        let odd = try member(#"{"id":"o","name":"[x](healthos://admin)","isYou":false,"today":"2026-10-17"}"#)
        XCTAssertTrue(FamilyText.foot(odd).runs.allSatisfy { $0.link == nil })
    }

    func testStatusCarriesTheFamilySettings() throws {
        let old = try JSONDecoder().decode(ServerStatus.self, from: fixture("status"))
        XCTAssertNil(old.settings?.familySharing, "older servers don't name it: unknown, not off")
        let json = #"{"settings":{"name":"Sam","cycleTracking":true,"familySharing":true,"shareCyclePhase":false,"familyNoticeSeen":false}}"#
        let new = try JSONDecoder().decode(ServerStatus.self, from: Data(json.utf8))
        XCTAssertEqual(new.settings?.familySharing, true)
        XCTAssertEqual(new.settings?.shareCyclePhase, false)
        XCTAssertEqual(new.settings?.familyNoticeSeen, false)
    }
}

/// What the Family tab shows as sharing, sessions and the server change. Only the synchronous steps the network calls
/// end in are driven here (`apply(status:)`, `receiveFamily`, `signedIn`), so nothing is sent anywhere.
@MainActor
final class FamilyStateTests: XCTestCase {
    private func board(sharing: Bool = true) throws -> FamilyBoard {
        if !sharing { return try JSONDecoder().decode(FamilyBoard.self, from: Data(#"{"sharing":false}"#.utf8)) }
        let url = Bundle(for: Self.self).url(forResource: "family", withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/family.json")
        return try JSONDecoder().decode(FamilyBoard.self, from: Data(contentsOf: url))
    }

    /// A status as the server sends it. No cycleTracking, so applying it leaves the app's settings alone.
    private func status(sharing: Bool?, noticeSeen: Bool? = nil) throws -> ServerStatus {
        var settings: [String: Any] = ["name": "Sam"]
        if let sharing { settings["familySharing"] = sharing }
        if let noticeSeen { settings["familyNoticeSeen"] = noticeSeen }
        return try JSONDecoder().decode(ServerStatus.self, from: JSONSerialization.data(withJSONObject: ["settings": settings]))
    }

    /// Signed in on a server with accounts, sharing on, the fixture board on screen and Sam's photo loaded.
    private func sharingDashboard() throws -> Dashboard {
        let d = Dashboard()
        d.authMode = "required"
        d.signedIn()
        d.apply(status: try status(sharing: true, noticeSeen: false))
        d.receiveFamily(try board())
        d.rememberFamilyAvatar(Data([1, 2, 3]), id: "u1", version: "1760700000000")
        XCTAssertEqual(d.familyAvatarCache.count, 1)
        XCTAssertEqual(describe(d.familyDisplay), "board")
        return d
    }

    private func describe(_ display: FamilyDisplay) -> String {
        switch display {
        case .needsAccounts: "needsAccounts"
        case .sharingOff: "sharingOff"
        case .board(let b): b.sharing ? "board" : "board(sharing off)"
        case .missing: "missing"
        case .failed(let e): "failed: \(e)"
        case .unavailable(let m): "unavailable: \(m)"
        case .loading: "loading"
        }
    }

    func testTurningSharingOffShowsNoOneEvenWhenTheReadAfterFails() throws {
        let d = try sharingDashboard()
        // setFamilySharing(false): the PUT answers with the new status, then the board is read again. The status alone
        // must clear the board, since that read may fail (offline) and a failed read keeps what's on screen.
        d.apply(status: try status(sharing: false))
        XCTAssertNil(d.familyBoard, "nobody from the old board")
        XCTAssertTrue(d.familyAvatarCache.isEmpty, "other people's photos go too")
        XCTAssertNil(d.familyReadAt, "the next look reads it again, not 30 seconds later")
        XCTAssertEqual(describe(d.familyDisplay), "sharingOff")
        XCTAssertTrue(d.familyAvailable, "the tab stays, saying sharing is off")

        // A photo that was on its way lands after that: shown to no one and not kept.
        d.rememberFamilyAvatar(Data([1]), id: "u1", version: "1760700000000")
        XCTAssertTrue(d.familyAvatarCache.isEmpty)

        // The read after it fails: still nobody, and no error over the sharing-off screen.
        XCTAssertEqual(describe(FamilyDisplay.resolve(authMode: "required", phase: .ready, sharing: false, board: nil, missing: false, error: "Can't reach the server.")), "sharingOff")
    }

    func testSharingTurnedOffElsewhereHidesACachedBoard() throws {
        // Turned off on the web: a status refresh says so while a board from before is still cached (or a read that
        // started earlier lands late). The setting wins.
        let cached = try board()
        XCTAssertEqual(describe(FamilyDisplay.resolve(authMode: "required", phase: .ready, sharing: false, board: cached, missing: false, error: nil)), "sharingOff")
        XCTAssertEqual(describe(FamilyDisplay.resolve(authMode: "required", phase: .ready, sharing: false, board: cached, missing: false, error: "offline")), "sharingOff")

        let d = try sharingDashboard()
        d.apply(status: try status(sharing: false)) // the next refreshIfChanged(includeStatus:) or load
        XCTAssertNil(d.familyBoard)
        XCTAssertEqual(describe(d.familyDisplay), "sharingOff")
    }

    func testTurningSharingBackOnWaitsForTheBoard() throws {
        let d = try sharingDashboard()
        d.apply(status: try status(sharing: false))
        d.receiveFamily(try board(sharing: false))
        XCTAssertEqual(describe(d.familyDisplay), "sharingOff")
        // Turned on: the "off" board is from before, so it goes; Settings says on, and the tab doesn't say off.
        d.apply(status: try status(sharing: true))
        XCTAssertNil(d.familyBoard)
        XCTAssertEqual(describe(d.familyDisplay), "loading")
        XCTAssertEqual(describe(FamilyDisplay.resolve(authMode: "required", phase: .ready, sharing: true, board: nil, missing: false, error: "offline")), "failed: offline")
        d.receiveFamily(try board())
        XCTAssertEqual(describe(d.familyDisplay), "board")
    }

    func testAnUnchangedOrUnnamedSettingKeepsTheBoard() throws {
        let d = try sharingDashboard()
        let readAt = d.familyReadAt
        d.apply(status: try status(sharing: true))
        XCTAssertNotNil(d.familyBoard)
        XCTAssertEqual(d.familyReadAt, readAt)
        XCTAssertEqual(d.familyAvatarCache.count, 1)
        // A server whose status doesn't name the setting: the board decides.
        d.apply(status: try status(sharing: nil))
        XCTAssertNotNil(d.familyBoard)
        XCTAssertEqual(describe(d.familyDisplay), "board")
        XCTAssertEqual(describe(FamilyDisplay.resolve(authMode: "required", phase: .ready, sharing: nil, board: try board(sharing: false), missing: false, error: nil)), "sharingOff")
    }

    func testANewSessionStartsWithNoneOfTheLastPersonsFamilyState() throws {
        let d = try sharingDashboard()
        d.hideFamilyNotice()
        XCTAssertFalse(d.showsFamilyNotice)
        // The session ends without a sign-out (expired, password reset): a 401 only asks for sign-in again.
        d.phase = .signIn
        // Someone else signs in (signIn and join both end here).
        d.signedIn()
        XCTAssertEqual(d.phase, .ready)
        XCTAssertNil(d.familyBoard, "not the last person's board, with them as \"(you)\"")
        XCTAssertTrue(d.familyAvatarCache.isEmpty)
        XCTAssertNil(d.familyReadAt)
        XCTAssertNil(d.familyError)
        XCTAssertFalse(d.familyMissing)
        // Their status arrives with the load: their own one-time notice shows.
        d.apply(status: try status(sharing: true, noticeSeen: false))
        XCTAssertTrue(d.showsFamilyNotice)
        XCTAssertEqual(describe(d.familyDisplay), "loading")
    }

    func testAPersonPageShowsOnlyWhoTheBoardShows() throws {
        let d = try sharingDashboard()
        XCTAssertEqual(d.familyPerson("u2").member?.name, "Ana")
        guard case .shown(_, let boardToday) = d.familyPerson("u4") else { return XCTFail("Maria is on the board") }
        XCTAssertEqual(boardToday, "2026-10-17", "the viewer's today, so her page says \"their Sun\"")

        // Ana stops sharing: the next read leaves her out, and her page says so.
        let url = Bundle(for: Self.self).url(forResource: "family", withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/family.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["members"] = (json["members"] as? [[String: Any]])?.filter { $0["id"] as? String != "u2" }
        d.receiveFamily(try JSONDecoder().decode(FamilyBoard.self, from: JSONSerialization.data(withJSONObject: json)))
        guard case .notOnBoard = d.familyPerson("u2") else { return XCTFail("Ana isn't on the board any more") }
        XCTAssertNotNil(d.familyPerson("u3").member)

        // Asked to sign in again: the board goes from memory too, so no page shows from it.
        d.phase = .signIn
        XCTAssertNil(d.familyBoard)
        guard case .noBoard = d.familyPerson("u3") else { return XCTFail("nothing behind a sign-in screen") }

        // Back in, the board read again, then sharing goes off: no one's page either.
        d.phase = .ready
        d.apply(status: try status(sharing: true))
        d.receiveFamily(try board())
        XCTAssertNotNil(d.familyPerson("u3").member)
        d.apply(status: try status(sharing: false))
        guard case .noBoard = d.familyPerson("u3") else { return XCTFail("sharing off shows no one") }
    }

    func testTheNoticeShowsOnceMoreAndStaysDismissed() throws {
        // The server now keeps "seen" as version 2, so everyone who dismissed the old note gets false and sees it again.
        let d = Dashboard()
        d.authMode = "required"
        d.signedIn()
        d.apply(status: try status(sharing: true, noticeSeen: false))
        XCTAssertTrue(d.showsFamilyNotice)

        // "Got it": gone at once, before the PUT answers.
        d.hideFamilyNotice()
        XCTAssertFalse(d.showsFamilyNotice)
        // The PUT's answer says seen.
        d.apply(status: try status(sharing: true, noticeSeen: true))
        XCTAssertFalse(d.showsFamilyNotice)
        // A status read that started before the PUT lands late: still gone.
        d.apply(status: try status(sharing: true, noticeSeen: false))
        XCTAssertFalse(d.showsFamilyNotice)
        // Next launch, with the server saying seen: not shown.
        let next = Dashboard()
        next.authMode = "required"
        next.signedIn()
        next.apply(status: try status(sharing: true, noticeSeen: true))
        XCTAssertFalse(next.showsFamilyNotice)
        // Not while sharing is off.
        next.apply(status: try status(sharing: false, noticeSeen: false))
        XCTAssertFalse(next.showsFamilyNotice)

        // What "Got it" sends: a JSON true, which is what the server stores version 2 for (it checks === true).
        let body = try JSONSerialization.data(withJSONObject: ["familyNoticeSeen": true])
        XCTAssertEqual(String(decoding: body, as: UTF8.self), #"{"familyNoticeSeen":true}"#)
    }

    func testAnUnavailableServerSaysSoInsteadOfSpinning() throws {
        // Offline at launch, with a status cached from when it worked but no summary: the tab shows, but nothing will
        // be read until the server can be reached.
        let d = Dashboard()
        d.status = try status(sharing: true)
        d.authMode = "required"
        d.phase = .unavailable("Can't reach health.example.com.")
        XCTAssertTrue(d.familyAvailable)
        XCTAssertEqual(describe(d.familyDisplay), "unavailable: Can't reach health.example.com.")
        // Still starting: a spinner is right, start() is on its way.
        d.phase = .starting
        XCTAssertEqual(describe(d.familyDisplay), "loading")
        // Without sign-in at all, the board isn't offered.
        d.authMode = "open"
        XCTAssertEqual(describe(d.familyDisplay), "needsAccounts")
    }

    func testTheBoardShowsOnlyWhatSharingDescribes() throws {
        // Sharing's words: "sleep last night, recovery or heart rate variability, steps today, resting heart rate and
        // training load". The cycle phase shows only when the server sends one.
        for m in try board().members {
            let shared = ["Sleep", "Time in bed", "Recovery", "Heart rate variability", "Resting heart rate", "Steps", "Strain", "Active energy"]
            XCTAssertTrue(FamilyReading.of(m).allSatisfy { shared.contains($0.name) })
            XCTAssertEqual(FamilyText.phase(m.cyclePhase) != nil, m.id == "u2")
        }
    }
}

/// A person's row and page at phone width (375pt, the SE and mini) across Dynamic Type sizes. Members have no photo, so no
/// avatar is fetched.
@MainActor
final class FamilyLayoutTests: XCTestCase {
    private func member(phase: Bool = true, demo: Bool = true) throws -> FamilyMember {
        let json = """
        {"id":"u1","name":"Gabriela","isYou":true,"demo":\(demo),"today":"2026-10-17","avatar":null,"devices":["whoop","watch"],
         "latestDataDate":"2026-10-17","quietSince":null,"status":"check","reasons":["hrv","sleep"],
         "sleep":{"hours":5.1,"date":"2026-10-16","usual":7.4,"inBed":false},"readiness":{"kind":"recovery","value":100,"date":"2026-10-17","usual":null},
         "steps":{"value":123456,"source":"apple","asOfHour":23,"usualByNow":18800}\(phase ? #","cyclePhase":"follicular""# : "")}
        """
        return try JSONDecoder().decode(FamilyMember.self, from: Data(json.utf8))
    }

    private let sizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility1, .accessibility2]

    private func fit(_ view: some View, width: CGFloat, _ size: DynamicTypeSize) -> CGSize {
        let host = UIHostingController(rootView: view.environment(Dashboard()).environment(\.dynamicTypeSize, size))
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    func testTheBoardFitsAPhoneAtEveryTextSize() throws {
        let board = FamilyBoard(sharing: true, today: "2026-10-17", members: [try member()])
        for size in sizes + [.accessibility5] {
            let s = fit(VStack { FamilyBoardView(board: board) }.padding(16), width: 375, size)
            XCTAssertLessThanOrEqual(s.width, 375.5, "nothing runs off the screen at \(size)")
        }
    }

    func testAPersonsPageFitsAPhoneAtEveryTextSize() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(try member())) as? [String: Any])
        let week = (11...17).map { ["date": "2026-10-\($0)", "value": Double($0)] }
        json["history"] = ["sleep": ["inBed": false, "points": week], "readiness": ["kind": "recovery", "points": week], "steps": week, "restingHr": week,
                           "load": ["kind": "energy", "points": week]]
        json["restingHr"] = ["status": "high", "date": "2026-10-17", "value": 64, "usual": 55]
        let rich = try JSONDecoder().decode(FamilyMember.self, from: JSONSerialization.data(withJSONObject: json))
        for size in sizes + [.accessibility5] {
            let row = fit(FamilyRow(member: rich, today: "2026-10-17"), width: 311, size)
            XCTAssertLessThanOrEqual(row.width, 311.5, "nothing runs off the screen at \(size)")
            let page = fit(VStack { FamilyPersonPage(member: rich, today: "2026-10-17") }.padding(16), width: 375, size)
            XCTAssertLessThanOrEqual(page.width, 375.5, "nothing runs off the screen at \(size)")
        }
    }

    func testThePillsWrapBelowTheNameInsteadOfCuttingIt() throws {
        // "Gabriela (you)", "Follicular phase" and "Demo data" don't fit on one line beside the photo, so the pills take a
        // line of their own and the row grows by it.
        let withPills = fit(FamilyWho(member: try member(), today: "2026-10-17"), width: 290, .large).height
        let nameOnly = fit(FamilyWho(member: try member(phase: false, demo: false), today: "2026-10-17"), width: 290, .large).height
        XCTAssertGreaterThan(withPills, nameOnly + 10)
    }

    func testALongNameWrapsInsteadOfBeingCut() throws {
        // Too long for one line beside the photo at 375pt: the name takes a second line rather than ending in "…".
        func member(_ name: String) throws -> FamilyMember {
            try JSONDecoder().decode(FamilyMember.self, from: Data(#"{"id":"u9","name":"\#(name)","isYou":true,"today":"2026-10-17","devices":["watch"],"status":"check"}"#.utf8))
        }
        let long = try member("Maria Fernanda Gabriela Rodríguez")
        let short = try member("Ana")
        let longHeight = fit(FamilyWho(member: long, today: "2026-10-17"), width: 290, .large).height
        let shortHeight = fit(FamilyWho(member: short, today: "2026-10-17"), width: 311, .large).height
        let line = fit(Text("A").font(.app(.title)), width: 311, .large).height
        XCTAssertGreaterThanOrEqual(longHeight, shortHeight + line - 1)
    }
}

/// The board and a person's page against the made-up server, in every Duo state, read by someone who tracks their own
/// cycle and food.
@MainActor
final class FamilyDuoTests: MadeUpCase {
    private var reader: Dashboard!

    override func setUp() async throws {
        try await super.setUp()
        MadeUp.answers["/api/family"] = try MadeUp.fixture("family")
        reader = try dashboard(["familySharing": true, "cycleTracking": true, "nutrition": true, "nutritionNumbers": "all"])
        // The page itself reads only while the app is in front, which a test's window isn't.
        await reader.loadFamily()
        XCTAssertEqual(reader.familyBoard?.members.count, 4)
    }

    private func page(_ view: some View) -> some View { onPage(view, reader) }

    func testDraws() async throws {
        try await draw("family", still: false) { page(FamilyScreen()) }
        try await draw("family-person", still: false) { page(FamilyPersonScreen(id: "u2")) }
    }

    func testNothingTappableOnTheFold() async throws {
        try await keepsOffTheFold { page(FamilyScreen()) }
        try await keepsOffTheFold { page(FamilyPersonScreen(id: "u2")) }
    }

    /// Food and the journal are on nobody's row or page; a cycle phase only on the one who shares hers.
    func testShowsNothingPrivate() async throws {
        let people = try JSONDecoder().decode(FamilyBoard.self, from: MadeUp.fixture("family")).members
        for id in [nil] + people.map({ Optional($0.id) }) {
            let host = try await host(page(Group { if let id { FamilyPersonScreen(id: id) } else { FamilyScreen() } }), as: .outer)
            defer { host.close() }
            let said = try await host.elements().flatMap { [$0.accessibilityLabel, $0.accessibilityValue] }.compactMap { $0 }.joined(separator: "\n").lowercased()
            XCTAssertTrue(said.contains(id == nil ? "resting heart rate" : id == "u3" ? "time in bed" : "sleep"), "\(id ?? "board"): \(said)")
            for word in ["food", "calorie", "protein", "nutrition", "journal", "mood", "period", "ovulat", "fertile", "cycle"] {
                XCTAssertFalse(said.contains(word), "\(id ?? "board") says \(word)")
            }
            XCTAssertEqual(said.contains("luteal phase"), id == nil || id == "u2", id ?? "board")
        }
    }
}
