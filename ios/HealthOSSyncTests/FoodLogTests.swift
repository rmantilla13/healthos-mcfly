import HealthKit
import ImageIO
import UIKit
import XCTest
@testable import HealthOSSync

/// Food logged in healthOS (src/pages/FoodLog.tsx, server/foodlog.ts): what the phone sends, how an entry reads, what
/// goes to Apple Health, and that it never comes back from Health to be counted twice.
final class FoodLogTests: XCTestCase {
    private let chicago = TimeZone(identifier: "America/Chicago")!

    private func entry(_ values: [String: Double], id: String = "0b9f3c4e-1a2b-4c3d-8e9f-0a1b2c3d4e5f", version: Int = 1, origin: String = "iphone",
                       date: String = "2026-10-21", time: String = "13:05", name: String = "Lunch") -> FoodEntry {
        FoodEntry(id: id, date: date, time: time, name: name, portion: "1 plate", quantity: 1, values: values, method: "quick", ref: nil,
                  version: version, origin: origin)
    }

    // MARK: Never counted twice

    func testOurOwnSamplesAreRecognisedByTheirSyncIdentifier() {
        XCTAssertTrue(FoodHealth.isOurs([HKMetadataKeySyncIdentifier: "healthos.food.0b9f3c4e"]))
        XCTAssertFalse(FoodHealth.isOurs([HKMetadataKeySyncIdentifier: "healthos-sample-water-2026-10-21-0"]), "the simulator's sample data still counts")
        XCTAssertFalse(FoodHealth.isOurs([HKMetadataKeySyncIdentifier: "e2e-fp-lunch-HKQuantityTypeIdentifierDietaryWater"]))
        XCTAssertFalse(FoodHealth.isOurs([HKMetadataKeyFoodType: "healthos.food.x"]))
        XCTAssertFalse(FoodHealth.isOurs(nil))
        XCTAssertEqual(FoodHealth.syncID("0B9F3C4E-1A2B"), "healthos.food.0b9f3c4e-1a2b")
        // Our own key alone is enough, whatever the sync identifier.
        XCTAssertTrue(FoodHealth.isOurs(["HealthOSFoodLogEntry": "0b9f3c4e"]))
        XCTAssertTrue(FoodHealth.isOurs([FoodHealth.entryKey: "0b9f3c4e", HKMetadataKeySyncIdentifier: "something-else"]))
    }

    /// Water, caffeine and the food types leave ours out in the query itself; steps and the rest are read as before.
    func testDietaryQueriesLeaveOurKeyOut() {
        let p = FoodHealth.notOurs
        XCTAssertEqual(p.compoundPredicateType, .not)
        XCTAssertEqual(p.subpredicates.count, 1)
        XCTAssertTrue("\(p)".contains("HealthOSFoodLogEntry"), "\(p)")
        XCTAssertTrue(FoodHealth.isDietary(HKQuantityType(.dietaryWater)))
        XCTAssertTrue(FoodHealth.isDietary(HKQuantityType(.dietaryCaffeine)))
        XCTAssertTrue(FoodHealth.isDietary(HKQuantityType(.dietaryEnergyConsumed)))
        XCTAssertTrue(FoodHealth.isDietary(HKQuantityType(.numberOfAlcoholicBeverages)))
        XCTAssertFalse(FoodHealth.isDietary(HKQuantityType(.stepCount)))
        XCTAssertFalse(FoodHealth.isDietary(HKQuantityType(.heartRate)))
        // Every daily metric the phone sends that we also write is covered.
        for q in HealthTypes.quantities where FoodHealth.shareTypes.contains(q.type) { XCTAssertTrue(FoodHealth.isDietary(q.type), q.metric) }
    }

    // MARK: What goes to Health

