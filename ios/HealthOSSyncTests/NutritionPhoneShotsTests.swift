import SwiftUI
import UIKit
import XCTest
@testable import HealthOSSync

/// Nutrition on an iPhone that isn't a Duo, drawn whole (each tab's full height, in each choice of what to see), against a
/// stub server with made-up answers. Only with TEST_RUNNER_NUTRITION_PHONE_SHOTS=<folder>; skipped
/// otherwise.
@MainActor
final class NutritionPhoneShotsTests: XCTestCase {
    private var folder: URL!
    private var savedServer: String?
    private var server: AIStubServer!

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["NUTRITION_PHONE_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_NUTRITION_PHONE_SHOTS to a folder to draw Nutrition on a phone.")
        }
        folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        let totals = String(decoding: try fixture("nutrition-all"), as: UTF8.self)
        server = try await AIStubServer.start([
            "POST /api/nutrition/log/day": .json(200, NutritionMadeUp.dayJSON),
            "GET /api/nutrition/log": .json(200, NutritionMadeUp.logJSON),
            "GET /api/nutrition": .json(200, totals),
        ])
        Config.serverText = server.url.absoluteString
    }

    override func tearDown() async throws {
        server?.stop()
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    private func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try Data(contentsOf: url)
    }

    private func dashboard(on: Bool = true, numbers: String = "all") throws -> Dashboard {
        let d = Dashboard()
        d.phase = .ready
        let settings = on ? #"{"settings":{"nutrition":true,"nutritionNumbers":"\#(numbers)"}}"# : #"{"settings":{"nutrition":false}}"#
        d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(settings.utf8)))
        return d
    }

    /// Each view drawn at its whole height, 402 wide, light and dark, at the default size and AX5.
    func testEveryViewWhole() async throws {
        for tab in NutritionTab.allCases {
            for dark in [false, true] {
                for size: DynamicTypeSize in [.large, .accessibility5] {
                    try await draw(tab, dark: dark, size: size, height: size == .large ? 2400 : 5400)
                }
            }
        }
    }

    /// Nutrition off: the page that turns it on, whole.
    func testTheOffPage() async throws {
        for dark in [false, true] {
            for size: DynamicTypeSize in [.large, .accessibility5] {
                try await draw(.today, dark: dark, size: size, height: size == .large ? 1600 : 4000, off: true)
            }
        }
    }

    /// The two smaller choices of what to see, each with the answers the server gives it.
    func testTheSmallerChoices() async throws {
        for numbers in ["none", "no_energy"] {
            for tab in NutritionTab.allCases {
                try await serve(numbers: numbers, day: NutritionMadeUp.day(numbers))
                try await draw(tab, dark: false, size: .large, height: 2400, numbers: numbers, name: "\(tab.rawValue)-\(numbers)")
            }
        }
    }

    /// An estimate waiting to be checked.
    func testAnEstimateToCheck() async throws {
        try await serve(numbers: "all", day: NutritionMadeUp.reviewJSON)
        for dark in [false, true] {
            for size: DynamicTypeSize in [.large, .accessibility5] {
                try await draw(.today, dark: dark, size: size, height: size == .large ? 2400 : 5400, name: "review")
            }
        }
    }

    /// What a search found, and the dialog for one of them, which asks how much.
    func testASearch() async throws {
        let portions = [FoodResult.Portion(label: "100 g", values: ["energy_kcal": 539, "protein_g": 6.3, "carbs_g": 57.5, "fat_g": 30.9]), .init(label: "1 tablespoon (15 g)", values: ["energy_kcal": 81])]
        let foods = [FoodResult(ref: "off:3017620422003", name: "Hazelnut spread", brand: "Made-up Foods", source: "off", portions: portions),
                     FoodResult(ref: "off:3017620422004", name: "Hazelnuts, whole, roasted and lightly salted", brand: nil, source: "off", portions: portions)]
        let search = try JSONDecoder().decode(FoodSearch.self, from: JSONSerialization.data(withJSONObject: ["results": try JSONSerialization.jsonObject(with: JSONEncoder().encode(foods)), "notes": []]))
        let day = try JSONDecoder().decode(FoodLogDay.self, from: Data(NutritionMadeUp.dayJSON.utf8))
        for dark in [false, true] {
            for size: DynamicTypeSize in [.large, .accessibility5] {
                let d = try dashboard(), model = FoodDayModel()
                model.text = "hazelnut"
                model.found = (search, false)
                try await draw(ScrollView { AddFood(model: model, day: day, mode: .all, units: .metric, voice: nil, pick: .constant(nil), often: []).padding(16) }.background(Palette.page).environment(d),
                               dark: dark, size: size, height: size == .large ? 1000 : 2700, name: "found")
                try await draw(FoodEntrySheet(what: .food(foods[0], barcode: false), mode: .all, units: .metric, when: { FoodMoment(date: "2026-10-19", time: "12:00") }) {}.background(Palette.surface).environment(d),
                               dark: dark, size: size, height: size == .large ? 874 : 1800, name: "portion")
            }
        }
    }

    private func serve(numbers: String, day: String) async throws {
        server.stop()
        server = try await AIStubServer.start([
            "POST /api/nutrition/log/day": .json(200, day),
            "GET /api/nutrition/log": .json(200, NutritionMadeUp.logJSON),
            "GET /api/nutrition": .json(200, String(decoding: try fixture("nutrition-\(numbers.replacingOccurrences(of: "_", with: "-"))"), as: UTF8.self)),
        ])
        Config.serverText = server.url.absoluteString
    }

    private func draw(_ tab: NutritionTab, dark: Bool, size: DynamicTypeSize, height: CGFloat, off: Bool = false, numbers: String = "all", name: String? = nil) async throws {
        let d = try dashboard(on: !off, numbers: numbers)
        if tab != .today { d.open(AppRoute(.nutrition, query: ["tab": tab.rawValue])) }
        // The off page turns Nutrition on through the app's sync (AppModel).
        let screen = NutritionScreen().environment(d)
        try await draw(off ? AnyView(screen.environment(AppModel())) : AnyView(screen), dark: dark, size: size, height: height, name: name ?? (off ? "off" : tab.rawValue))
    }

    private func draw(_ view: some View, dark: Bool, size: DynamicTypeSize, height: CGFloat, name: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: height)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.presentedViewController?.dismiss(animated: false)
            window.isHidden = true
        }
        try await Task.sleep(for: .milliseconds(1800))
        // Nothing over 8,192 px is drawn, so the tall ones are at 1x.
        let format = UIGraphicsImageRendererFormat()
        format.scale = height * 3 > 8192 ? 1 : 3
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        // A picture too tall to draw comes out all one colour.
        let small = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 200)).image { _ in image.draw(in: CGRect(x: 0, y: 0, width: 40, height: 200)) }
        let bytes = try XCTUnwrap(small.cgImage?.dataProvider?.data as Data?)
        XCTAssertGreaterThan(Set(bytes).count, 8, "nothing was drawn")
        let name = "\(name)-\(dark ? "dark" : "light")\(size == .large ? "" : "-ax5").png"
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent(name))
    }
}

