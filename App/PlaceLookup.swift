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

    /// Locations a flexible stop may use, nearest first, from search results.
    /// Returns nil when there is only one sensible location (a specific place).
    static func flexibleOption(query: String, items: [MKMapItem], near reference: CLLocation?,
                               anyOfType: Bool) -> FlexibleStop? {
        guard let top = items.first else { return nil }
        let pool: [MKMapItem]
        let label: String
        if anyOfType || isCategory(query) {
            pool = items
            label = normalized(query).isEmpty ? query : normalized(query)
        } else {
            pool = items.filter { sameBrand($0, top) }
            label = top.name ?? query
        }
        let sorted = reference.map { here in pool.sorted { location($0).distance(from: here) < location($1).distance(from: here) } } ?? pool
        let nearby = Array(sorted.prefix(10))
        return nearby.count > 1 ? FlexibleStop(label: label, pool: nearby) : nil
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