    func testAnEntryIsOneFoodCorrelationWithAlcoholOnItsOwn() throws {
        let e = entry(["energy_kcal": 450, "protein_g": 25, "carbs_g": 50, "fat_g": 15, "sodium_mg": 900, "water_ml": 250, "alcohol_drinks": 1, "fiber_g": 0], version: 3)
        let objects = FoodHealth.objects(for: e, in: chicago)
        XCTAssertEqual(objects.count, 2)
        let food = try XCTUnwrap(objects.first as? HKCorrelation)
        XCTAssertEqual(food.correlationType, HKCorrelationType(.food))
        let byType = Dictionary(uniqueKeysWithValues: food.objects.compactMap { $0 as? HKQuantitySample }.map { ($0.quantityType.identifier, $0) })
        XCTAssertEqual(Set(byType.keys), Set([HKQuantityTypeIdentifier.dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal,
                                              .dietarySodium, .dietaryWater].map(\.rawValue)), "a zero amount is left out")
        XCTAssertEqual(byType[HKQuantityTypeIdentifier.dietaryEnergyConsumed.rawValue]?.quantity.doubleValue(for: .kilocalorie()), 450)
        XCTAssertEqual(byType[HKQuantityTypeIdentifier.dietarySodium.rawValue]?.quantity.doubleValue(for: .gramUnit(with: .milli)), 900)
        XCTAssertEqual(byType[HKQuantityTypeIdentifier.dietaryWater.rawValue]?.quantity.doubleValue(for: .literUnit(with: .milli)), 250)
        let alcohol = try XCTUnwrap(objects.last as? HKQuantitySample)
        XCTAssertEqual(alcohol.quantityType, HKQuantityType(.numberOfAlcoholicBeverages))
        XCTAssertEqual(alcohol.quantity.doubleValue(for: .count()), 1)

        // Every object: the entry's name, sync identifier, version and time zone, at its local date and time.
        for object in [food, alcohol] + Array(food.objects) as [HKObject] {
            XCTAssertEqual(object.metadata?[HKMetadataKeySyncIdentifier] as? String, "healthos.food.0b9f3c4e-1a2b-4c3d-8e9f-0a1b2c3d4e5f")
            XCTAssertEqual(object.metadata?[HKMetadataKeySyncVersion] as? Int, 3)
            XCTAssertEqual(object.metadata?[HKMetadataKeyFoodType] as? String, "Lunch")
            XCTAssertEqual(object.metadata?[HKMetadataKeyTimeZone] as? String, "America/Chicago")
            XCTAssertEqual(object.metadata?["HealthOSFoodLogEntry"] as? String, "0b9f3c4e-1a2b-4c3d-8e9f-0a1b2c3d4e5f")
            XCTAssertTrue(FoodHealth.isOurs(object.metadata))
        }
        XCTAssertEqual(Stamp(food.startDate, timeZone: chicago).localIso, "2026-10-21T13:05:00-05:00")
    }

    func testOnlyTheAmountsThePhoneWasSentGoToHealth() throws {
        // No calories in "no_energy": the server never sent them, so there's none to write.
        let noEnergy = FoodHealth.objects(for: entry(["protein_g": 25, "fat_g": 15]), in: chicago)
        let samples = try XCTUnwrap(noEnergy.first as? HKCorrelation).objects.compactMap { $0 as? HKQuantitySample }
        XCTAssertFalse(samples.contains { $0.quantityType == HKQuantityType(.dietaryEnergyConsumed) })
        // Nothing at all in "none".
        XCTAssertTrue(FoodHealth.objects(for: entry([:]), in: chicago).isEmpty)
        XCTAssertTrue(FoodHealth.keys(entry([:])).isEmpty)
        // A type the person won't let the app write is left out; drinks alone need no correlation.
        let noWater = FoodHealth.objects(for: entry(["water_ml": 500, "protein_g": 10]), in: chicago) { $0 != HKQuantityType(.dietaryWater) }
        XCTAssertEqual(try XCTUnwrap(noWater.first as? HKCorrelation).objects.count, 1)
        let drinks = FoodHealth.objects(for: entry(["alcohol_drinks": 2]), in: chicago)
        XCTAssertEqual(drinks.count, 1)
        XCTAssertTrue(drinks.first is HKQuantitySample)
        // What the app asks to write: these ten types, nothing else.
        XCTAssertEqual(FoodHealth.shareTypes.count, 10)
        XCTAssertTrue(FoodHealth.shareTypes.contains(HKQuantityType(.dietaryWater)))
    }

