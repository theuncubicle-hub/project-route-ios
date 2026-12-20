import Foundation
import MapKit

struct SavedPlace: Codable, Hashable {
    var name: String
    var address: String?
    var latitude: Double
    var longitude: Double
}

/// A trip the user chose to save on this device.
struct SavedTrip: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var start: SavedPlace?
    var stops: [SavedPlace]
    var end: SavedPlace?
    var endKind: String?
    /// Before/after rules as index pairs into `stops`: [first, then]. Optional so older saves still load.
    var order: [[Int]]?

    // Everything below was added later, so it is optional and older saves still load.
    var name: String?
    /// "leave" or "arrive" with `timingDate`; nil means leave now.
    var timing: String?
    var timingDate: Date?
    /// Minutes at each stop, matching `stops`.
    var minutes: [Int]?
    /// Arrival windows as [earliest, latest], matching `stops`; empty when a stop has none.
    var windows: [[Date]]?
    /// "Any location" choices, matching `stops`.
    var flexible: [SavedFlexible?]?
    var lockFirst: Bool?
    var lockLast: Bool?
    /// The stops stay in the saved order instead of the fastest one.
    var ownOrder: Bool?
    var objective: String?
    var avoid: AvoidRoads?
    /// Tell the user when to leave.
    var leaveAlert: Bool?
    /// The planned clock times, for the Trips list.
    var leaves: Date?
    var arrives: Date?
    /// Driving and stop lengths as [minutes, 1 for a stop], to draw the trip's dial.
    var dial: [[Double]]?

    var parts: [TripDial.Part] {
        (dial ?? []).compactMap { $0.count == 2 ? .init(minutes: $0[0], isStop: $0[1] == 1) : nil }
    }

    /// The first few stops, for a one-line description.
    var stopNames: String {
        let names = stops.prefix(4).map(\.name).joined(separator: ", ")
        return stops.count > 4 ? names + " and \(stops.count - 4) more" : names
    }

    /// The planned times, while they're still ahead.
    var upcoming: String? {
        guard timingDate != nil, let leaves, let arrives, arrives > Date() else { return nil }
        let day = Format.day(leaves)
        return day.prefix(1).uppercased() + day.dropFirst() + ": leave \(Format.time(leaves)), arrive \(Format.time(arrives))"
    }

    var title: String {
        if let name, !name.isEmpty { return name }
        switch stops.count {
        case 0: return "Empty trip"
        case 1: return stops[0].name
        default: return "\(stops[0].name) to \(stops[stops.count - 1].name)"
        }
    }

    /// The next planned trip still ahead.
    static func next(_ data: Data) -> SavedTrip? {
        load(data).filter { $0.upcoming != nil }.min { ($0.leaves ?? .distantFuture) < ($1.leaves ?? .distantFuture) }
    }

    static func load(_ data: Data) -> [SavedTrip] {
        (try? JSONDecoder().decode([SavedTrip].self, from: data)) ?? []
    }

    /// Adds or replaces one trip in the saved list.
    static func store(_ trip: SavedTrip) {
        let all = load(UserDefaults.standard.data(forKey: AppSettings.tripsKey) ?? Data())
        UserDefaults.standard.set(encode([trip] + all.filter { $0.id != trip.id }), forKey: AppSettings.tripsKey)
    }

    static func stored(_ id: UUID) -> SavedTrip? {
        load(UserDefaults.standard.data(forKey: AppSettings.tripsKey) ?? Data()).first { $0.id == id }
    }

    static func encode(_ trips: [SavedTrip]) -> Data {
        (try? JSONEncoder().encode(trips)) ?? Data()
    }
}

struct SavedFlexible: Codable, Hashable {
    var label: String
    var query: String
    var anyOfType: Bool
    var locked: Bool
    var pool: [SavedPlace]
}

extension FlexibleStop {
    init(saved: SavedFlexible) {
        self.init(label: saved.label, query: saved.query, anyOfType: saved.anyOfType,
                  pool: saved.pool.map { Place(saved: $0).item })
        locked = saved.locked
    }

    var saved: SavedFlexible {
        SavedFlexible(label: label, query: query, anyOfType: anyOfType, locked: locked,
                      pool: pool.map { Place(item: $0).saved })
    }
}

extension Place {
    init(saved: SavedPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: saved.latitude, longitude: saved.longitude)))
        item.name = saved.name
        self.init(item: item)
    }

    var saved: SavedPlace {
        SavedPlace(name: name, address: item.placemark.title,
                   latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var isCurrentLocation: Bool { item.name == "Current location" }
}

/// Home, Work and recently chosen places, kept on this device.
enum PlaceBook {
    static func place(_ data: Data) -> SavedPlace? {
        try? JSONDecoder().decode(SavedPlace.self, from: data)
    }

    static func encode(_ place: SavedPlace?) -> Data {
        place.flatMap { try? JSONEncoder().encode($0) } ?? Data()
    }

    static func recents(_ data: Data) -> [SavedPlace] {
        (try? JSONDecoder().decode([SavedPlace].self, from: data)) ?? []
    }

    /// Most recent first, no duplicates, at most 15.
    static func adding(_ place: SavedPlace, to data: Data) -> Data {
        let others = recents(data).filter { $0.name != place.name || abs($0.latitude - place.latitude) > 0.0005 || abs($0.longitude - place.longitude) > 0.0005 }
        return (try? JSONEncoder().encode(Array(([place] + others).prefix(15)))) ?? Data()
    }
}
