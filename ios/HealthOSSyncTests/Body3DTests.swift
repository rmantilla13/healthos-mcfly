import XCTest
@testable import HealthOSSync

/// The 3D body against the web's: the same meshes, camera, heartbeat line and words. The numbers are what the web's own
/// src/body/scene.ts and beats.ts answer for the same input.
final class Body3DTests: XCTestCase {
    private func web(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path)
        return try XCTUnwrap(try? String(contentsOf: url, encoding: .utf8), "\(path) isn't next to the app")
    }

    @MainActor func testBothBodiesAreBundledAndRead() async throws {
        for (variant, corners, tall, x, y, facing) in [(FigureVariant.man, 74700, 1.73812, 0.70891, 0.49682, 0.12783), (.woman, 74568, 1.59683, 0.64784, 0.53594, 0.16013)] {
            let found = await BodyMesh.of(variant)
            let mesh = try XCTUnwrap(found, "\(variant).glb isn't in the app")
            XCTAssertEqual(mesh.cornerCount, corners)
            XCTAssertEqual(mesh.corners.count, corners * 2)
            XCTAssertEqual(Double(mesh.tall), tall, accuracy: 0.0001)
            XCTAssertEqual(Set(mesh.spots.keys), Set(Spot.allCases), "every place a reading can be taken")
            let view = BodyCamera(yaw: 0.4, pitch: 0.06, look: SIMD3(0.1, 0.9, 0.02), span: 1.5)
            let at = view.place(try XCTUnwrap(mesh.spots[.wrist]), aspect: 0.7)
            XCTAssertEqual(Double(at.x), x, accuracy: 0.0005)
            XCTAssertEqual(Double(at.y), y, accuracy: 0.0005)
            XCTAssertEqual(Double(at.facing), facing, accuracy: 0.0005)
        }
    }

    func testAFileThatIsntABodyIsRefused() {
        XCTAssertNil(BodyMesh(Data()))
        XCTAssertNil(BodyMesh(Data(repeating: 0xFF, count: 400)))
    }

    @MainActor func testEveryPointIsInThePictureWhenChosen() async throws {
        let found = await BodyMesh.of(.woman)
        let mesh = try XCTUnwrap(found)
        for aspect: Float in [0.6, 0.9, 1.4] {
            for (spot, place) in mesh.spots {
                let at = BodyCamera.of(mesh, spot: place, aspect: aspect).place(place, aspect: aspect)
                XCTAssertTrue(at.x > 0.02 && at.x < 0.98 && at.y > 0.02 && at.y < 0.98, "\(spot) at \(at), \(aspect)")
                XCTAssertGreaterThan(at.facing, 0, "\(spot) faces you")
            }
        }
    }

    func testBeatsFallWhereTheWebDrawsThem() {
        func same(_ a: [Double], _ b: [Double]) {
            XCTAssertEqual(a.count, b.count)
            for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 0.0001) }
        }
        same(BeatTimes.of(bpm: 58, vary: 72), [0.5172, 1.5580, 2.6619, 3.6937, 4.6444, 5.6401])
        same(BeatTimes.of(bpm: 62, vary: 40, sdnn: true), [0.4839, 1.4566, 2.4787, 3.4444, 4.3464, 5.2837])
        XCTAssertEqual(BeatTimes.of(bpm: 0), [])
        XCTAssertLessThan(BeatTimes.of(bpm: 60, vary: 5000).count, 60, "a wild number still ends")
    }

    /// Every sentence, cause and source is the web's, word for word: nobody rewrites health words on one side only.
    func testLearnIsTheWebsWords() throws {
        // As the TypeScript writes them: '…' or "…", with \' escaped inside single quotes.
        let source = try web("shared/learn.ts").replacingOccurrences(of: "\\'", with: "'")
        XCTAssertEqual(Learn.all.count, 13)
        for (key, l) in Learn.all {
            let start = try XCTUnwrap(source.range(of: "\n  \(key): {"), key)
            let block = source[start.upperBound...].prefix(upTo: try XCTUnwrap(source.range(of: "\n  },", range: start.upperBound..<source.endIndex)).lowerBound)
            func has(_ s: String) { XCTAssertTrue(s.isEmpty || block.contains("'\(s)'") || block.contains("\"\(s)\""), "\(key): \(s)") }
            for s in [l.whereTaken, l.adults, l.above.says, l.below.says, l.check, l.urgent] + l.above.causes + l.below.causes { has(s) }
            for s in l.sources { has(s.label); has(s.href); XCTAssertNotNil(URL(string: s.href), s.href) }
            XCTAssertEqual(block.components(separatedBy: "label:").count - 1, l.sources.count, key)
            for (side, s) in [("above", l.above), ("below", l.below)] {
                let part = try XCTUnwrap(block.range(of: "    \(side): {"))
                let causes = block[part.upperBound...].prefix(upTo: try XCTUnwrap(block.range(of: "\n    },", range: part.upperBound..<block.endIndex)).lowerBound)
                for c in s.causes { XCTAssertTrue(causes.contains(c), "\(key) \(side): \(c)") }
            }
        }
        // Every measurement on the body has its explanation, and so does every metric the web gives one.
        for s in Signal.all { XCTAssertNotNil(Learn.all[s.id], s.id) }
        XCTAssertEqual(Learn.key(of: .bodyFat), "body_composition")
        XCTAssertEqual(Learn.key(of: .restingHr), "resting_hr")
    }

    func testExplainSaysTheWebsHeadings() throws {
        let source = try web("src/body/Explain.tsx") + (try web("src/body/Beats.tsx"))
        for words in ["How it's measured", "It can go with", "What's typical for adults", "When to talk to a doctor", "You now", "If it runs higher than usual",
                      "If it runs lower than usual", "Above the lab's range", "If it goes up", "General information, not a diagnosis.", "An example, not a recording."] {
            XCTAssertTrue(source.contains(words), words)
        }
        XCTAssertEqual(Explain.sideNames("blood_tests").above, "Above the lab's range")
        XCTAssertEqual(Explain.sideNames("hrv").below, "If it runs lower than usual")
    }
}
