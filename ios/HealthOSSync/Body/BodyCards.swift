/// Body's parts a person can hide (shared/cards.ts page 'body', which it shares with Vitals), and where this app shows
/// each. One hidden on Body is hidden on Vitals too.
enum BodyCards {
    static let places: [String: CardPlace] = {
        var places = Dictionary(uniqueKeysWithValues: (["body.figure"] + BodyPart.places.compactMap(\.card)).map { ($0, CardPlace(.body, tab: "explore")) })
        places["body.heart"] = CardPlace(.vitals)
        return places
    }()
}
