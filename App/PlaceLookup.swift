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

    /// Map search near `reference`, in relevance order.
    static func search(_ query: String, near reference: CLLocation?) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = isCategory(query) ? [.pointOfInterest] : [.pointOfInterest, .address]
        if let reference {
            request.region = MKCoordinateRegion(center: reference.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        }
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
        let sorted = reference.map { here in pool.sorted { location($0).distance(from: here) < location($1).distance(from: here) } } ?? pool
        let nearby = Array(distinctLocations(sorted).prefix(25))
        return nearby.count >= needed
            ? FlexibleStop(label: label, query: query, anyOfType: anyOfType || isCategory(query), pool: nearby) : nil
    }

    /// Every location of a flexible stop's brand or kind around the trip: Apple Maps returns a limited
    /// batch per search, so search near the start, each stop and the end, then merge and drop duplicates.
    static func searchAround(_ option: FlexibleStop, anchors: [CLLocationCoordinate2D]) async -> [MKMapItem] {
        var found = option.pool
        for anchor in anchors {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = option.query
            request.resultTypes = option.anyOfType ? [.pointOfInterest] : [.pointOfInterest, .address]
            request.region = MKCoordinateRegion(center: anchor, latitudinalMeters: 16_000, longitudinalMeters: 16_000)
            guard let items = try? await MKLocalSearch(request: request).start().mapItems else { continue }
            found += items.filter { belongs($0, to: option) }
        }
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

    /// The place to show for a spoken stop, plus its flexible locations if it has several.
    static func resolve(_ query: String, kind: TripUnderstanding.Kind, near reference: CLLocation?) async -> (Place, FlexibleStop?)? {
        let items = await search(query, near: reference)
        guard let top = items.first else { return nil }
        if kind == .specific { return (Place(item: top), nil) }
        let option = flexibleOption(query: query, items: items, near: reference, anyOfType: kind == .anyOfType)
        return (Place(item: option?.pool.first ?? top), option)
    }
}
