import XCTest
import MapKit
final class StepProbeTests: XCTestCase {
    func testSteps() async throws {
        let pts: [(Double, Double)] = [(38.8339, -104.8214), (38.9620, -104.7950), (38.8730, -104.7180)]
        for (a, b) in zip(pts, pts.dropFirst()) {
            let r = MKDirections.Request()
            r.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: a.0, longitude: a.1)))
            r.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: b.0, longitude: b.1)))
            r.transportType = .automobile
            guard let route = try await MKDirections(request: r).calculate().routes.first else { print("PROBE none"); continue }
            print("PROBE ROUTE \(route.name) d=\(route.distance) t=\(route.expectedTravelTime) pts=\(route.polyline.pointCount) notices=\(route.advisoryNotices)")
            for s in route.steps {
                let n = s.polyline.pointCount
                let p = s.polyline.points()
                let f = p[0].coordinate, l = p[n - 1].coordinate
                print(String(format: "PROBE STEP d=%.0f n=%d first=%.5f,%.5f last=%.5f,%.5f | ", s.distance, n, f.latitude, f.longitude, l.latitude, l.longitude) + "\(s.instructions) | \(s.notice ?? "-")")
            }
        }
    }
}
