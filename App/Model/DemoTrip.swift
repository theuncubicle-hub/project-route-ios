#if DEBUG
import MapKit

/// Debug-only sample trip for simulator screenshots. Launch with `-demoScreen home|editor|search|voice|route|locations|planned|stops|timing|trips`.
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
        if screen == "planned" || screen == "stops" || screen == "timing" {
            // Two pickups, then the movies by 12:45 tomorrow.
            let sam = place("Library", 38.8730, -104.7180), alex = place("Museum", 38.8580, -104.8000)
            let movies = place("Movie Theater", 38.9196, -104.8162)
            [sam, alex, movies].forEach { trip.addStop($0) }
            trip.setEnd(.open)
            trip.setMinutes(2, at: sam)
            trip.setMinutes(2, at: alex)
            if let time = tomorrowNoon { trip.setTiming(.arriveBy(time), finalStop: movies.id) }
            return
        }
        trip.addStop(place("Costco", 38.9196, -104.8162))
        trip.addStop(place("Home Depot", 38.8730, -104.7180))
        trip.addStop(place("Walmart", 38.8945, -104.7595))
        let gas = place("Gas Station", 38.8580, -104.8000)
        trip.addStop(gas, flexible: FlexibleStop(label: "gas station", anyOfType: true, pool: [
            gas.item, place("Gas Station", 38.8350, -104.8230).item, place("Gas Station", 38.9100, -104.7700).item,
        ]))
        trip.setEnd(.start)
        if screen == "editor", let depot = trip.stops.first(where: { $0.name == "Home Depot" }) { trip.setMinutes(20, at: depot) }
        if screen == "editor", let pinned = trip.stops.first(where: { $0.name == "Walmart" }) {
            trip.goLast(pinned)
        }
        if screen == "editor", let costco = trip.stops.first(where: { $0.name == "Costco" }),
           let depot = trip.stops.first(where: { $0.name == "Home Depot" }) {
            trip.addRule(first: costco, then: depot)
        }
    }

    private static var tomorrowNoon: Date? {
        Calendar.current.date(byAdding: .day, value: 1, to: Date())
            .flatMap { Calendar.current.date(bySettingHour: 12, minute: 45, second: 0, of: $0) }
    }

    /// Sample saved trips for the Trips screenshot.
    static func seedTrips() -> Bool {
        guard screen == "trips", let time = tomorrowNoon else { return false }
        let spot = SavedPlace(name: "Library", address: nil, latitude: 38.8730, longitude: -104.7180)
        let trips = [
            SavedTrip(stops: [spot, spot, spot, spot], name: "Saturday errands"),
            SavedTrip(stops: [spot, spot, spot], name: "Movie with friends", timing: "arrive", timingDate: time,
                      leaves: time.addingTimeInterval(-3060), arrives: time),
        ]
        UserDefaults.standard.set(SavedTrip.encode(trips), forKey: AppSettings.tripsKey)
        return true
    }

    static var query: String { screen == "search" ? "Walmart" : "" }

    /// Sample sentence for the Plan by Voice screenshot (no microphone in the simulator).
    static var spoken: String {
        screen == "voice" ? "Stop at Walmart for 10 minutes, then Target, and I need to be at City Hall by 12:45 tomorrow." : ""
    }
}
#endif
