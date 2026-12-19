import MapKit
import RouteCore

/// Turns a spoken or typed place into a stop. A chain with several nearby locations, or a kind of
/// business ("coffee"), becomes a flexible stop: the optimizer later picks the location that fits the route.
enum PlaceLookup {
    /// Words that mean "any business of this kind" rather than one particular place.
    private static let kindWords: Set<String> = {
        var words: Set<String> = ["coffee shop", "cafe", "gas station", "grocery store", "pharmacy", "drugstore",
                                  "atm", "bank", "post office", "car wash", "fast food", "restaurant", "pizza",
                                  "tacos", "burgers", "breakfast", "lunch", "dinner", "hardware store", "pet store",
                                  "convenience store", "liquor store", "drive thru", "drive through"]
        for kind in SpokenTrip.kinds {
            words.formUnion(kind.words)
            words.insert(kind.search.lowercased())
        }
        return words
    }()

    private static func normalized(_ text: String) -> String {
        var value = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined()
        for article in ["a ", "an ", "the ", "some ", "any "] where value.hasPrefix(article) {
            value = String(value.dropFirst(article.count))
        }
        return value.trimmingCharacters(in: .whitespaces)
    }

    static func isCategory(_ query: String) -> Bool {
        kindWords.contains(normalized(query))
    }

    /// Same business, different branch: "Starbucks" and "Starbucks Coffee" match; "Rocky Mountain Classical"
    /// and "Rocky Mountain Chocolate" do not.
    static func sameBrand(_ a: MKMapItem, _ b: MKMapItem) -> Bool {
        let x = normalized(a.name ?? ""), y = normalized(b.name ?? "")
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || x.hasPrefix(y + " ") || y.hasPrefix(x + " ")
    }

    private static func location(_ item: MKMapItem) -> CLLocation {
        CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
    }

    /// How far from the trip a spoken or "best on route" place may be (about 25 miles).
    static let nearbyRadius: CLLocationDistance = 40_000