    func testReconcileWritesWhatChangedAndRemovesWhatsGoneInsideTheWindowOnly() {
        let w = { (v: Int, d: String, k: [String]) in FoodHealth.Written(version: v, date: d, keys: k) }
        let entries = [
            entry(["protein_g": 20], id: "a", version: 1),                          // written already, unchanged
            entry(["protein_g": 20], id: "b", version: 2),                          // edited on the web
            entry(["protein_g": 20], id: "c", version: 1),                          // new on this phone
            entry(["protein_g": 20], id: "d", version: 1, origin: "web"),           // made on the web: never written here
            entry(["protein_g": 20, "fat_g": 5], id: "e", version: 1),              // amounts shown changed with the setting
            entry([:], id: "f", version: 1),                                        // now "none": nothing to show in Health
        ]
        let written = [
            "a": w(1, "2026-10-21", ["protein_g"]),
            "b": w(1, "2026-10-21", ["protein_g"]),
            "e": w(1, "2026-10-21", ["protein_g"]),
            "f": w(1, "2026-10-20", ["protein_g"]),
            "gone": w(1, "2026-10-19", ["protein_g"]),                              // deleted anywhere
            "old": w(1, "2026-10-01", ["protein_g"]),                               // older than the reply's week: untouched
        ]
        let plan = FoodHealth.plan(entries: entries, written: written, start: "2026-10-15", end: "2026-10-21")
        XCTAssertEqual(plan.write.map(\.id), ["b", "c", "e"])
        XCTAssertEqual(plan.remove, ["f", "gone"])
    }

