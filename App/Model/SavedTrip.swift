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

    var title: String {
        switch stops.count {
        case 0: return "Empty trip"
        case 1: return stops[0].name
        default: return "\(stops[0].name) to \(stops[stops.count - 1].name)"
        }
    }

    static func load(_ data: Data) -> [SavedTrip] {
        (try? JSONDecoder().decode([SavedTrip].self, from: data)) ?? []
    }

    static func encode(_ trips: [SavedTrip]) -> Data {
        (try? JSONEncoder().encode(trips)) ?? Data()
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
