import Foundation
import RouteCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a spoken sentence into stops and before/after rules.
/// Uses Apple's on-device model when available (nothing leaves the iPhone), otherwise the
/// deterministic `SpokenTrip` parser. The result is always shown to the user to confirm.
enum TripUnderstanding {
    struct Result {
        var trip: SpokenTrip
        var errands: [String]
        var usedAppleIntelligence: Bool
    }

    static var appleIntelligenceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static func understand(_ speech: String) async -> Result {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), appleIntelligenceAvailable, let result = try? await withModel(speech),
           !result.trip.stops.isEmpty {
            return result
        }
        #endif
        let trip = SpokenTrip.parse(speech)
        return Result(trip: trip, errands: Array(repeating: "", count: trip.stops.count), usedAppleIntelligence: false)
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func withModel(_ speech: String) async throws -> Result {
        let session = LanguageModelSession(instructions: """
            You turn what a driver says into a list of places for a route planner.
            List each distinct place they need to drive to, using the business name or street address exactly as they said it.
            Do not include errands in the place name, do not invent places, and do not add the driver's home unless they say to stop there.
            Add an order rule only when the order is required: they said then, first, before or after, or something is picked up at one place and dropped off or delivered at another.
            Rule indexes are zero-based positions in your stops list.
            """)
        let response = try await session.respond(to: speech, generating: HeardTrip.self)
        let heard = response.content
        let stops = heard.stops.map { $0.place.trimmingCharacters(in: .whitespacesAndNewlines) }
        let rules = heard.orderRules.compactMap { rule -> SpokenTrip.Rule? in
            guard stops.indices.contains(rule.firstIndex), stops.indices.contains(rule.thenIndex),
                  rule.firstIndex != rule.thenIndex else { return nil }
            return SpokenTrip.Rule(first: rule.firstIndex, then: rule.thenIndex)
        }
        let keep = stops.indices.filter { !stops[$0].isEmpty }
        guard keep.count == stops.count else {
            // Drop empty names and renumber rules so indexes stay valid.
            let map = Dictionary(uniqueKeysWithValues: keep.enumerated().map { ($1, $0) })
            let trimmed = rules.compactMap { rule -> SpokenTrip.Rule? in
                guard let a = map[rule.first], let b = map[rule.then] else { return nil }
                return SpokenTrip.Rule(first: a, then: b)
            }
            return Result(trip: SpokenTrip(stops: keep.map { stops[$0] }, rules: trimmed),
                          errands: keep.map { heard.stops[$0].errand }, usedAppleIntelligence: true)
        }
        return Result(trip: SpokenTrip(stops: stops, rules: Array(Set(rules))),
                      errands: heard.stops.map(\.errand), usedAppleIntelligence: true)
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct HeardTrip {
    @Guide(description: "Each place to drive to, in the order the driver mentioned them")
    var stops: [HeardStop]
    @Guide(description: "Required orders only, such as a pickup that must happen before a drop-off")
    var orderRules: [HeardRule]
}

@available(iOS 26.0, *)
@Generable
struct HeardStop {
    @Guide(description: "Business name or street address only, for example Dunkin' or 12 Main St")
    var place: String
    @Guide(description: "Short errand at this place, such as pick up coffee, or an empty string")
    var errand: String
}

@available(iOS 26.0, *)
@Generable
struct HeardRule {
    @Guide(description: "Index of the stop that must come first")
    var firstIndex: Int
    @Guide(description: "Index of the stop that must come after it")
    var thenIndex: Int
}
#endif