    func testAPermissionGainedRewritesButOneLostDoesNot() {
        let both = entry(["protein_g": 20, "fat_g": 5], id: "both")
        // Written when fat wasn't allowed: once it is, the entry goes again with its fat.
        let fatLater = ["both": FoodHealth.Written(version: 1, date: "2026-10-21", keys: ["protein_g"], shown: ["protein_g", "fat_g"])]
        XCTAssertEqual(FoodHealth.plan(entries: [both], written: fatLater, start: "2026-10-15", end: "2026-10-21").write.map(\.id), ["both"])
        XCTAssertTrue(FoodHealth.plan(entries: [both], written: fatLater, start: "2026-10-15", end: "2026-10-21") { $0.key != "fat_g" }.write.isEmpty,
                      "still not allowed: nothing to do, every time")
        // Written with both, then fat no longer allowed: its copy can't be taken out without that permission, so no churn.
        let wroteBoth = ["both": FoodHealth.Written(version: 1, date: "2026-10-21", keys: ["protein_g", "fat_g"])]
        let lost = FoodHealth.plan(entries: [both], written: wroteBoth, start: "2026-10-15", end: "2026-10-21") { $0.key != "fat_g" }
        XCTAssertTrue(lost.write.isEmpty && lost.remove.isEmpty)
        // Nothing allowed at all: never recorded, so nothing to write or remove until something is.
        let none = FoodHealth.plan(entries: [both], written: [:], start: "2026-10-15", end: "2026-10-21") { _ in false }
        XCTAssertTrue(none.write.isEmpty && none.remove.isEmpty)
        // A record from before `shown` was kept reads its keys as shown.
        let old = try? JSONDecoder().decode(FoodHealth.Written.self, from: Data(#"{"version":1,"date":"2026-10-21","keys":["protein_g"]}"#.utf8))
        XCTAssertEqual(old?.shown, ["protein_g"])
    }

    // MARK: What the phone sends

    func testBodiesAreWhatTheServerChecks() throws {
        let id = FoodBody.newID()
        XCTAssertEqual(id, id.lowercased(), "the server's UUID check is lowercase only")
        XCTAssertNotNil(UUID(uuidString: id))

        let quick = FoodBody.quick(id: "x", name: "  ", values: ["protein_g": 30], date: "2026-10-21", time: "13:05")
        XCTAssertEqual(quick["method"] as? String, "quick")
        XCTAssertEqual(quick["origin"] as? String, "iphone", "without it the entry is the web's and never reaches Health")
        XCTAssertNil(quick["name"], "a blank name is left for the server to name it")
        XCTAssertEqual(quick["values"] as? [String: Double], ["protein_g": 30])

        let food = FoodBody.food(id: "y", ref: "off:3017620422003", portionIndex: 2, quantity: 1.5, barcode: true, date: "2026-10-21", time: "08:00")
        XCTAssertEqual(food["method"] as? String, "barcode")
        XCTAssertEqual(food["portionIndex"] as? Int, 2)
        XCTAssertNil(food["values"], "a database food's amounts come from the server's copy")

        // 24-hour times, whatever the phone's own setting.
        var c = DateComponents(timeZone: chicago, year: 2026, month: 10, day: 21, hour: 13, minute: 5)
        c.calendar = Calendar(identifier: .gregorian)
        XCTAssertEqual(FoodBody.time(c.date!, in: chicago), "13:05")

        let est = FoodBody.estimate(description: "toast", jpeg: Data([0xFF, 0xD8, 0xFF]), date: "2026-10-21", time: "08:00")
        XCTAssertEqual(est["origin"] as? String, "iphone")
        XCTAssertEqual((est["image"] as? [String: String])?["mediaType"], "image/jpeg")
        XCTAssertEqual((est["image"] as? [String: String])?["data"], "/9j/")
    }

    func testAnEditSendsOnlyWhatChanged() throws {
        let e = FoodEntry(id: "a", date: "2026-10-21", time: "13:05", name: "Lunch", portion: "1 plate", quantity: 2,
                          values: ["energy_kcal": 800, "protein_g": 40, "water_ml": 500], method: "quick", ref: nil, version: 1, origin: "iphone")
        func patch(name: String = "Lunch", time: String = "13:05", quantity: Double? = 2, typed: [String: String] = [:]) throws -> [String: Any]? {
            try FoodBody.patch(e, name: name, time: time, quantity: quantity, typed: typed, units: .metric)
        }
        XCTAssertNil(try patch(typed: ["protein_g": "40", "carbs_g": ""]), "typed back to what it was: nothing changed")
        // How many alone: the server scales every amount, hidden ones too, so none is sent back.
        XCTAssertEqual(try XCTUnwrap(patch(quantity: 3)).keys.sorted(), ["quantity"])
        // The fields follow how many, so an amount they already show isn't a change either.
        XCTAssertEqual(FoodField(key: "protein_g").text(e, quantity: 3, units: .metric), "60")
        XCTAssertEqual(try XCTUnwrap(patch(quantity: 3, typed: ["protein_g": "60"])).keys.sorted(), ["quantity"])
        // A cleared amount goes as null; a changed one as the whole entry's.
        let amounts = try XCTUnwrap(patch(name: " Late lunch ", time: "14:00", typed: ["water_ml": "", "protein_g": "45,5", "energy_kcal": "1,200"]))
        XCTAssertEqual(amounts["name"] as? String, "Late lunch")
        XCTAssertEqual(amounts["time"] as? String, "14:00")
        let values = try XCTUnwrap(amounts["values"] as? [String: Any])
        XCTAssertEqual(values["protein_g"] as? Double, 45.5)
        XCTAssertEqual(values["energy_kcal"] as? Double, 1200, "a comma before three digits is thousands, never 1.2")
        XCTAssertTrue(values["water_ml"] is NSNull)
        XCTAssertNil(values["carbs_g"])
        XCTAssertThrowsError(try patch(name: " "))
        XCTAssertThrowsError(try patch(quantity: nil))
        XCTAssertThrowsError(try patch(typed: ["protein_g": "lots"])) { XCTAssertEqual($0.foodMessage, "Protein should be a number.") }
    }

    func testTypedAmountsFollowTheSetting() throws {
        XCTAssertEqual(FoodField.typed(.all).map(\.key), ["energy_kcal", "protein_g", "carbs_g", "fat_g", "water_ml"])
        XCTAssertEqual(FoodField.typed(.noEnergy).map(\.key), ["protein_g", "carbs_g", "fat_g", "water_ml"])
        XCTAssertTrue(FoodField.typed(.none).isEmpty, "nothing to type where no amounts show")
        let water = FoodField(key: "water_ml"), energy = FoodField(key: "energy_kcal")
        XCTAssertEqual(water.label(.imperial), "Water (fl oz)")
        XCTAssertEqual(energy.label(.metric), "Calories (kcal)")
        XCTAssertEqual(try XCTUnwrap(water.amount("8", units: .imperial)), 236.588, accuracy: 0.001, "fl oz typed, mL sent")
        XCTAssertEqual(water.text(entry(["water_ml": 236.588]), quantity: 1, units: .imperial), "8")
        XCTAssertNil(try water.amount(" ", units: .metric))
        XCTAssertThrowsError(try water.amount("lots", units: .metric))
        XCTAssertThrowsError(try water.amount("-5", units: .metric))
        // typedNumber in src/lib.ts.
        XCTAssertEqual(try energy.amount("1,200", units: .metric), 1200)
        XCTAssertEqual(try energy.amount("1,5", units: .metric), 1.5)
        XCTAssertEqual(foodQuantity("1,5"), 1.5)
        XCTAssertNil(foodQuantity("1,200"), "1,200 of something, not 1.2 of it")
        XCTAssertNil(foodQuantity("0"))
        XCTAssertNil(foodQuantity("51"))
    }

    // MARK: How it reads

    func testAnEntryReadsLikeTheWeb() {
        let v: [String: Double] = ["energy_kcal": 512.4, "protein_g": 6.4, "carbs_g": 0.5, "fat_g": 12, "alcohol_drinks": 1, "water_ml": 250, "fiber_g": 3]
        func words(_ v: [String: Double], _ units: Units = .metric) -> String { FoodText.inWords(v, units).replacing("\u{a0}", with: " ") }
        XCTAssertEqual(words(v), "512 kcal, 6.4 g protein, 0.5 g carbs, 12 g fat, 1 drink, 250 mL water")
        XCTAssertEqual(words(["water_ml": 473.176], .imperial), "16 fl oz water")
        XCTAssertEqual(words(["energy_kcal": 0, "protein_g": 0]), "0 kcal", "a food without protein doesn't list it")
        XCTAssertEqual(words([:]), "", "nothing at all in \"none\"")

        let yogurt = FoodEntry(id: "x", date: "2026-10-21", time: "08:00", name: "Yogurt", portion: "1 cup (245 g)", quantity: 1.5, values: ["energy_kcal": 219, "protein_g": 30],
                               method: "barcode", ref: "off:3017620422003", version: 1, origin: "iphone")
        XCTAssertEqual(FoodText.note(yogurt, .metric).replacing("\u{a0}", with: " "), "\(FoodText.clock("08:00")), 1.5 × 1 cup (245 g). 30 g protein. From Open Food Facts".replacing("\u{a0}", with: " "))
        XCTAssertEqual(FoodText.value(yogurt, .metric), "219\u{a0}kcal")
        let toast = FoodEntry(id: "x", date: "2026-10-21", time: "08:00", name: "Toast", portion: "", quantity: 2, values: [:], method: "estimate", ref: nil, version: 1, origin: "iphone")
        XCTAssertEqual(FoodText.note(toast, .metric), "\(FoodText.clock("08:00")), 2 × portion. McFly's estimate")
        XCTAssertNil(FoodText.value(toast, .metric), "no energy to end the row with")
        XCTAssertEqual(FoodText.addUp([["protein_g": 10], ["protein_g": 5, "water_ml": 250]]), ["protein_g": 15, "water_ml": 250])
        // Water is a drink of water and nothing else.
        XCTAssertTrue(entry(["water_ml": 250]).isWater)
        XCTAssertFalse(entry(["water_ml": 250, "energy_kcal": 90]).isWater)
        XCTAssertEqual(FoodText.value(entry(["water_ml": 250]), .metric), "250\u{a0}mL")
    }

    /// num() in src/pages/FoodLog.tsx: a trace, or one drink in a month, is never 0.
    func testAnAmountAboveZeroNeverReadsAsZero() {
        XCTAssertEqual([0, 0.03, 0.05, 0.5, 5.96, 6, 9.96, 12.4, 1240].map(FoodText.number), ["0", "<0.1", "0.1", "0.5", "6", "6", "10", "12", "1,240"])
        XCTAssertEqual(FoodText.written("alcohol_drinks", 1.0 / 30, .metric), "<0.1\u{a0}drinks")
        XCTAssertEqual(FoodText.written("alcohol_drinks", 1, .metric), "1\u{a0}drink")
        // Home's totals say it the same way.
        XCTAssertEqual(FoodMath.amount("fat_g", 0.02), "<0.1\u{a0}g")
        XCTAssertEqual(FoodMath.amount("sodium_mg", 2476), "2,476\u{a0}mg")
    }

    // MARK: The photo for an estimate

    func testAPhotoIsShrunkToJPEGWithoutItsLocation() throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { ctx in UIColor.orange.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000)) }
        let data = try XCTUnwrap(FoodPhoto.jpeg(from: big))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        XCTAssertEqual(props[kCGImagePropertyPixelWidth as String] as? Int, 1280)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight as String] as? Int, 960)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary as String])
        XCTAssertLessThan(data.count, 3_000_000, "under the server's 3 MB")

        let small = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { ctx in UIColor.green.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 600)) }
        let smallProps = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(try XCTUnwrap(FoodPhoto.jpeg(from: small)) as CFData, nil)!, 0, nil) as? [String: Any]
        XCTAssertEqual(smallProps?[kCGImagePropertyPixelWidth as String] as? Int, 800, "never enlarged")
    }

    // MARK: Reading the server

    func testDecodesTheLogSearchAndEstimate() throws {
        let log = try JSONDecoder().decode(FoodLog.self, from: Data(#"""
        {"enabled":true,"numbers":"no_energy","today":"2026-10-21","start":"2026-10-08","end":"2026-10-21",
         "entries":[{"id":"a","date":"2026-10-21","time":"08:00","name":"Yogurt","portion":"1 cup (245 g)","quantity":1,"values":{"protein_g":9},"method":"barcode","ref":"off:1","version":1,"origin":"web"},
                    {"id":"bad","date":"2026-10-21"}],
         "drafts":[],"draftBatch":null,"can":{"estimate":false,"usda":false}}
        """#.utf8))
        XCTAssertEqual(log.mode, .noEnergy)
        XCTAssertNil(log.draftBatch)
        XCTAssertEqual(log.entries.map(\.id), ["a"], "an entry the app can't read is left out, not the whole log")
        XCTAssertFalse(log.can.estimate)

        let search = try JSONDecoder().decode(FoodSearch.self, from: Data(#"""
        {"results":[{"ref":"off:3017620422003","name":"Hazelnut spread","brand":"Ferrero","source":"off","portions":[{"label":"15 g","values":{"energy_kcal":81}},{"label":"100 g","values":{"energy_kcal":539}}]}],
         "notes":["USDA FoodData Central didn't answer."]}
        """#.utf8))
        XCTAssertEqual(search.results.first?.portions.map(\.label), ["15 g", "100 g"])
        XCTAssertEqual(search.notes.count, 1)
        let estimate = try JSONDecoder().decode(FoodEstimate.self, from: Data(#"{"drafts":[],"batch":"5c1d","note":"No food in the photo."}"#.utf8))
        XCTAssertTrue(estimate.drafts.isEmpty)
        XCTAssertEqual(estimate.batch, "5c1d")
        XCTAssertEqual(estimate.note, "No food in the photo.")
        let reviewing = try JSONDecoder().decode(FoodLog.self, from: Data(#"{"enabled":true,"numbers":"all","today":"2026-10-21","start":"2026-10-08","end":"2026-10-21","entries":[],"drafts":[],"draftBatch":"5c1d","can":{"estimate":true,"usda":false}}"#.utf8))
        XCTAssertEqual(reviewing.draftBatch, "5c1d")
    }

    /// Water and "Log again", in one tap: quick entries, at the day and time worked out as they're tapped.
    func testOneTapSendsAQuickEntry() throws {
        let when = FoodMoment(date: "2026-10-21", time: "12:00")
        let water = FoodBody.water(8, units: .imperial, at: when)
        XCTAssertEqual(water["method"] as? String, "quick")
        XCTAssertEqual(water["name"] as? String, "Water")
        XCTAssertEqual(try XCTUnwrap(water["values"] as? [String: Double])["water_ml"]!, 236.588, accuracy: 0.0001, "always kept in mL")
        XCTAssertEqual(water["origin"] as? String, "iphone")
        XCTAssertEqual([water["date"], water["time"]] as? [String], ["2026-10-21", "12:00"])
        XCTAssertNil(water["portion"])

        // The server multiplies the amounts by how many, so they go for one.
        let soup = FoodEntry(id: "e2", date: "2026-10-20", time: "12:30", name: "Lentil soup", portion: "1 bowl", quantity: 1.5, values: ["energy_kcal": 330, "protein_g": 18],
                             method: "estimate", ref: nil, version: 2, origin: "web")
        let again = FoodBody.again(soup, at: when)
        XCTAssertEqual([again["name"], again["portion"], again["method"], again["origin"]] as? [String], ["Lentil soup", "1 bowl", "quick", "iphone"])
        XCTAssertEqual(again["quantity"] as? Double, 1.5)
        let values = try XCTUnwrap(again["values"] as? [String: Double])
        XCTAssertEqual(try XCTUnwrap(values["energy_kcal"]), 220, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values["protein_g"]), 12, accuracy: 0.001)
        XCTAssertNotEqual(again["id"] as? String, "e2", "a new entry")
    }

    /// LogAgain in src/pages/FoodLog.tsx: the five logged most, a tie to the one had last; never water, nor one with no amounts.
    func testLogAgainOffersWhatsLoggedMost() {
        func e(_ name: String, _ values: [String: Double] = ["protein_g": 5]) -> FoodEntry { entry(values, id: UUID().uuidString, name: name) }
        let log = [e("Oats"), e("Eggs"), e("oats"), e("Water", ["water_ml": 250]), e("Water", ["water_ml": 250]), e("Water", ["water_ml": 250]), e("Hidden", [:]),
                   e("Soup"), e("Toast"), e("Rice"), e("Beans")]
        XCTAssertEqual(FoodAgain.often(log).map(\.name), ["oats", "Beans", "Rice", "Toast", "Soup"])
        XCTAssertTrue(FoodAgain.often([]).isEmpty)
    }

    /// Saving and discarding name the estimate, so a newer one made on another device is left alone.
    func testSaveAndDiscardNameTheirEstimate() {
        let save = FoodBody.save(batch: "5c1d", ids: ["a", "b"])
        XCTAssertEqual(save["batch"] as? String, "5c1d")
        XCTAssertEqual(save["ids"] as? [String], ["a", "b"])
        XCTAssertEqual(FoodBody.discard(batch: "5c1d") as? [String: String], ["batch": "5c1d"])
    }

    func testTheServersWordsAreShownAsTheyAre() {
        XCTAssertEqual(APIError.server(409, "Turn on Nutrition to log food.").foodMessage, "Turn on Nutrition to log food.")
        XCTAssertEqual(APIError.misconfigured("McFly isn't set up on this server yet.").foodMessage, "McFly isn't set up on this server yet.")
    }
}