    /// Apple Maps search that only returns places within `radius` meters of `center`.
    /// Apple Maps treats the search area as a hint, so far-away results (a UPS in California) are dropped here.
    static func search(_ query: String, around center: CLLocationCoordinate2D, radius: CLLocationDistance,
                       pointsOnly: Bool) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = pointsOnly ? [.pointOfInterest] : [.pointOfInterest, .address]
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
        if #available(iOS 18.0, *) { request.regionPriority = .required }
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        return items.filter { location($0).distance(from: here) <= radius * 1.2 }
    }

    /// Map search near `reference`, in relevance order. Without a reference (location off), anywhere.
    static func search(_ query: String, near reference: CLLocation?) async -> [MKMapItem] {
        if let reference {
            return await search(query, around: reference.coordinate, radius: nearbyRadius, pointsOnly: isCategory(query))
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = isCategory(query) ? [.pointOfInterest] : [.pointOfInterest, .address]
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    /// Friendly names for kinds of places.
    private static let kindLabels = ["coffee": "coffee shop", "coffees": "coffee shop", "latte": "coffee shop",
                                     "donuts": "donut shop", "doughnuts": "donut shop", "gas": "gas station",
                                     "groceries": "grocery store", "grocery": "grocery store", "cash": "ATM"]

    /// "Walmart" for "walmart", keeping the brand's own capitalization when the search found it.
    private static func brandLabel(query: String, top: MKMapItem) -> String {
        let name = top.name ?? query
        let asked = normalized(query)
        guard !asked.isEmpty, normalized(name).hasPrefix(asked) else { return name }
        let words = name.split(separator: " ")
        let start = words.first.map { $0.lowercased() == "the" } == true ? 1 : 0
        let count = asked.split(separator: " ").count
        return words.dropFirst(start).prefix(count).joined(separator: " ")
    }

    /// One entry per spot: "Walmart Supercenter", "Walmart Pharmacy" and "Walmart Grocery Pickup" at the same
    /// address are the same stop.
    private static func distinctLocations(_ items: [MKMapItem]) -> [MKMapItem] {
        var kept: [MKMapItem] = []
        for item in items where !kept.contains(where: { location($0).distance(from: location(item)) < 200 }) {
            kept.append(item)
        }
        return kept
    }

    /// Locations a flexible stop may use, nearest first, from search results.
    /// Returns nil when there is only one sensible location (a specific place).
    static func flexibleOption(query: String, items: [MKMapItem], near reference: CLLocation?,
                               anyOfType: Bool) -> FlexibleStop? {
        guard let top = items.first else { return nil }
        let pool: [MKMapItem]
        let label: String
        let needed: Int
        if anyOfType || isCategory(query) {
            pool = items
            let asked = normalized(query)
            label = kindLabels[asked] ?? (asked.isEmpty ? query : asked)
            needed = 2
        } else {
            // A chain: the same brand at several spots. Two places that just share a name ("City Hall")
            // are not enough; a real chain has at least three nearby.
            let asked = normalized(query)
            pool = items.filter { item in
                sameBrand(item, top) || (!asked.isEmpty && (normalized(item.name ?? "") + " ").hasPrefix(asked + " "))
            }
            label = brandLabel(query: query, top: top)
            needed = 3
        }
        // Only locations near the trip; a same-named store far away is never a candidate.
        let near = reference.map { here in pool.filter { location($0).distance(from: here) <= nearbyRadius * 1.2 } } ?? pool
        let sorted = reference.map { here in near.sorted { location($0).distance(from: here) < location($1).distance(from: here) } } ?? near
        let nearby = Array(distinctLocations(sorted).prefix(25))
        return nearby.count >= needed
            ? FlexibleStop(label: label, query: query, anyOfType: anyOfType || isCategory(query), pool: nearby) : nil
    }

    /// Every location of a flexible stop's brand or kind around the trip: Apple Maps returns a limited
    /// batch per search, so search near the start, each stop and the end, then merge and drop duplicates.
    static func searchAround(_ option: FlexibleStop, anchors: [CLLocationCoordinate2D]) async -> [MKMapItem] {
        var found = option.pool
        for anchor in anchors {
            let items = await search(option.query, around: anchor, radius: 8_000, pointsOnly: option.anyOfType)
            found += items.filter { belongs($0, to: option) }
        }
        // Drop anything far from every part of the trip (older pools may hold distant matches).
        let spots = anchors.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        found = found.filter { item in spots.isEmpty || spots.contains { $0.distance(from: location(item)) <= nearbyRadius } }
        return distinctLocations(found)
    }

    /// Whether a search result is a location of this stop (same brand, or any result for a kind of place).
    static func belongs(_ item: MKMapItem, to option: FlexibleStop) -> Bool {
        if option.anyOfType { return true }
        let name = normalized(item.name ?? "")
        let brand = normalized(option.label)
        return (option.pool.first.map { sameBrand($0, item) } ?? false)
            || (!brand.isEmpty && (name + " ").hasPrefix(brand + " "))
    }

    private static let fillerWords: Set<String> = ["the", "a", "an", "at", "store", "shop", "and", "to", "of"]

    /// The meaningful words of a name: "The UPS Store" → ["ups"].
    static func keyWords(_ text: String) -> [String] {
        normalized(text).replacingOccurrences(of: "'", with: "")
            .split(separator: " ").map(String.init).filter { !fillerWords.contains($0) }
    }

    /// Speech recognition sometimes runs two names together ("UPS Target"). When the match for the whole
    /// phrase is missing one of its words, try each split; keep it only if both halves are real nearby
    /// places whose names contain what was said (and neither half is a kind of place, like "donuts").
    static func splitRunTogether(_ query: String, found: Place?, near reference: CLLocation?) async -> [(String, Place, FlexibleStop?)]? {
        let words = query.split(separator: " ").map(String.init)
        guard words.count >= 2, words.count <= 8 else { return nil }
        if let found {
            let name = Set(keyWords(found.name))
            let missing = keyWords(query).filter { word in !isGeneric(word) && !name.contains { $0.hasPrefix(word) || word.hasPrefix($0) } }
            guard !missing.isEmpty else { return nil }
        }
        for cut in 1..<words.count {
            let left = words[..<cut].joined(separator: " "), right = words[cut...].joined(separator: " ")
            guard !isCategory(left), !isCategory(right), !isGeneric(left), !isGeneric(right), !keyWords(left).isEmpty, !keyWords(right).isEmpty else { continue }
            guard let a = await resolve(left, kind: .unknown, near: reference), matches(a.0, left),
                  let b = await resolve(right, kind: .unknown, near: reference), matches(b.0, right) else { continue }
            return [(left, a.0, a.1), (right, b.0, b.1)]
        }
        return nil
    }

    /// Words that describe a place but don't name one, so "Kingpin Bowling Alley" and "City Hall" stay whole.
    private static let genericWords: Set<String> = [
        "bowling", "alley", "lanes", "movie", "movies", "theater", "theatre", "cinema", "school", "academy", "elementary", "middle",
        "high", "church", "city", "town", "county", "hall", "center", "centre", "mall", "plaza", "park", "library", "museum", "hospital",
        "clinic", "office", "building", "store", "shop", "market", "supermarket", "restaurant", "cafe", "bar", "grill", "gym", "fitness",
        "salon", "airport", "station", "bank", "house", "club", "pool", "field", "stadium", "arena", "hotel", "north", "south", "east", "west", "the",
    ]

    private static func isGeneric(_ text: String) -> Bool {
        text.lowercased().split(separator: " ").allSatisfy { genericWords.contains(String($0)) }
    }

    private static func matches(_ place: Place, _ said: String) -> Bool {
        let name = Set(keyWords(place.name))
        // "Kingpin bowling alley" is the place Apple Maps calls "King Pin".
        return keyWords(said).allSatisfy { word in isGeneric(word) || name.contains { $0.hasPrefix(word) || word.hasPrefix($0) } }
    }

    /// The place to show for a spoken stop, plus its flexible locations if it has several.
    static func resolve(_ query: String, kind: TripUnderstanding.Kind, near reference: CLLocation?) async -> (Place, FlexibleStop?)? {
        let items = await search(query, near: reference)
        guard let top = items.first else { return nil }
        // Same-named places (two "City Hall"s): take the nearest one.
        var nearest = top
        if let reference {
            nearest = items.filter { sameBrand($0, top) }
                .min { location($0).distance(from: reference) < location($1).distance(from: reference) } ?? top
        }
        if kind == .specific { return (Place(item: nearest), nil) }
        let option = flexibleOption(query: query, items: items, near: reference, anyOfType: kind == .anyOfType)
        return (Place(item: option?.pool.first ?? nearest), option)
    }
}
