import Foundation

/// A whole trip spoken in one sentence: the places to search for and which must come first.
/// This is the deterministic fallback used when on-device Apple Intelligence is unavailable.
/// Nothing is added to a trip until the user confirms the result.
public struct SpokenTrip: Equatable {
    /// `first` must be visited before `then`; both are indexes into `stops`.
    public struct Rule: Hashable {
        public let first: Int
        public let then: Int
        /// Nothing else between them, e.g. something picked up and delivered at the next stop.
        public let backToBack: Bool

        public init(first: Int, then: Int, backToBack: Bool = false) {
            self.first = first
            self.then = then
            self.backToBack = backToBack
        }
    }

    public var stops: [String]
    public var rules: [Rule]
    /// Minutes at a stop, by index, when a length was said.
    public var minutes: [Int: Int] = [:]
    /// "Be there by 12:45", and which stop it was said about (nil when no stop was named with it).
    public var arrive: SpokenClock?
    public var arriveStop: Int?
    /// "Leave at 11:30".
    public var leave: SpokenClock?
    /// "End at the movies" or "last stop is the movies": the stop said to be the final one.
    public var finalStop: Int?

    public init(stops: [String], rules: [Rule]) {
        self.stops = stops
        self.rules = rules
    }

    /// Whether any words set an order. A plain list of places doesn't.
    public static func saysOrder(_ speech: String) -> Bool {
        speech.range(of: #"\b(then|before|after|afterwards|first|next|last|lastly|finally|end|finish|drop|deliver|bring|give|take (it|them|that))\b"#,
                     options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether something is picked up in one place and left at another.
    public static func saysDelivery(_ speech: String) -> Bool {
        speech.range(of: #"\b(drop|deliver|bring|give|take (it|them|that))\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Lead-ins that name the final stop, removed before reading the place.
    private static let finalLead = #"^\s*(?:(?:i|we)(?:'ll|'d)?\s+)?(?:(?:want|need|have|like|would like)\s+to\s+)?(?:(?:finally|lastly)\b|(?:end|finish)(?:\s+up)?\s+(?=(?:at|in)\b)|(?:my|the|our)?\s*(?:last|final)\s+stop\s+(?:is|will be|should be|at)\b)\s*"#

    private enum Link { case none, then, before, after }

    public static func parse(_ speech: String) -> SpokenTrip {
        let timing = SpokenTiming.extract(speech.replacingOccurrences(of: "\n", with: " "))
        var text = " " + timing.text.split(separator: " ").joined(separator: " ") + " "
        // Sequence words become a marker; plain list separators become a comma.
        let sequence = [" and then ", " after that ", " afterwards ", ", then ", " then ", " next "]
        for word in sequence {
            text = text.replacingOccurrences(of: word, with: " | ", options: .caseInsensitive)
        }
        text = text.replacingOccurrences(of: " before ", with: " <before> ", options: .caseInsensitive)
        text = text.replacingOccurrences(of: " after ", with: " <after> ", options: .caseInsensitive)
        for separator in [";", ".", ",", " and ", " also ", " plus "] {
            text = text.replacingOccurrences(of: separator, with: " , ", options: .caseInsensitive)
        }

        // Walk the pieces, remembering how each one connects to the previous place.
        var stops: [String] = []
        var rules = Set<Rule>()
        var pendingLink = Link.none
        var lastPlace: Int?
        /// Stops listed since the last "then".
        var group: [Int] = []
        var pickupAt: Int?
        var token = ""
        var minutes: [Int: Int] = [:]
        var arriveStop: Int?
        var finalStop: Int?

        /// Ends the current clause. `next` is how the following clause connects to this one.
        func flush(_ next: Link) {
            var clause = token
            token = ""
            // Time markers belong to the place in this clause, or the one before it.
            let timed = clause.contains(SpokenTiming.arriveMarker)
            clause = clause.replacingOccurrences(of: SpokenTiming.arriveMarker, with: " ")
            var stay: Int?
            let pieces = clause.components(separatedBy: SpokenTiming.stayMarker)
            if pieces.count >= 3 {
                stay = Int(pieces[1])
                clause = pieces[0] + " " + pieces[2...].joined(separator: " ")
            }
            clause = clause.split(separator: " ").joined(separator: " ")
            var isFinal = false
            if let lead = clause.range(of: finalLead, options: [.regularExpression, .caseInsensitive]) {
                isFinal = true
                clause = String(clause[lead.upperBound...])
            }
            defer {
                if next != .none { pendingLink = next }
                if let lastPlace {
                    if timed { arriveStop = lastPlace }
                    if let stay { minutes[lastPlace] = stay }
                }
            }
            guard !clause.isEmpty else { return }
            let lower = clause.lowercased()
            let isPickup = ["pick up", "pickup", "grab", "get "].contains { lower.contains($0) }
            let isDropOff = ["drop", "deliver", "bring", "give", "take it"].contains { lower.contains($0) }
            // "Grab a coffee" with no shop named becomes a stop for any coffee shop,
            // unless it just continues the place named before it ("Dunkin', pick up a coffee").
            let generic = isPickup && (lastPlace == nil || pendingLink == .then) ? category(in: lower) : nil
            guard let place = placeName(in: clause) ?? generic else {
                // An errand with no new place ("pick up a coffee") belongs to the previous stop.
                if isPickup, let lastPlace { pickupAt = lastPlace }
                return
            }
            let index: Int
            if let found = stops.firstIndex(where: { $0.caseInsensitiveCompare(place) == .orderedSame }) {
                index = found
            } else {
                stops.append(place)
                index = stops.count - 1
            }
            // "then I still need X" / "then also X" just adds a stop; it doesn't set an order.
            let addsOnly = [" still ", " also ", " too", " as well"].contains { (" " + lower + " ").contains($0) }
            if let previous = lastPlace, previous != index, !(addsOnly && pendingLink == .then) {
                switch pendingLink {
                // "Then finish at the movies" only says which stop is last, not what comes right before it.
                case .then where isFinal: break
                // "The bank, Target, then home": after both, whichever of them is second.
                case .then where group.count > 1:
                    for earlier in group where earlier != index { rules.insert(Rule(first: earlier, then: index)) }
                // "Dunkin', then Rocky Mountain Classical" means straight there: back-to-back.
                case .then: rules.insert(Rule(first: previous, then: index, backToBack: true))
                // "the bank before Target" only sets the order.
                case .before: rules.insert(Rule(first: previous, then: index))
                case .after: rules.insert(Rule(first: index, then: previous))
                case .none: break
                }
            }
            if isDropOff, let pickup = pickupAt, pickup != index {
                rules.insert(Rule(first: pickup, then: index, backToBack: true))
                pickupAt = nil
            }
            if isPickup { pickupAt = index }
            if isFinal { finalStop = index }
            if pendingLink == .then { group = [] }
            group.append(index)
            lastPlace = index
            pendingLink = .none
        }

        var rest = Substring(text)
        while !rest.isEmpty {
            if rest.hasPrefix(" | ") { flush(.then); rest = rest.dropFirst(3); continue }
            if rest.hasPrefix(" <before> ") { flush(.before); rest = rest.dropFirst(10); continue }
            if rest.hasPrefix(" <after> ") { flush(.after); rest = rest.dropFirst(9); continue }
            if rest.hasPrefix(" , ") { flush(.none); rest = rest.dropFirst(3); continue }
            token.append(rest.removeFirst())
        }
        flush(.none)
        // One rule per pair; a pickup/drop-off link wins over a plain "then".
        var merged: [[Int]: Rule] = [:]
        for rule in rules where rule.first != rule.then && stops.indices.contains(rule.first) && stops.indices.contains(rule.then) {
            let key = [rule.first, rule.then]
            if merged[key] == nil || rule.backToBack { merged[key] = rule }
        }
        var trip = SpokenTrip(stops: stops, rules: merged.values.sorted { ($0.first, $0.then) < ($1.first, $1.then) })
        if let every = timing.everyStop {
            for index in stops.indices where minutes[index] == nil { minutes[index] = every }
        }
        trip.minutes = minutes
        trip.arrive = timing.arrive
        trip.arriveStop = arriveStop
        trip.leave = timing.leave
        trip.finalStop = finalStop
        return trip
    }

    /// Spoken words for a kind of place, and what to search for. Any matching business can be used.
    public static let kinds: [(words: [String], search: String)] = [
        (["coffee", "coffees", "latte", "lattes", "espresso"], "coffee"),
        (["donut", "donuts", "doughnut", "doughnuts"], "donuts"),
        (["gas", "fuel"], "gas station"),
        (["groceries", "grocery"], "grocery store"),
        (["prescription", "prescriptions", "medicine"], "pharmacy"),
        (["stamps"], "post office"),
        (["cash"], "ATM"),
    ]

    /// The kind of place an errand needs ("grab a coffee" → "coffee"), if it names one.
    public static func category(in text: String) -> String? {
        let words = Set(text.lowercased().components(separatedBy: CharacterSet.letters.inverted))
        return kinds.first { !words.isDisjoint(with: $0.words) }?.search
    }

    /// The place in a clause like "go to Dunkin Donuts pick up a coffee" or "drop it off to someone at Rocky Mountain Classical".
    static func placeName(in clause: String) -> String? {
        var words = " " + clause + " "
        // "I need to pick up Sam at 12 Main St": the lead-in isn't a place, so drop it before cutting errands.
        if let lead = words.range(of: #"^\s*(?:(?:i|we)(?:'ll|'d| will| would)?\s+)?(?:(?:still|also|first|just|then)\s+)*(?:(?:need|have|want|like|got|going)\s+to\s+|gotta\s+|gonna\s+)(?=(?:pick ?up|grab|get|buy|drop)\b)"#,
                                  options: [.regularExpression, .caseInsensitive]) {
            words = " " + words[lead.upperBound...]
        }
        // Cut errands that follow the place: "Dunkin Donuts pick up a coffee" → "Dunkin Donuts".
        for verb in [" pick up ", " pickup ", " grab ", " get ", " buy ", " drop ", " to pick ", " to grab ", " to get ", " for "] {
            if let range = words.range(of: verb, options: .caseInsensitive), range.lowerBound > words.startIndex,
               words[words.startIndex..<range.lowerBound].trimmingCharacters(in: .whitespaces).split(separator: " ").count > 1 {
                words = String(words[words.startIndex..<range.lowerBound]) + " "
            }
        }
        // Prefer the text after the last place preposition.
        var best: Range<String.Index>?
        for preposition in [" at ", " from ", " to ", " by ", " over to "] {
            var search = words.startIndex..<words.endIndex
            while let found = words.range(of: preposition, options: .caseInsensitive, range: search) {
                if best == nil || found.lowerBound > best!.lowerBound { best = found }
                search = found.upperBound..<words.endIndex
            }
        }
        var place = best.map { String(words[$0.upperBound...]) } ?? words
        let fillers = ["i still have to", "i also need to", "i also have to", "i still need to", "i still need",
                       "i also need", "i need to", "i have to", "i want to", "i'd like to", "i gotta", "i need",
                       "need to", "have to", "need", "still", "also", "first", "then", "go", "head", "i",
                       "stop", "swing", "hit", "run", "visit", "the store called", "please"]
        var changed = true
        place = place.trimmingCharacters(in: .whitespaces)
        while changed {
            changed = false
            for filler in fillers where place.lowercased().hasPrefix(filler + " ") || place.lowercased() == filler {
                place = String(place.dropFirst(filler.count)).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        for tail in [" please", " too", " as well", " real quick", " quick"] where place.lowercased().hasSuffix(tail) {
            place = String(place.dropLast(tail.count))
        }
        place = place.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        let errandOnly = ["pick up", "pickup", "grab", "get", "drop", "deliver", "it off", "someone", "a coffee", "coffee"]
        let lower = place.lowercased()
        guard !place.isEmpty, !errandOnly.contains(where: { lower.hasPrefix($0) }), lower != "it" else { return nil }
        return place
    }
}
