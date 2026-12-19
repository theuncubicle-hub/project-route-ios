import Foundation
import RouteCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a spoken sentence into stops and before/after rules.
/// Uses Apple's on-device model when available (nothing leaves the iPhone), otherwise the
/// deterministic `SpokenTrip` parser. The result is always shown to the user to confirm.
enum TripUnderstanding {
    /// How exact a spoken place is.
    enum Kind {
        /// One particular place ("Rocky Mountain Classical Academy", "12 Main St").
        case specific
        /// Any business of a type ("coffee"): the route picks the best one.
        case anyOfType
        /// Not known yet: decided by the map search (a chain with many nearby locations becomes flexible).
        case unknown
    }

    struct Result {
        var trip: SpokenTrip
        var errands: [String]
        var kinds: [Kind]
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
            var checked = result
            // A plain list of places sets no order, whatever the model thinks.
            if !SpokenTrip.saysOrder(speech) { checked.trip.rules = [] }
            return timed(checked, from: SpokenTrip.parse(speech), delivery: SpokenTrip.saysDelivery(speech))
        }
        #endif
        let trip = SpokenTrip.parse(speech)
        let kinds: [Kind] = trip.stops.map { PlaceLookup.isCategory($0) ? .anyOfType : .unknown }
        return Result(trip: trip, errands: Array(repeating: "", count: trip.stops.count), kinds: kinds,
                      usedAppleIntelligence: false)
    }

    /// Clock times and stop lengths always come from the exact parser, never the language model.
    /// Its stops are matched to the model's by name.
    private static func timed(_ result: Result, from parsed: SpokenTrip, delivery: Bool) -> Result {
        var result = result
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)).subtracting(["", "the", "a", "my", "store", "to"])
        }
        func match(_ index: Int) -> Int? {
            let name = words(parsed.stops[index])
            let scores = result.trip.stops.map { name.intersection(words($0)).count }
            if let best = scores.max(), best > 0 { return scores.firstIndex(of: best) }
            return parsed.stops.count == result.trip.stops.count ? index : nil
        }
        result.trip.arrive = parsed.arrive
        result.trip.leave = parsed.leave
        result.trip.arriveStop = parsed.arriveStop.flatMap(match)
        result.trip.finalStop = parsed.finalStop.flatMap(match)
        // Order comes from the exact words too when both heard the same stops. The model tends to read
        // "and then finish at the movies" as "straight from the stop before it".
        let pairs = parsed.stops.indices.map(match)
        if parsed.stops.count == result.trip.stops.count, Set(pairs.compactMap { $0 }).count == parsed.stops.count {
            result.trip.rules = parsed.rules.compactMap { rule in
                guard let first = pairs[rule.first], let then = pairs[rule.then] else { return nil }
                return SpokenTrip.Rule(first: first, then: then, backToBack: rule.backToBack)
            }
        } else if !delivery {
            let last = result.trip.finalStop
            result.trip.rules = result.trip.rules.filter { $0.first != last && $0.then != last }
                .map { SpokenTrip.Rule(first: $0.first, then: $0.then) }
        }
        let every = Set(parsed.minutes.values)
        if parsed.minutes.count == parsed.stops.count, every.count == 1, let same = every.first, parsed.stops.count > 1 {
            for index in result.trip.stops.indices { result.trip.minutes[index] = same }
        } else {
            for (index, minutes) in parsed.minutes { if let found = match(index) { result.trip.minutes[found] = minutes } }
        }
        return result
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func withModel(_ speech: String) async throws -> Result {
        let session = LanguageModelSession(instructions: """
            You turn what a driver says into a list of places for a route planner.
            List each distinct place they need to drive to, using the business name or street address exactly as they said it.
            If they need a kind of business without naming one (for example "grab a coffee" with no shop named), add a stop whose place is that kind, like "coffee shop", with kind anyOfType.
            Use kind specific for one particular place (a school, a person's house, an address), and brand for a chain where any location will do (Starbucks, Hobby Lobby, UPS Store).
            Do not include errands in the place name, do not invent places, and do not add the driver's home unless they say to stop there.
            Add an order rule only when the order is required: they said then, first, before or after, or something is picked up at one place and dropped off or delivered at another.
            Set backToBack to true when something picked up is delivered or dropped off at the other stop, or when they say "then", "next" or "right after" to go straight from one place to the other, so nothing should come between them. Use false only for "before" or "after" without going straight there.
            Ignore clock times and how long they will stay; those are handled separately.
            Rule indexes are zero-based positions in your stops list.
            """)
        let response = try await session.respond(to: speech, generating: HeardTrip.self)
        let heard = response.content
        let stops = heard.stops.map { $0.place.trimmingCharacters(in: .whitespacesAndNewlines) }
        let rules = heard.orderRules.compactMap { rule -> SpokenTrip.Rule? in
            guard stops.indices.contains(rule.firstIndex), stops.indices.contains(rule.thenIndex),
                  rule.firstIndex != rule.thenIndex else { return nil }
            return SpokenTrip.Rule(first: rule.firstIndex, then: rule.thenIndex, backToBack: rule.backToBack)
        }
        func kind(_ stop: HeardStop) -> Kind {
            switch stop.kind {
            case .specific: return .specific
            case .anyOfType: return .anyOfType
            case .brand: return .unknown
            }
        }
        let keep = stops.indices.filter { !stops[$0].isEmpty }
        guard keep.count == stops.count else {
            // Drop empty names and renumber rules so indexes stay valid.
            let map = Dictionary(uniqueKeysWithValues: keep.enumerated().map { ($1, $0) })
            let trimmed = rules.compactMap { rule -> SpokenTrip.Rule? in
                guard let a = map[rule.first], let b = map[rule.then] else { return nil }
                return SpokenTrip.Rule(first: a, then: b, backToBack: rule.backToBack)
            }
            return Result(trip: SpokenTrip(stops: keep.map { stops[$0] }, rules: trimmed),
                          errands: keep.map { heard.stops[$0].errand }, kinds: keep.map { kind(heard.stops[$0]) },
                          usedAppleIntelligence: true)
        }
        return Result(trip: SpokenTrip(stops: stops, rules: Array(Set(rules))),
                      errands: heard.stops.map(\.errand), kinds: heard.stops.map(kind), usedAppleIntelligence: true)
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
    @Guide(description: "specific for one particular place, brand for a chain where any location works, anyOfType for any business of a kind")
    var kind: HeardKind
}

@available(iOS 26.0, *)
@Generable
enum HeardKind {
    case specific
    case brand
    case anyOfType
}

@available(iOS 26.0, *)
@Generable
struct HeardRule {
    @Guide(description: "Index of the stop that must come first")
    var firstIndex: Int
    @Guide(description: "Index of the stop that must come after it")
    var thenIndex: Int
    @Guide(description: "True when something picked up at the first stop is delivered at the second, so nothing else goes between")
    var backToBack: Bool
}
#endif
