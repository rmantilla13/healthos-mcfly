import SwiftUI
import XCTest
@testable import HealthOSSync

/// Search: its catalogue against the web's (shared/search.ts), who sees what, how a query matches (the cases of
/// test/search.test.ts) and where a result goes.
@MainActor
final class SearchTests: XCTestCase {
    private let all: Set<SearchItem.Need> = [.cycle, .nutrition, .amounts, .family, .admin]

    private func flat(_ q: String, _ access: Set<SearchItem.Need>? = nil) -> [String] {
        SearchCatalogue.rank(q, SearchCatalogue.items(access ?? all)).flatMap(\.items).map(\.id)
    }

    /// Every entry, word for word and in the web's order, with the same place, words and needs.
    func testTheCatalogueIsTheWebs() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("shared/search.ts")
        guard let web = try? String(contentsOf: url, encoding: .utf8) else { throw XCTSkip("shared/search.ts isn't next to the app") }
        let lines = web.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let rows = lines.filter { $0.hasPrefix("{ id: '") && $0.contains("group: '") }
        XCTAssertEqual(rows.count, SearchCatalogue.all.count)
        let places = ["#/body?tab=activity": "ACTIVITY", "#/body?tab=metabolism": "MEASUREMENTS", "#/vitals": "VITALS"]
        for (row, item) in zip(rows, SearchCatalogue.all) {
            XCTAssertTrue(row.hasPrefix("{ id: '\(item.id)', group: '\(item.group)', label: '\(item.label)'"), "\(item.id) in \(row)")
            let shared = places[item.to] ?? "-"
            XCTAssertTrue(row.contains("to: '\(item.to)'") || row.contains("...\(shared),") || row.contains("to: \(shared).to"), "\(item.id): \(item.to)")
            if let hint = item.hint, !row.contains("...") { XCTAssertTrue(row.contains("hint: '\(hint)'"), item.id) }
            let own = item.keywords.filter { !SearchCatalogue.markers.contains($0) || !row.contains("...MARKERS") }.map { "'\($0)'" }.joined(separator: ", ")
            XCTAssertTrue(row.contains("keywords: [\(own)\(row.contains("...MARKERS") ? ", ...MARKERS" : "")]"), "\(item.id): \(own)")
            XCTAssertEqual(row.contains("needs: '"), item.needs != nil, item.id)
            if let needs = item.needs { XCTAssertTrue(row.contains("needs: '\(needs)'"), item.id) }
        }
        for (place, name) in places {
            let hint = SearchCatalogue.all.first { $0.group == .metrics && $0.to == place }?.hint ?? ""
            XCTAssertTrue(web.contains("const \(name) = { hint: '\(hint)', to: '\(place)' };"), name)
        }
        XCTAssertTrue(web.contains(SearchCatalogue.markers.prefix(13).map { "'\($0)'" }.joined(separator: ", ")))
        for marker in SearchCatalogue.markers { XCTAssertTrue(web.contains("'\(marker)'"), marker) }
        XCTAssertTrue(SearchCatalogue.all.first { $0.id == "metric.labs" }?.keywords.suffix(SearchCatalogue.markers.count) ?? [] == SearchCatalogue.markers[...])
    }

    func testOnlyWhatThisPersonCanOpen() {
        let base = SearchCatalogue.items([]).map(\.id)
        for id in ["page.cycle", "metric.cycle", "page.family", "page.admin", "tab.nutrition.log", "tab.nutrition.trends", "metric.protein", "metric.water", "metric.food"] {
            XCTAssertFalse(base.contains(id), id)
        }
        XCTAssertTrue(base.contains("page.nutrition"), "it explains itself while off")
        for q in ["admin", "cycle", "period", "family", "protein", "hydration", "log food"] {
            let found = flat(q, [])
            for id in ["page.admin", "page.cycle", "metric.cycle", "page.family", "metric.protein", "metric.water", "tab.nutrition.log"] {
                XCTAssertFalse(found.contains(id), "\(q): \(id)")
            }
        }
        XCTAssertEqual(flat("barcode", [.nutrition]).first, "tab.nutrition.log", "food can be logged with no amounts")
    }

    /// From the status: Family and Admin only signed in, amounts only with Nutrition on.
    func testAccessFollowsTheStatus() throws {
        func access(_ settings: String, role: String = "member", authMode: String = "required", phase: Dashboard.Phase = .ready) throws -> Set<SearchItem.Need> {
            let d = Dashboard()
            d.authMode = authMode
            d.phase = phase
            d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"user":{"id":"u","role":"\#(role)"},"settings":\#(settings)}"#.utf8)))
            return d.searchAccess
        }
        XCTAssertEqual(try access("{}"), [])
        let everything = #"{"cycleTracking":true,"nutrition":true,"nutritionNumbers":"calories","familySharing":true}"#
        XCTAssertEqual(try access(everything, role: "admin"), all)
        XCTAssertEqual(try access(everything), all.subtracting([.admin]))
        XCTAssertEqual(try access(everything, role: "admin", authMode: "open"), all.subtracting([.admin, .family]), "without sign-in there's only you")
        XCTAssertEqual(try access(everything, role: "admin", phase: .signIn), all.subtracting([.admin, .family]))
        XCTAssertEqual(try access(#"{"nutrition":true,"nutritionNumbers":"none"}"#), [.nutrition])
        XCTAssertEqual(try access(#"{"nutrition":false,"nutritionNumbers":"calories"}"#), [])
    }

    func testAMatchScoresByHowItMatches() {
        typealias S = SearchCatalogue
        XCTAssertEqual(S.normalize("VO₂ max"), "vo2 max")
        XCTAssertEqual(S.normalize("  Body · Cardiovascular "), "body cardiovascular")
        XCTAssertEqual(S.normalize("Café"), "cafe")
        for (q, text, score) in [("SLEEP", "Sleep", 100), ("vo2", "VO₂ max", 90), ("sle", "Sleep stages", 90), ("stag", "Sleep stages", 80),
                                 ("heart rest", "Resting heart rate", 80), ("rhr", "Resting heart rate", 70), ("hr", "Resting heart rate", 60),
                                 ("xygen", "Blood oxygen", 50), ("eep", "Sleep", 50), ("slp", "Sleep", 34), ("lep", "Sleep", 0), ("lp", "Sleep", 0),
                                 ("zzz", "Sleep", 0), ("", "Sleep", 0)] as [(String, String, Double)] {
            XCTAssertEqual(S.score(q, text), score, "\(q) in \(text)")
        }
    }

    func testTheBestResultComesFirst() {
        for (q, id) in [("ste", "metric.steps"), ("sleep", "page.sleep"), ("slp", "page.sleep"), ("hrv", "metric.hrv"), ("rhr", "metric.rhr"), ("vo2max", "metric.vo2"),
                        ("spo2", "metric.spo2"), ("blood sugar", "metric.glucose"), ("cholesterol", "metric.labs"), ("LDL", "metric.labs"), ("A1c", "metric.labs"),
                        ("unit", "action.units"), ("log food", "tab.nutrition.log"), ("scan", "tab.nutrition.log")] {
            XCTAssertEqual(flat(q).first, id, q)
        }
        XCTAssertTrue(Set(flat("hr")).isSuperset(of: ["metric.hrv", "metric.rhr", "metric.hr"]))
        let sections = SearchCatalogue.rank("body", SearchCatalogue.items(all))
        XCTAssertEqual(sections.first?.items.first?.id, "page.body")
        XCTAssertTrue(sections.dropLast().allSatisfy { $0.items.count <= 6 })
        XCTAssertEqual(sections.last?.items.last?.label, "Ask McFly about “body”")
        XCTAssertEqual(Set(sections.map(\.group)).count, sections.count)
        XCTAssertEqual(flat("qqxj"), ["action.ask"])
        XCTAssertEqual(SearchCatalogue.rank("   ", SearchCatalogue.items([])).map(\.group), [.pages, .actions])
    }

    /// Every entry opens the web's place, and a question goes into Ask McFly's box, never into the address.
    func testAResultOpensItsPlace() throws {
        let d = Dashboard()
        d.authMode = "required"
        d.phase = .ready
        let route = { (id: String) in SearchCatalogue.all.first { $0.id == id }?.route }
        XCTAssertEqual(route("page.home"), .home)
        XCTAssertEqual(route("tab.body.activity"), .activity)
        XCTAssertEqual(route("tab.nutrition.log"), AppRoute(.nutrition, query: ["compose": "1"]))
        XCTAssertEqual(route("action.journal"), AppRoute(.journal, query: ["new": "1"]))
        for item in SearchCatalogue.all where item.id != "page.home" { XCTAssertNotEqual(item.route.page, .home, item.id) }
        d.go(to: SearchCatalogue.ask("  my sleep last week "))
        XCTAssertEqual(d.mcfly.draft, "my sleep last week")
        XCTAssertEqual(d.request(for: .mcfly)?.route ?? .mcfly, .mcfly, "nothing typed in the address")
    }

    func testItFitsAPhoneAtEverySize() async throws {
        let d = Dashboard()
        d.authMode = "required"
        d.phase = .ready
        for size: DynamicTypeSize in [.large, .accessibility3] {
            let host = try await DuoHost(SearchScreen().environment(d), as: .outer, typeSize: size)
            defer { host.close() }
            let elements = try await host.elements()
            let labels = elements.compactMap(\.accessibilityLabel)
            XCTAssertTrue(labels.contains { $0.hasPrefix("Blood records") }, "\(size)")
            XCTAssertFalse(labels.contains { $0.hasPrefix("Admin") || $0.hasPrefix("Cycle") }, "\(size)")
            for e in elements { XCTAssertLessThanOrEqual(e.accessibilityFrame.maxX, host.window.bounds.maxX + 0.5, e.accessibilityLabel ?? "") }
        }
    }
}
