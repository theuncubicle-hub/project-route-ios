import MapKit
import RouteCore

struct Place: Identifiable {
    let id = UUID()
    let item: MKMapItem
    var name: String { item.name ?? item.placemark.title ?? "Selected place" }
    var coordinate: CLLocationCoordinate2D { item.placemark.coordinate }
}

@MainActor
final class RoadService {
    private struct Pair: Hashable {
        let from: UUID
        let to: UUID
    }
    private var cache: [Pair: (Date, Leg)] = [:]
    private var active: MKDirections?
    private var nextRequest = Date.distantPast

    func cancel() { active?.cancel() }

    func matrix(_ places: [Place], fixedEnd: Bool, lockFirst: Bool, lockLast: Bool,
                requiredBefore: [Int: Set<Int>] = [:],
                progress: (Int, Int) -> Void) async throws -> ([[Leg]], [Int]?) {
        let count = places.count
        let stops = count - (fixedEnd ? 2 : 1)
        var result = Array(repeating: Array(repeating: Leg.missing, count: count), count: count)
        cache = cache.filter { $0.value.0.timeIntervalSinceNow > -300 }
        let locations = places.map { CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        let pairs = RouteEdges.requests(stops: stops, fixedEnd: fixedEnd, lockFirst: lockFirst, lockLast: lockLast,
                                        requiredBefore: requiredBefore) {
            locations[$0].distance(from: locations[$1])
        }
        for (completed, pair) in pairs.enumerated() {
            let i = pair.from, j = pair.to
            try Task.checkCancellation()
            progress(completed, pairs.count)
            let a = places[i], b = places[j]
            let key = Pair(from: a.id, to: b.id)
            if a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude {
                result[i][j] = .zero
            } else if let cached = cache[key] {
                result[i][j] = cached.1
            } else {
                if nextRequest > Date() {
                    try await Task.sleep(for: .seconds(max(0, nextRequest.timeIntervalSinceNow)))
                }
                try Task.checkCancellation()
                let request = MKDirections.Request()
                request.source = a.item
                request.destination = b.item
                request.transportType = .automobile
                let directions = MKDirections(request: request)
                active = directions
                nextRequest = Date().addingTimeInterval(1.5)
                do {
                    let eta = try await directions.calculateETA()
                    try Task.checkCancellation()
                    let leg = Leg(seconds: eta.expectedTravelTime, miles: eta.distance / 1609.344)
                    result[i][j] = leg
                    cache[key] = (Date(), leg)
                } catch let error as MKError where error.code == .directionsNotFound {
                    result[i][j] = .missing
                } catch let error as MKError where error.code == .loadingThrottled {
                    nextRequest = Date().addingTimeInterval(60)
                    throw error
                }
            }
        }
        let nearby = stops > 15 ? RouteEdges.nearbyOrder(stops: stops, lockFirst: lockFirst, lockLast: lockLast,
                                                        requiredBefore: requiredBefore) {
            locations[$0].distance(from: locations[$1])
        } : nil
        return (result, nearby)
    }
}
