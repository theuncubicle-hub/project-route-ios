#if DEBUG
import MapKit

/// Debug-only sample trip for simulator screenshots. Launch with `-demoScreen home|editor|search|voice|route|locations`.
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
        let gas = place("Gas Station", 38.8580, -104.8000)
        trip.addStop(gas, flexible: FlexibleStop(label: "gas station", anyOfType: true, pool: [
            gas.item, place("Gas Station", 38.8350, -104.8230).item, place("Gas Station", 38.9100, -104.7700).item,
        ]))
        trip.setEnd(.start)
        if screen == "editor", let pinned = trip.stops.first(where: { $0.name == "Walmart" }) {
            trip.goLast(pinned)
        }
        if screen == "editor", let costco = trip.stops.first(where: { $0.name == "Costco" }),
           let depot = trip.stops.first(where: { $0.name == "Home Depot" }) {
            trip.addRule(first: costco, then: depot)
        }
    }

    static var query: String { screen == "search" ? "Walmart" : "" }

    /// Sample sentence for the Plan by Voice screenshot (no microphone in the simulator).
    static var spoken: String {
        screen == "voice" ? "Grab a coffee and drop it off at City Hall, then I still need Walmart and UPS Target." : ""
    }
}
#endif
