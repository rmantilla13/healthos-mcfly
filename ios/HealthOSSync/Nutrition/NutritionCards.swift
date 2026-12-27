import Foundation

/// Nutrition's cards in this app (shared/cards.ts page 'nutrition').
enum NutritionCards {
    static let places: [String: AppPage] = [
        "nutrition.energy": .nutrition,
        "nutrition.protein": .nutrition,
        "nutrition.water": .nutrition,
        "nutrition.logged": .nutrition,
        "nutrition.macros": .nutrition,
        "nutrition.insights": .nutrition,
    ]
}
