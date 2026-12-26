import Foundation

/// Home's parts in this app (shared/cards.ts page 'home'), as the web's Home has them. Food totals are on Nutrition now.
enum HomeCards {
    static let places: [String: CardPlace] = Dictionary(uniqueKeysWithValues: [
        "home.rhr", "home.spo2", "home.hrv", "home.sleep", "home.readiness", "home.resp", "home.nutrition", "home.journal",
        "home.week", "home.timeline", "home.insights", "home.load", "home.activity",
    ].map { ($0, .home) })
}
