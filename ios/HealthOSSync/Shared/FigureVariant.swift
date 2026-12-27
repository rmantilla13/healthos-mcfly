import UIKit

/// Which digital human to show (FigureVariant in src/components/Figure.tsx): the one chosen, else the one that follows
/// gender, else the man. Onboarding (A), Home (B), Profile (D) and Body (I) all show it.
enum FigureVariant: String, CaseIterable {
    case woman, man

    /// The one chosen (`settings.figure`), else the woman for a woman, else the man (figureVariant).
    static func of(_ settings: ServerStatus.Settings?) -> FigureVariant {
        if let chosen = settings?.figure.flatMap(FigureVariant.init(rawValue:)) { return chosen }
        return settings?.gender == "woman" ? .woman : .man
    }
}
