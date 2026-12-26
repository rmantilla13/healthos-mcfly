import XCTest
import SwiftUI
import UIKit
@testable import HealthOSSync

/// The shared pieces draw what the web draws, and fit at every text size.
@MainActor
final class ComponentsTests: XCTestCase {
    private var drawn = 0

    /// With TEST_RUNNER_COMPONENTS_SHOTS=<folder>, each picture these tests draw is also written there as a PNG (to
    /// compare a change that reaches every iPhone, before and after). Otherwise nothing is written.
    private func keep(_ image: CGImage, _ caller: String) {
        guard let path = ProcessInfo.processInfo.environment["COMPONENTS_SHOTS"], !path.isEmpty else { return }
        let folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        drawn += 1
        let name = caller.replacingOccurrences(of: "()", with: "")
        try? UIImage(cgImage: image).pngData()?.write(to: folder.appendingPathComponent("\(name)-\(drawn).png"))
    }

    /// The view drawn at 1× in a colour scheme, as RGBA bytes.
    private func pixels<V: View>(_ view: V, width: Int, height: Int, scheme: ColorScheme = .light, caller: String = #function) throws -> (Int, Int) -> [Int] {
        let renderer = ImageRenderer(content: view.frame(width: CGFloat(width), height: CGFloat(height)).environment(\.colorScheme, scheme))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        keep(image, caller)
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = try XCTUnwrap(CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return { x, y in
            let i = (y * width + x) * 4
            return (0..<4).map { Int(data[i + $0]) }
        }
    }

    /// A button's words wrap rather than being cut off, at any text size.
    func testAButtonsWordsWrap() {
        func size(_ title: String, _ type: DynamicTypeSize, width: CGFloat) -> CGSize {
            UIHostingController(rootView: Button(title) {}.buttonStyle(.btnPrimary).environment(\.dynamicTypeSize, type)).sizeThatFits(in: CGSize(width: width, height: 3000))
        }
        let long = "Connect your own key to keep asking"
        XCTAssertEqual(size("OK", .large, width: 400).height, 44, accuracy: 0.5)
        XCTAssertGreaterThan(size(long, .accessibility5, width: 300).height, size("OK", .accessibility5, width: 300).height * 1.8)
        XCTAssertLessThanOrEqual(size(long, .accessibility5, width: 300).width, 300)
    }

    /// The range chips keep one row where they fit; at AX5 they wrap inside the well, so "90 days" isn't cut off at
    /// the edge, and the well stays inside the page.
    func testTheRangeChipsWrapRatherThanRunOffTheEdge() {
        func size(_ type: DynamicTypeSize, width: CGFloat) -> CGSize {
            UIHostingController(rootView: RangeFilters(days: .constant(30), ranges: ChartRange.standard.filter { $0.days <= 90 })
                .environment(\.dynamicTypeSize, type)).sizeThatFits(in: CGSize(width: width, height: 3000))
        }
        let row = size(.large, width: 358)
        XCTAssertLessThan(row.width, 358, "one row, as wide as its chips")
        let wrapped = size(.accessibility5, width: 358)
        XCTAssertLessThanOrEqual(wrapped.width, 358.5)
        XCTAssertGreaterThan(wrapped.height, row.height * 2, "on more than one row")
    }

    /// A drag on a chart picks points only when it starts sideways; one that starts up or down is the page's scroll.
    func testAChartPicksOnlyOnASidewaysDrag() {
        XCTAssertTrue(ChartScrub.isSideways(CGPoint(x: 300, y: 40)))
        XCTAssertTrue(ChartScrub.isSideways(CGPoint(x: -300, y: 40)))
        XCTAssertFalse(ChartScrub.isSideways(CGPoint(x: 40, y: 300)))
        XCTAssertFalse(ChartScrub.isSideways(CGPoint(x: 10, y: -300)))
        XCTAssertFalse(ChartScrub.isSideways(.zero))
    }

    func testASheetHasAFooterOnlyWhenGivenOne() {
        XCTAssertFalse(SheetScaffold(title: "Edit widgets") { Text("Body") }.hasFooter)
        XCTAssertTrue(SheetScaffold(title: "Edit widgets") { Text("Body") } footer: { Button("Done") {} }.hasFooter)
    }

    /// The initial on the line grey, as the web's .avatar (no photo: the local server).
    func testAnAvatarWithoutAPhotoIsPlain() throws {
        for scheme in [ColorScheme.light, .dark] {
            let fill = try pixels(Avatar(photo: nil, name: "Ricky", size: 32), width: 36, height: 36, scheme: scheme)(9, 18) // left of the initial
            let line = try pixels(Palette.line, width: 36, height: 36, scheme: scheme)(9, 18)
            for i in 0..<3 { XCTAssertEqual(fill[i], line[i], accuracy: 4, "\(scheme)") }
        }
    }

    /// A row's icon grows with the text up to about xxLarge, then stops, so it never sits over the name beside it.
    func testARowIconStopsGrowing() {
        XCTAssertEqual(RowIcon.width(26), 26)
        XCTAssertEqual(RowIcon.width(26 * 1.24), 26 * 1.24, accuracy: 0.01)
        XCTAssertEqual(RowIcon.width(26 * 3.1), 26 * 1.3, accuracy: 0.01, "the largest text size")
    }

}

private func XCTAssertEqual(_ a: Int, _ b: Int, accuracy: Int, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertLessThanOrEqual(abs(a - b), accuracy, "\(a) vs \(b) \(message)", file: file, line: line)
}
