#if DEBUG
import MapKit

/// Debug-only sample trip for simulator screenshots. Launch with `-demoScreen home|route|comparison`.
/// Uses public Colorado Springs landmarks, never personal data.
enum DemoTrip {
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }

    @MainActor static func seed(_ trip: TripStore) {
        guard screen != nil, trip.stops.isEmpty else { return }
        func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
            item.name = name
            return Place(item: item)
        }
        trip.setStart(place("City Hall", 38.8339, -104.8214))
        trip.addStop(place("Costco", 38.9196, -104.8162))
        trip.addStop(place("Home Depot", 38.8730, -104.7180))
        trip.addStop(place("Walmart", 38.8945, -104.7595))
        trip.addStop(place("Gas Station", 38.8580, -104.8000))
        trip.setEnd(.start)
        if screen == "editor", let pinned = trip.stops.first(where: { $0.name == "Walmart" }) {
            trip.goLast(pinned)
        }
    }

    static var query: String { screen == "search" ? "Walmart" : "" }
}
#endif
