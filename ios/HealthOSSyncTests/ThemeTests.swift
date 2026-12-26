import XCTest
import SwiftUI
import UIKit
@testable import HealthOSSync

/// The app's tokens are the web's: every colour, text size, corner and space in src/ui/ui.css, light and dark, read from
/// the file itself (as testRegistryMatchesSharedCards reads shared/cards.ts), so the two can't drift apart.
final class ThemeTests: XCTestCase {
    /// `--name: value;` in the :root block. A second :root block sets the phone's own spaces.
    private func tokens() throws -> [String: String] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("src/ui/ui.css")
        let css = try XCTUnwrap(try? String(contentsOf: url, encoding: .utf8), "src/ui/ui.css isn't next to the app")
        let block = css.prefix(upTo: try XCTUnwrap(css.range(of: "\n}\n")).lowerBound)
        var out: [String: String] = [:]
        for m in block.matches(of: /(?m)^\s*--([a-z0-9-]+):\s*(.+);\s*$/) { out[String(m.1)] = String(m.2) }
        return out
    }

    private func color(_ s: Substring) throws -> CSSColor {
        let digits = s.trimmingCharacters(in: .whitespaces).dropFirst()
        let hex = try XCTUnwrap(UInt32(digits, radix: 16), String(s))
        return digits.count == 8 ? CSSColor(hex >> 8, alpha: UInt8(hex & 0xFF)) : CSSColor(hex)
    }

    func testEveryColourIsTheCSSs() throws {
        let css = try tokens()
        let colours = css.filter { $0.value.hasPrefix("light-dark(") || $0.value.hasPrefix("color-mix(") }
        XCTAssertEqual(Set(colours.keys), Set(ColorToken.allCases.map(\.rawValue)), "every colour in :root, and nothing else")
        for token in ColorToken.allCases {
            let value = try XCTUnwrap(css[token.rawValue], token.rawValue)
            if let m = value.wholeMatch(of: /light-dark\((#[0-9a-f]+), (#[0-9a-f]+)\)/) {
                XCTAssertEqual(token.value.light, try color(m.1), "--\(token.rawValue) light")
                XCTAssertEqual(token.value.dark, try color(m.2), "--\(token.rawValue) dark")
            } else {
                let m = try XCTUnwrap(value.wholeMatch(of: /color-mix\(in oklab, var\(--([a-z]+)\) (\d+)%, var\(--([a-z]+)\)\)/), value)
                let (of, share, over) = (try XCTUnwrap(ColorToken(rawValue: String(m.1))), try XCTUnwrap(Double(m.2)), try XCTUnwrap(ColorToken(rawValue: String(m.3))))
                XCTAssertEqual(token.value, of.over(over, share / 100), "--\(token.rawValue)")
            }
        }
    }

    func testMixingIsTheBrowsers() {
        // What Chrome computes for the same color-mix(in oklab, …).
        XCTAssertEqual(CSSColor(0x000000).mixed(0.5, with: CSSColor(0xFFFFFF)), CSSColor(0x636363))
        XCTAssertEqual(CSSColor(0x123456).mixed(1, with: CSSColor(0xFFFFFF)), CSSColor(0x123456))
        XCTAssertEqual(CSSColor(0x123456).mixed(0, with: CSSColor(0xABCDEF)), CSSColor(0xABCDEF))
    }

    func testSizesCornersAndSpacesAreTheCSSs() throws {
        let css = try tokens()
        func rem(_ name: String) throws -> Double { try XCTUnwrap(Double(try XCTUnwrap(css[name]).replacingOccurrences(of: "rem", with: ""))) * 16 }
        XCTAssertTrue(try XCTUnwrap(css["display"]).hasPrefix("clamp(\(TypeSize.display.points / 16)rem"), "a phone's end of --display")
        for (name, size) in [("reading", TypeSize.reading), ("title", .title), ("text", .text), ("small", .small)] {
            XCTAssertEqual(try rem(name), Double(size.points), name)
        }
        XCTAssertEqual(css["r-control"], "\(Int(Radius.control))px")
        XCTAssertEqual(css["r-panel"], "\(Int(Radius.panel))px")
    }

    private func components(_ color: Color, _ style: UIUserInterfaceStyle) -> [Int] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a].map { Int(($0 * 255).rounded()) }
    }

    func testColoursFollowTheColourScheme() {
        XCTAssertEqual(components(Palette.page, .light), [0xED, 0xF2, 0xEF, 255])
        XCTAssertEqual(components(Palette.page, .dark), [0x0B, 0x11, 0x0E, 255])
        XCTAssertEqual(components(Palette.shadow, .light), [0x14, 0x20, 0x1A, 0x29])
    }

    /// Words read at 4.5 to 1 on everything they sit on, in both schemes, the warnings' grounds too.
    func testWordsReadOnTheirGrounds() {
        func light(_ c: CSSColor) -> Double {
            let v = [c.red, c.green, c.blue].map { b -> Double in
                let v = Double(b) / 255
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
        }
        func ratio(_ a: CSSColor, _ b: CSSColor) -> Double {
            let (x, y) = (light(a), light(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
        for scheme in [ColorScheme.light, .dark] {
            for ground in [ColorToken.page, .surface, .hover, .watchSoft, .errorSoft] {
                XCTAssertGreaterThan(ratio(ColorToken.ink.value(scheme), ground.value(scheme)), 7, "ink on \(ground) \(scheme)")
            }
            for word in [ColorToken.muted, .accent, .error] {
                for ground in [ColorToken.page, .surface] {
                    XCTAssertGreaterThan(ratio(word.value(scheme), ground.value(scheme)), 4.5, "\(word) on \(ground) \(scheme)")
                }
            }
        }
    }
}