/// Made-up answers for Nutrition's drawn tests: a day of two entries, and the Log's two weeks with them.
enum NutritionMadeUp {
    static let can = #"{"estimate":true,"usda":false,"estimateProvider":"anthropic","estimateSource":"shared","voice":false}"#
    static let entries = #"""
    [{"id":"e1","date":"2026-10-19","time":"08:10","name":"Greek yogurt","portion":"1 cup (245 g)","quantity":1,"values":{"energy_kcal":146,"protein_g":20,"carbs_g":9,"fat_g":0.9},"method":"barcode","ref":"off:5201054017371","version":1,"origin":"iphone"},
     {"id":"e2","date":"2026-10-19","time":"12:30","name":"Lentil soup","portion":"1 bowl","quantity":1.5,"values":{"energy_kcal":340,"protein_g":18,"carbs_g":45,"fat_g":6,"fiber_g":12},"method":"estimate","ref":null,"version":2,"origin":"web"}]
    """#
    static let dayJSON = #"{"numbers":"all","today":"2026-10-19","date":"2026-10-19","entries":\#(entries),"drafts":[],"draftBatch":null,"balance":{"energy_kcal":486,"protein_g":38,"carbs_g":54,"fat_g":6.9,"fiber_g":12},"countedApp":"healthOS","can":\#(can)}"#
    static let logJSON = #"{"enabled":true,"numbers":"all","today":"2026-10-19","start":"2026-10-06","end":"2026-10-19","entries":\#(entries),"drafts":[],"draftBatch":null,"can":\#(can)}"#
    /// The same day while an estimate waits to be checked.
    static let reviewJSON = dayJSON.replacingOccurrences(of: #""drafts":[],"draftBatch":null"#, with: #""drafts":[{"id":"d1","date":"2026-10-19","time":"18:30","name":"Lentil soup","portion":"1 bowl","quantity":1,"values":{"energy_kcal":230,"protein_g":12,"carbs_g":30,"fat_g":4},"method":"estimate","ref":null,"version":1,"origin":"iphone"},{"id":"d2","date":"2026-10-19","time":"18:30","name":"Bread","portion":"1 slice","quantity":2,"values":{"energy_kcal":160,"protein_g":6,"carbs_g":30,"fat_g":2},"method":"estimate","ref":null,"version":1,"origin":"iphone"}],"draftBatch":"b1""#)
    /// The day as someone who sees less gets it: no energy, or no amounts at all.
    static func day(_ numbers: String) -> String {
        var day = dayJSON.replacingOccurrences(of: #""numbers":"all""#, with: "\"numbers\":\"\(numbers)\"").replacing(/"energy_kcal":[\d.]+,/, with: "")
        if numbers == "none" { day = day.replacing(/"(values|balance)":\{[^}]*\}/, with: { "\"\($0.output.1)\":{}" }) }
        return day
    }
}
