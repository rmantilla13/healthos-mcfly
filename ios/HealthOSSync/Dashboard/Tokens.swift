import SwiftUI
import UIKit

// The web's design tokens (src/ui/ui.css), each written there once as light-dark(light, dark). DESIGN.md says when to
// use which. ThemeTests reads ui.css and checks every value here against it, so change both together.

/// A colour as the CSS writes it: `#rrggbb`, or `#rrggbbaa` with its alpha as the last two digits.
struct CSSColor: Equatable, CustomStringConvertible {
    let red: UInt8
    let green: UInt8
    let blue: UInt8
    var alpha: UInt8 = 255

    init(_ hex: UInt32, alpha: UInt8 = 255) {
        red = UInt8((hex >> 16) & 0xFF)
        green = UInt8((hex >> 8) & 0xFF)
        blue = UInt8(hex & 0xFF)
        self.alpha = alpha
    }

    var uiColor: UIColor { UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: CGFloat(alpha) / 255) }
    var color: Color { Color(uiColor) }
    /// Red, green and blue from 0 to 1, as the 3D body's shader wants them.
    var rgb: SIMD3<Float> { SIMD3(Float(red), Float(green), Float(blue)) / 255 }

    var description: String { String(format: alpha == 255 ? "#%02x%02x%02x" : "#%02x%02x%02x%02x", red, green, blue, alpha) }

    /// CSS `color-mix(in oklab, self share, other)`, for two solid colours.
    func mixed(_ share: Double, with other: CSSColor) -> CSSColor {
        let m = share * oklab + (1 - share) * other.oklab
        let l = m.x + 0.3963377774 * m.y + 0.2158037573 * m.z
        let a = m.x - 0.1055613458 * m.y - 0.0638541728 * m.z
        let b = m.x - 0.0894841775 * m.y - 1.2914855480 * m.z
        let c = SIMD3(l * l * l, a * a * a, b * b * b)
        func byte(_ v: Double) -> UInt32 {
            let v = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
            return UInt32((min(1, max(0, v)) * 255).rounded())
        }
        let red = byte(4.0767416621 * c.x - 3.3077115913 * c.y + 0.2309699292 * c.z)
        let green = byte(-1.2684380046 * c.x + 2.6097574011 * c.y - 0.3413193965 * c.z)
        let blue = byte(-0.0041960863 * c.x - 0.7034186147 * c.y + 1.7076147010 * c.z)
        return CSSColor(red << 16 | green << 8 | blue)
    }

    private var oklab: SIMD3<Double> {
        func linear(_ byte: UInt8) -> Double {
            let v = Double(byte) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
}

/// A token's light and dark values.
struct Themed<Value> {
    let light: Value
    let dark: Value

    init(_ light: Value, _ dark: Value) {
        self.light = light
        self.dark = dark
    }

    func callAsFunction(_ scheme: ColorScheme) -> Value { scheme == .dark ? dark : light }
}

extension Themed: Equatable where Value: Equatable {}

extension Themed where Value == CSSColor {
    init(_ light: UInt32, _ dark: UInt32) { self.init(CSSColor(light), CSSColor(dark)) }
    /// Follows the trait collection it's drawn in, like the CSS follows prefers-color-scheme.
    var color: Color {
        let light = light.uiColor, dark = dark.uiColor
        return Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// Every colour in ui.css, by its CSS name (`--page` is `.page`).
enum ColorToken: String, CaseIterable {
    case page, surface, line, mark, ink, muted, accent
    /// Someone's usual range, and only that.
    case usual
    /// Outside their usual. Never a series, never decoration.
    case watch
    /// Something failed, or needs help now.
    case error
    case shadow
    /// Mixed from the ones above: a quiet fill, and the ground behind words about the two warnings.
    case hover, watchSoft = "watch-soft", errorSoft = "error-soft"
    /// The 3D body: lit side, shaded side, and the light round its edge.
    case bodyLight = "body-light", bodyShade = "body-shade", bodyRim = "body-rim"
    /// Charts with more than one series: the accent, then these.
    case data2 = "data-2", data3 = "data-3"
    /// Sleep stages, one hue: the deeper the sleep, the stronger the colour.
    case stageAwake = "stage-awake", stageRem = "stage-rem", stageLight = "stage-light", stageDeep = "stage-deep"

    var value: Themed<CSSColor> {
        switch self {
        case .page: Themed(0xEDF2EF, 0x0B110E)
        case .surface: Themed(0xFFFFFF, 0x18201C)
        case .line: Themed(0xDCE4DF, 0x2E3A33)
        case .mark: Themed(0x74847B, 0x7F9288)
        case .ink: Themed(0x14201A, 0xE7EFEA)
        case .muted: Themed(0x506058, 0xA6B5AD)
        case .accent: Themed(0x0F7350, 0x3FAE82)
        case .usual: Themed(0xD5E6DC, 0x274034)
        case .watch: Themed(0xA34A02, 0xF3A55A)
        case .error: Themed(0xB0201C, 0xFF9187)
        case .shadow: Themed(CSSColor(0x14201A, alpha: 0x29), CSSColor(0x000000, alpha: 0x99))
        case .hover: ColorToken.ink.over(.surface, 0.04)
        case .watchSoft: ColorToken.watch.over(.surface, 0.13)
        case .errorSoft: ColorToken.error.over(.surface, 0.13)
        case .bodyLight: Themed(0xEFF4F0, 0xC9D6CC)
        case .bodyShade: Themed(0x93A39A, 0x1D2922)
        case .bodyRim: Themed(0x0C1A12, 0x2C3D33)
        case .data2: Themed(0x2F6FDB, 0x5A94EA)
        case .data3: Themed(0xB5479A, 0xD765A8)
        case .stageAwake: Themed(0x6A9D86, 0x3B765D)
        case .stageRem: Themed(0x3C8666, 0x4E9978)
        case .stageLight: Themed(0x156647, 0x76C19D)
        case .stageDeep: Themed(0x0A432E, 0xB6E6CE)
        }
    }

    var color: Color { value.color }

    /// This colour mixed into another, as ui.css's color-mix(in oklab, …) does.
    func over(_ ground: ColorToken, _ share: Double) -> Themed<CSSColor> {
        Themed(value.light.mixed(share, with: ground.value.light), value.dark.mixed(share, with: ground.value.dark))
    }
}

/// Corners (--r-*): a control's and a panel's. Anything round is a Capsule or a Circle.
enum Radius {
    static let control: CGFloat = 8
    static let panel: CGFloat = 14
}

/// The space between panels and inside them (--gap and --pad, as ui.css has them on a phone).
enum Space {
    static let gap: CGFloat = 16
    static let pad: CGFloat = 16
}
