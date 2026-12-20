#if DEBUG
import MapKit

/// Debug-only sample trips for simulator screenshots. Launch with `-demoScreen` and one of:
/// home, plan, order, end, stop, when, route, routeend, search, locations, voice, trips, routines, settings, calendar, avoid, alert, close, routeclose (the route after the question).
/// Uses public Colorado Springs landmarks, never personal data.
enum DemoTrip {
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }
    /// "drive", "driveoffer" and "drivestops" open the driving screen with a simulated car.
    static var driveScreen: String? { screen.flatMap { $0.hasPrefix("drive") ? String($0.dropFirst(5)) : nil } }

    @MainActor static func seed(_ trip: TripStore) {
        guard let screen, !["home", "voice", "finish", "search", "trips", "routines", "settings", "calendar"].contains(screen), trip.stops.isEmpty else { return }
        func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
            item.name = name
            return Place(item: item)
        }
        trip.setStart(place("City Hall", 38.8339, -104.8214))
        if screen == "avoid" {
            // Up Interstate 25 and back, so avoiding highways makes a real difference.
            trip.addStop(place("North Shop", 38.9620, -104.7950))
            trip.setEnd(.start)
            return
        }
        if screen == "close" || screen == "routeclose" {
            // Any Starbucks. These two are in Denver, too far to use, so the app finds the real ones near the trip.
            let coffee = place("Starbucks", 39.7392, -104.9903)
            trip.addStop(place("Library", 38.8730, -104.7180))
            trip.addStop(coffee, flexible: FlexibleStop(label: "Starbucks", pool: [coffee.item, place("Starbucks", 39.7508, -104.9966).item]))
            let movies = place("Movie Theater", 38.9365, -104.7950)
            trip.addStop(movies)
            trip.setEnd(.open)
            if let time = tomorrowNoon { trip.setTiming(.arriveBy(time), finalStop: movies.id) }
            return
        }
        if screen != "locations" {
            // Two pickups, then the movies by 12:45 tomorrow.
            let sam = place("Library", 38.8730, -104.7180), alex = place("Museum", 38.8580, -104.8000)
            let movies = place("Movie Theater", 38.9196, -104.8162)
            [sam, alex, movies].forEach { trip.addStop($0) }
            if screen == "end" { return }
            if screen == "order" { trip.setOrder([alex.id, movies.id, sam.id]) }
            trip.setEnd(.open)
            trip.setMinutes(2, at: sam)
            trip.setMinutes(2, at: alex)
            if screen == "alert" {
                // Soon enough for a test to see the alert arrive.
                trip.setTiming(.leaveAt(Date().addingTimeInterval(150)), finalStop: movies.id)
            } else if screen != "order", let time = tomorrowNoon { trip.setTiming(.arriveBy(time), finalStop: movies.id) }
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
    }

    /// Sample calendar events, since a simulator has none.
    static var events: [UpcomingEvent]? {
        guard screen == "calendar", let time = tomorrowNoon else { return nil }
        func spot(_ name: String, _ lat: Double, _ lon: Double) -> MKMapItem {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
            item.name = name
            return item
        }
        let home = Place(item: spot("Home", 38.8339, -104.8214))
        return [
            UpcomingEvent(id: "1", title: "Holiday concert", start: time, location: "Movie Theater, 1710 Briargate Blvd, Colorado Springs",
                          spot: spot("Movie Theater", 38.9196, -104.8162), leave: time.addingTimeInterval(-1140), origin: home),
            UpcomingEvent(id: "2", title: "Lunch with Sam", start: time.addingTimeInterval(86400), location: "Museum, 215 S Tejon St, Colorado Springs",
                          spot: spot("Museum", 38.8580, -104.8000), leave: time.addingTimeInterval(86400 - 600), origin: home),
        ]
    }

    private static var tomorrowNoon: Date? {
        Calendar.current.date(byAdding: .day, value: 1, to: Date())
            .flatMap { Calendar.current.date(bySettingHour: 12, minute: 45, second: 0, of: $0) }
    }

    /// Sample saved trips and routines for screenshots.
    static func seedSaved() {
        guard let screen, ["home", "trips", "routines", "calendar"].contains(screen), let time = tomorrowNoon else { return }
        func spot(_ name: String) -> SavedPlace { SavedPlace(name: name, address: nil, latitude: 38.8730, longitude: -104.7180) }
        let trips = [
            SavedTrip(stops: ["Costco", "Home Depot", "Walmart", "Gas"].map(spot), name: "Saturday errands"),
            SavedTrip(stops: [spot("Library"), spot("Museum"), spot("Movie Theater")], name: "Movie with friends",
                      timing: "arrive", timingDate: time, leaveAlert: true, leaves: time.addingTimeInterval(-2940), arrives: time,
                      dial: [[10, 0], [2, 1], [16, 0], [2, 1], [19, 0]]),
            SavedTrip(stops: [spot("Coffee"), spot("School")], name: "School drop-off"),
        ]
        UserDefaults.standard.set(SavedTrip.encode(trips), forKey: AppSettings.tripsKey)
        UserDefaults.standard.set(true, forKey: AppSettings.learnKey)
        UserDefaults.standard.set(try? JSONEncoder().encode(["Pharmacy", "Post Office", "Pharmacy", "Post Office"]), forKey: AppSettings.recentKey)
        UserDefaults.standard.set("Grocery store", forKey: AppSettings.storeKey)
    }

    static var query: String { screen == "search" ? "Walmart" : "" }

    /// Sample sentence for the Plan by Voice screenshot (no microphone in the simulator).
    static var spoken: String {
        screen == "finish" ? "I need to go to Walmart, Target and then finish at City Hall by 12:45 PM" :
            screen == "voice" ? "Stop at Walmart for 10 minutes, then Target, and I need to be at City Hall by 12:45 tomorrow." : ""
    }
}
#endif
