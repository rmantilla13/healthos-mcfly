import SwiftUI
import UIKit

/// DM Sans, the web's face (`@fontsource-variable/dm-sans`, src/main.tsx), for all of the app's text.
///
/// It's bundled as Fonts/DMSans-Variable.ttf, rebuilt from the web's own latin file, with its licence (Fonts/OFL.txt)
/// beside it, and registered in UIAppFonts. One variable file: each weight is a point on its wght axis, 100 to 1000.
/// Characters outside latin fall back to the system face, as on the web.
///
/// There are five sizes and Home's sentence (TypeSize), as in src/ui/ui.css, in three weights: 400, 500 and 600. They
/// follow Dynamic Type: a size is the one at the default text size, scaled like the text style it's relative to.
/// SwiftUI text names the file's own instances (wght 100, 200 … 900), so it follows a text size change while the app
/// is open; a Font made from a UIFont would keep the size it was made at. UIKit (bar titles) sets the axis directly.
///
/// The file has no tabular figures (the web's subset has no tnum), so `.monospacedDigit()` doesn't change DM Sans digits:
/// numbers are proportional here, as on the web.
enum AppFont {
    static let family = "DM Sans 9pt"
    /// The file's default instance (wght 400).
    static let postScriptName = "DMSans9pt-Regular"
    /// The variation axis tag 'wght'.
    static let weightAxis: UInt32 = 0x77676874

    /// Where a weight sits on the wght axis, as CSS numbers it.
    static func axisValue(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: 200
        case .thin: 100
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }

    /// The file's named instance for a weight: the same point on the wght axis as `axisValue`.
    static func instanceName(_ weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight: postScriptName + "_ExtraLight"
        case .thin: postScriptName + "_Thin"
        case .light: postScriptName + "_Light"
        case .medium: postScriptName + "_Medium"
        case .semibold: postScriptName + "_SemiBold"
        case .bold: postScriptName + "_Bold"
        case .heavy: postScriptName + "_ExtraBold"
        case .black: postScriptName + "_Black"
        default: postScriptName
        }
    }

    /// DM Sans at a point on the wght axis, through the font descriptor's variation attribute. With a text style, scaled
    /// for the text size in `traits` (the app's own when nil). The system face if the font isn't registered.
    static func uiFont(size: CGFloat, weight: Font.Weight = .regular, relativeTo style: UIFont.TextStyle? = nil, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: postScriptName,
            variation: [NSNumber(value: weightAxis): NSNumber(value: Double(axisValue(weight)))],
        ])
        var font = UIFont(descriptor: descriptor, size: size)
        if font.familyName != family { font = .systemFont(ofSize: size, weight: weight.uiKit) }
        guard let style else { return font }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, compatibleWith: traits)
    }

    /// Bar titles, tab labels and segmented pickers are drawn by UIKit: DM Sans there too, at the web's heading weight
    /// (500). Set once at launch, before any bar is made. Bar titles follow the text size, as the system's do.
    @MainActor static func styleBars() {
        let bar = UINavigationBar.appearance()
        let ink = UIColor(Palette.ink)
        bar.titleTextAttributes = [.font: uiFont(size: TypeSize.title.points, weight: .semibold, relativeTo: .headline), .foregroundColor: ink]
        bar.largeTitleTextAttributes = [.font: uiFont(size: TypeSize.reading.points, weight: .medium, relativeTo: .largeTitle), .foregroundColor: ink]
        // The tab bar takes its label font only from a tab bar appearance (UITabBarItem's own is ignored). Its labels stay
        // at one size, as the system's do: at the large text sizes, a long press shows the label large instead. Only the
        // standard appearance is set, so UIKit still makes it see-through when a page is scrolled to its end.
        let tabs = UITabBarAppearance()
        tabs.configureWithDefaultBackground()
        let label = uiFont(size: 11, weight: .medium)
        for item in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
            item.normal.titleTextAttributes = [.font: label]
            item.selected.titleTextAttributes = [.font: label]
        }
        UITabBar.appearance().standardAppearance = tabs
        // A segmented picker keeps its height whatever the text size, so its words stay at one size too, as the
        // system's do (a scaled font would be cut off at the larger sizes).
        let segments = UISegmentedControl.appearance()
        segments.setTitleTextAttributes([.font: uiFont(size: 13, weight: .medium)], for: .normal)
        segments.setTitleTextAttributes([.font: uiFont(size: 13, weight: .semibold)], for: .selected)
    }
}

/// The app's text sizes (--display to --small in src/ui/ui.css, as they are on a phone).
enum TypeSize: CaseIterable {
    /// Home's sentence, and nothing else.
    case display
    /// A page's title, and one number with its unit.
    case reading
    /// A panel's title.
    case title
    case text, small

    var points: CGFloat {
        switch self {
        case .display: 28
        case .reading: 24
        case .title: 17
        case .text: 15
        case .small: 13
        }
    }

    /// The text style it grows with.
    var style: Font.TextStyle {
        switch self {
        case .display: .title
        case .reading: .title2
        case .title: .headline
        case .text: .subheadline
        case .small: .footnote
        }
    }

    var weight: Font.Weight {
        switch self {
        case .display, .reading: .medium
        case .title: .semibold
        case .text, .small: .regular
        }
    }
}

extension Font {
    /// DM Sans in one of the app's sizes, at that size's own weight unless one is given.
    ///
    ///     Text("Steps").font(.app(.text, weight: .medium))
    static func app(_ size: TypeSize, weight: Font.Weight? = nil) -> Font {
        .custom(AppFont.instanceName(weight ?? size.weight), size: size.points, relativeTo: size.style)
    }

    /// DM Sans at one size whatever the text size, for text drawn to fit a shape (an avatar's initial, a chart's axis).
    static func app(fixedSize size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(AppFont.instanceName(weight), fixedSize: size)
    }

    /// A chart's axis labels, on every `AxisValueLabel`: one size at every text size, as the web's .axis. Scaled, the
    /// ticks piled on each other and ran off the panel at the largest sizes; a chart's values are read out by VoiceOver.
    static let axis = app(fixedSize: 12)
}

extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

extension Font.Weight {
    var uiKit: UIFont.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}
