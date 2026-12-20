import MapKit
import RouteCore

struct Place: Identifiable {
    let id: UUID
    let item: MKMapItem
    var name: String { item.name ?? item.placemark.title ?? "Selected place" }
    var coordinate: CLLocationCoordinate2D { item.placemark.coordinate }

    init(item: MKMapItem, id: UUID = UUID()) {
        self.item = item
        self.id = id
    }
}

/// Drive times from Apple Maps, asked for sparingly.
/// Apple limits how many directions requests an app may make per minute, so every request
/// (drive times and map lines) goes through one gate, and answers are cached for five minutes.
@MainActor
final class RoadService {
    private struct Key: Hashable {
        let from: String
        let to: String
        /// Planned departure, or 0 for right now.
        var when = 0.0
        var avoid = AvoidRoads()
    }
    /// When the trip is driven, for trips planned ahead. Apple Maps then estimates for that time.
    var departing: Date?
    /// Roads the current trip stays off.
    var avoid = AvoidRoads()
    private var cache: [Key: (Date, Leg)] = [:]
    private var active: MKDirections?
    private var recent: [Date] = []
    /// The last lookup error, when Apple Maps couldn't answer after retries.
    private(set) var lastFailure: Error?

    /// Spacing between requests, and how many may run in any 60 seconds.
    private let spacing = 0.25
    /// Lookups in flight at once.
    private let parallel = 4
    private let perMinute = 45

    func cancel() { active?.cancel() }

    func clearFailure() { lastFailure = nil }

    /// Whether this many lookups fit under Apple's limit without a pause.
    func hasRoom(for count: Int) -> Bool {
        recent.filter { Date().timeIntervalSince($0) < 60 }.count + count <= perMinute
    }

    private static func key(_ item: MKMapItem) -> String {
        let c = item.placemark.coordinate
        return String(format: "%.5f,%.5f", c.latitude, c.longitude)
    }

    /// A quick straight-line guess, kept on the low side so real drive times are only looked up for promising routes.
    nonisolated static func estimate(_ a: MKMapItem, _ b: MKMapItem) -> Leg {
        let from = CLLocation(latitude: a.placemark.coordinate.latitude, longitude: a.placemark.coordinate.longitude)
        let to = CLLocation(latitude: b.placemark.coordinate.latitude, longitude: b.placemark.coordinate.longitude)
        let miles = from.distance(from: to) / 1609.344 * 1.15
        return Leg(seconds: miles / 50 * 3600, miles: miles)
    }

    /// Waits for a free slot under Apple's limit.
    private func waitTurn() async throws {
        while true {
            try Task.checkCancellation()
            let now = Date()
            recent = recent.filter { now.timeIntervalSince($0) < 60 }
            var wait = 0.0
            if let last = recent.last { wait = max(wait, spacing - now.timeIntervalSince(last)) }
            if recent.count >= perMinute, let oldest = recent.first { wait = max(wait, 60 - now.timeIntervalSince(oldest)) }
            if wait <= 0 { recent.append(now); return }
            try await Task.sleep(for: .seconds(wait))
        }
    }

    /// Drive legs for the requested node pairs, a few at a time. Unreachable pairs come back as `.missing`;
    /// pairs Apple Maps couldn't answer (busy or offline) are left out so the caller can estimate them.
    func legs(_ edges: [RouteEdges.Edge], items: [MKMapItem], avoiding: AvoidRoads? = nil, progress: (Int) -> Void) async throws -> [RouteEdges.Edge: Leg] {
        let roads = avoiding ?? avoid
        cache = cache.filter { $0.value.0.timeIntervalSinceNow > -300 }
        var found: [RouteEdges.Edge: Leg] = [:]
        var pending: [(RouteEdges.Edge, Key)] = []
        for edge in edges {
            let key = Key(from: Self.key(items[edge.from]), to: Self.key(items[edge.to]),
                          when: departing?.timeIntervalSince1970 ?? 0, avoid: roads)
            if key.from == key.to {
                found[edge] = .zero
            } else if let cached = cache[key] {
                found[edge] = cached.1
            } else {
                pending.append((edge, key))
            }
        }
        try await withThrowingTaskGroup(of: (RouteEdges.Edge, Key, Leg?).self) { group in
            var next = 0
            func launch() {
                guard next < pending.count else { return }
                let (edge, key) = pending[next]
                let a = items[edge.from], b = items[edge.to]
                next += 1
                group.addTask { @MainActor in (edge, key, try await self.lookup(a, b, avoiding: roads)) }
                // `lookup` returns nil when Apple Maps couldn't answer.
            }
            for _ in 0..<parallel { launch() }
            while let done = try await group.next() {
                let (edge, key, answer) = done
                if let leg = answer {
                    found[edge] = leg
                    if leg.seconds.isFinite { cache[key] = (Date(), leg) }
                }
                progress(1)
                launch()
            }
        }
        return found
    }

    /// One drive-time lookup, with a pause and retry if Apple Maps is busy.
    private func lookup(_ a: MKMapItem, _ b: MKMapItem, avoiding: AvoidRoads) async throws -> Leg? {
        var attempts = 0
        while true {
            try await waitTurn()
            let request = MKDirections.Request()
            request.source = a
            request.destination = b
            request.transportType = .automobile
            avoiding.apply(to: request)
            // If Apple Maps can't answer for a future time, the last try asks without one.
            if attempts < 2, let departing, departing > Date() { request.departureDate = departing }
            let directions = MKDirections(request: request)
            active = directions
            do {
                let eta = try await directions.calculateETA()
                return Leg(seconds: eta.expectedTravelTime, miles: eta.distance / 1609.344)
            } catch let error as MKError where error.code == .directionsNotFound {
                return .missing
            } catch let error as MKError where error.code == .loadingThrottled && attempts == 0 {
                attempts += 1
                try await Task.sleep(for: .seconds(15))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                guard attempts < 2 else {
                    lastFailure = error
                    return nil
                }
                attempts += 1
                try await Task.sleep(for: .seconds(attempts == 1 ? 2 : 5))
            }
        }
    }

    /// The full route with its turns, with traffic as it is now.
    func route(from a: MKMapItem, to b: MKMapItem) async -> MKRoute? {
        guard (try? await waitTurn()) != nil else { return nil }
        let request = MKDirections.Request()
        request.source = a
        request.destination = b
        request.transportType = .automobile
        avoid.apply(to: request)
        return try? await MKDirections(request: request).calculate().routes.first
    }

    /// The drawn road line for one leg of the chosen route.
    func line(from a: MKMapItem, to b: MKMapItem) async -> MKPolyline? {
        guard (try? await waitTurn()) != nil else { return nil }
        let request = MKDirections.Request()
        request.source = a
        request.destination = b
        request.transportType = .automobile
        avoid.apply(to: request)
        return try? await MKDirections(request: request).calculate().routes.first?.polyline
    }
}
