import SwiftUI
import XCTest
@testable import HealthOSSync

/// The portrait studio's sheet on iPhone Duo: drawn on each display, nothing tappable on the fold, and Profile's own read of
/// the list, which a fold that swaps its one column for two panes doesn't do again. Everything is made up: each picture is
/// a grey shape, and every request is answered here.
///
/// PNGs go to TEST_RUNNER_DUO_SHOTS (`studio-<state>-<light|dark>[-<size>].png`).
@MainActor
final class PortraitsDuoTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        return try XCTUnwrap(try? Data(contentsOf: url), "missing fixture \(name).json")
    }

    private static func picture() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 300, height: 450)).pngData { ctx in
            UIColor(white: 0.6, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 75, y: 40, width: 150, height: 380))
        }
    }

    /// Counts the list reads; every other call is a stand-in that does nothing.
    private final class Reads { var list = 0 }

    private func service(_ reads: Reads, list: PortraitList?) -> PortraitService {
        PortraitService(
            list: { reads.list += 1; return list },
            addReference: { _ in Portrait(id: "r-new", kind: "reference", status: "ready") },
            generate: { _ in Portrait(id: "new", kind: "generated", status: "pending") },
            delete: { _ in try XCTUnwrap(list) },
            choose: { _ in try XCTUnwrap(list) },
            image: { _ in Self.picture() },
            cutOut: { _ in throw PhotoCutout.Failure(message: "unused") },
            upload: { _ in },
            photoChanged: {},
            sleep: { _ in throw CancellationError() })
    }

    /// The studio with portraits-studio.json's photos and portraits, none being made.
    private func studio() async throws -> some View {
        let full = try JSONDecoder().decode(PortraitList.self, from: fixture("portraits-studio"))
        let list = PortraitList(portraits: full.portraits.filter { $0.status != "pending" }, chosen: full.chosen, canGenerate: true)
        let model = PortraitStudioModel(service: service(Reads(), list: list))
        await model.read()
        for p in model.portraits { await model.loadThumbnail(p, maxPixel: p.kind == "reference" ? 240 : 600) }
        return PortraitStudioSheet(model: model, close: {}, connect: {}).environment(try ProfileDuoTests.sam())
    }

    func testTheStudioInEachState() async throws {
        let view = try await studio()
        for state in [DuoState.outer, .innerPortrait(), .innerLandscape(), .innerLandscape(foldActive: true), .innerSplit(bar: .trailing)] {
            for dark in [false, true] { try await DuoSnapshot.draw(view, as: state, dark: dark, name: "studio") }
        }
        for state in [DuoState.outer, .innerPortrait()] { try await DuoSnapshot.draw(view, as: state, typeSize: .accessibility3, name: "studio") }
    }

    // MARK: State across a fold (P4, P14)

    private final class NoServer: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"error":"Not found"}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    override func setUp() async throws { APIClient.answering(with: [NoServer.self]) }
    override func tearDown() async throws { APIClient.answering(with: []) }

    /// Profile reads the list once on showing, and a fold (one column to two panes, and back) reads nothing more.
    func testAFoldDoesNotReadTheListAgain() async throws {
        let reads = Reads(), draft = ProfileDraft()
        draft.portraits.service = service(reads, list: PortraitList(portraits: [Portrait(id: "a", kind: "reference", status: "ready")], chosen: nil, canGenerate: false))
        let host = try await DuoHost(ProfileDuoTests.page(try ProfileDuoTests.sam(), draft: draft), as: .outer)
        defer { host.close() }
        XCTAssertEqual(reads.list, 1, "read once on showing")
        for state: DuoState in [.innerLandscape(), .outer, .innerLandscape(bar: .leading), .innerPortrait()] {
            try await host.set(state)
            XCTAssertEqual(reads.list, 1, "no second read after \(state)")
        }
    }
}
