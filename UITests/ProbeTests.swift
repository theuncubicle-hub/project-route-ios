import MapKit
import XCTest

/// Temporary: does Apple Maps' ETA honor toll and highway choices?
final class ProbeTests: XCTestCase {
    func testPreferences() async throws {
        func item(_ a: Double, _ b: Double) -> MKMapItem { MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: a, longitude: b))) }
        let trips = [("COS I-25", item(38.8339, -104.8214), item(38.9620, -104.7950)), ("E-470 toll", item(39.5390, -104.7800), item(39.8500, -104.6740))]
        for (name, a, b) in trips {
            for (label, t, h) in [("any", false, false), ("no tolls", true, false), ("no highways", false, true)] {
                let r = MKDirections.Request()
                r.source = a; r.destination = b; r.transportType = .automobile
                r.tollPreference = t ? .avoid : .any
                r.highwayPreference = h ? .avoid : .any
                let eta = try await MKDirections(request: r).calculateETA()
                let route = try await MKDirections(request: r).calculate().routes[0]
                print("PROBE \(name) \(label): ETA \(Int(eta.expectedTravelTime)) s \(Int(eta.distance)) m | route \(Int(route.expectedTravelTime)) s \(Int(route.distance)) m tolls \(route.hasTolls) highways \(route.hasHighways)")
            }
        }
    }
}
