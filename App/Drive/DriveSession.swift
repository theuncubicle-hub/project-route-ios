import MapKit
import Observation
import RouteCore
import UIKit

/// One trip being driven: where the car is, the next turn, the stops left, and better orders worth offering.
@MainActor
@Observable
final class DriveSession: NSObject, Identifiable, @preconcurrency CLLocationManagerDelegate {
    struct Stop: Identifiable, Equatable {
        let id: UUID
        let place: Place
        /// Minutes planned here. Not used at the last stop.
        var minutes: Int
        static func == (a: Stop, b: Stop) -> Bool { a.id == b.id && a.minutes == b.minutes }
    }

    struct Finished: Identifiable {
        let id: UUID
        let name: String
        let time: Date
    }

    /// The drive to the next stop.
    struct Road {
        let path: RoadPath
        let turns: [Maneuver]
        let seconds: Double
    }

    struct Offer {
        let order: [UUID]
        let saves: Double
        let arrive: Date
        let instead: Date
    }

    enum Phase { case driving, atStop, finished }
    enum Trouble { case noPermission, lookingForYou, noRoute }

    private(set) var phase = Phase.driving
    private(set) var stops: [Stop]
    private(set) var done: [Finished] = []
    private(set) var road: Road?
    private(set) var car: CLLocation?
    /// Meters driven along the current road.
    private(set) var along = 0.0
    /// Where to draw the car, and which way it points. On the road when the GPS is close to it.
    private(set) var spot: CLLocationCoordinate2D?
    private(set) var heading = 0.0
    private(set) var trouble: Trouble?
    private(set) var rerouting = false
    private(set) var offer: Offer?
    private(set) var searching = false
    /// A short answer to "Find the fastest order again".
    var note: String?
    /// When the time planned at this stop is up.
    private(set) var leaveBy = Date()
    private(set) var stayed = Date()
    /// Seconds and miles to the next stop, looked up while parked.
    private(set) var nextLeg: Leg?
    /// Bumped with every position, so the map follows.
    private(set) var tick = 0

    let voice = DriveVoice()
    let avoid: AvoidRoads
    private let deadline: Date?
    private let ownOrder: Bool
    private let rules: [OrderRule]
    private let windows: [UUID: ArrivalWindow]
    /// Drive seconds between places, from the plan and later checks, for the arrival at the last stop.
    @ObservationIgnored private var legs: [String: Double] = [:]
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let roads = RoadService()
    @ObservationIgnored private var announcer = Announcer()
    @ObservationIgnored private var offRoute = OffRoute()
    @ObservationIgnored private var routing: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var offerTimeout: Task<Void, Never>?
    @ObservationIgnored private var slowTicks = 0
    @ObservationIgnored private var checkedTraffic = Date()
    @ObservationIgnored private var checkedOrder = Date()
    @ObservationIgnored private var refused: Set<String> = []
    @ObservationIgnored private var running = false
    #if DEBUG
    @ObservationIgnored private var demo: DriveDemo?
    #endif

    init?(_ trip: TripStore) {
        let rows = trip.timeline
        guard !rows.isEmpty else { return nil }
        stops = rows.map { Stop(id: $0.place.id, place: $0.place, minutes: $0.minutes ?? 0) }
        avoid = trip.avoid
        ownOrder = trip.ownOrder
        rules = trip.rules
        windows = trip.windows
        if case .arriveBy(let date) = trip.timing, date > Date(), date.timeIntervalSinceNow < 12 * 3600 { deadline = date } else { deadline = nil }
        super.init()
        for (a, b) in zip(rows, rows.dropFirst()) { legs[Self.key(a.place.id, b.place.id)] = b.leg.seconds }
        roads.avoid = trip.avoid
        #if DEBUG
        if DriveDemo.on, let start = trip.start { demo = DriveDemo(start.coordinate) }
        #endif
    }

    private static func key(_ a: UUID, _ b: UUID) -> String { a.uuidString + b.uuidString }

    var next: Stop? { stops.first }
    /// Stops are numbered through the whole trip.
    var number: Int { done.count + 1 }
    var speed: Double { max(car?.speed ?? 0, 0) }

    // MARK: Starting and stopping

    func start() {
        guard !running else { return }
        running = true
        UIApplication.shared.isIdleTimerDisabled = true
        trouble = .lookingForYou
        #if DEBUG
        if let demo { demo.run { [weak self] in self?.moved($0) }; return }
        #endif
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        checkAccess()
    }

    /// Ends the drive. Nothing keeps running and no location is kept.
    func end() {
        running = false
        routing?.cancel()
        looking?.cancel()
        offerTimeout?.cancel()
        stopLocation()
        voice.stop()
        car = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func checkAccess() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            if trouble == .noPermission { trouble = .lookingForYou }
            startLocation()
        default: trouble = .noPermission
        }
    }

    private func startLocation() {
        #if DEBUG
        if let demo { demo.paused = false; return }
        #endif
        // Keeps directions going with the screen locked or another app open, until the drive ends.
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    private func stopLocation() {
        #if DEBUG
        if let demo { demo.paused = true; return }
        #endif
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if running, manager.authorizationStatus != .notDetermined { checkAccess() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 150,
              location.timestamp.timeIntervalSinceNow > -10 else { return }
        moved(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied { trouble = .noPermission }
    }

    // MARK: Moving

    private func moved(_ location: CLLocation) {
        guard running, phase == .driving else { return }
        let first = car == nil
        car = location
        if trouble == .lookingForYou { trouble = nil }
        follow(location)
        tick += 1
        if first || (road == nil && routing == nil) { findRoad() }
        guard let road, let stop = next else { return }
        if let words = announcer.next(road.turns, along: along, speed: speed, stop: stop.place.name) { voice.say(words) }
        let left = road.path.length - along
        slowTicks = speed < 3 ? slowTicks + 1 : 0
        if left < 45, slowTicks >= 3, along > 0 { arrive(); return }
        // Fresh traffic every couple of minutes, when there's enough road left for it to matter.
        if checkedTraffic.timeIntervalSinceNow < -150, left > 2000, routing == nil { findRoad(quietly: true) }
        if checkedOrder.timeIntervalSinceNow < -300, left > 1000 { lookForBetterOrder() }
    }

    private func follow(_ location: CLLocation) {
        let here = RoadPoint(location.coordinate.latitude, location.coordinate.longitude)
        if let road, let match = road.path.match(here, last: along > 0 ? along : nil) {
            // Pulling into the parking lot isn't a wrong turn.
            if road.path.length - match.along > 120, offRoute.check(offset: match.offset, accuracy: location.horizontalAccuracy, speed: speed) {
                findRoad(rerouting: true)
            }
            if match.offset < 45 {
                along = match.along
                spot = CLLocationCoordinate2D(latitude: match.point.latitude, longitude: match.point.longitude)
                heading = match.heading
                return
            }
        }
        spot = location.coordinate
        if location.course >= 0, speed > 1 { heading = location.course }
    }

    /// The road from here to the next stop. `quietly` refreshes traffic and keeps the current road if it fails.
    private func findRoad(rerouting: Bool = false, quietly: Bool = false) {
        guard let from = car, let stop = next, phase == .driving else { return }
        if quietly, routing != nil { return }
        routing?.cancel()
        if !quietly { self.rerouting = rerouting }
        if rerouting { voice.say("Finding a new way.") }
        checkedTraffic = Date()
        routing = Task { @MainActor in
            var tries = 0
            while !Task.isCancelled {
                let here = MKMapItem(placemark: MKPlacemark(coordinate: (car ?? from).coordinate))
                let found = await roads.route(from: here, to: stop.place.item)
                if Task.isCancelled { return }
                #if DEBUG
                // Long enough for the test to see the message.
                if rerouting, demo != nil { try? await Task.sleep(for: .seconds(3)) }
                #endif
                if let found, next?.id == stop.id {
                    use(found, keepSaying: quietly)
                    break
                }
                if quietly { break }
                tries += 1
                if tries > 1 { trouble = .noRoute }
                try? await Task.sleep(for: .seconds(min(3 * tries, 15)))
            }
            if !Task.isCancelled { routing = nil }
        }
    }

    private func use(_ route: MKRoute, keepSaying: Bool) {
        let points = (0..<route.polyline.pointCount).map { route.polyline.points()[$0].coordinate }
        let path = RoadPath(points.map { RoadPoint($0.latitude, $0.longitude) })
        let turns = Maneuver.list(route.steps.map { ($0.distance, $0.instructions) }, length: path.length)
        let before = turn
        road = Road(path: path, turns: turns, seconds: route.expectedTravelTime)
        along = 0
        trouble = nil
        rerouting = false
        offRoute = OffRoute()
        if let car { follow(car) }
        // The same next turn after a traffic check isn't announced all over again.
        if keepSaying, let before, let now = turn, now.instruction == before.instruction, let index = turns.firstIndex(of: now) {
            announcer.resume(at: index)
        } else {
            announcer = Announcer()
        }
    }

    // MARK: What's ahead

    var turn: Maneuver? { road?.turns.first { $0.at > along } }
    var turnAfter: Maneuver? {
        guard let road, let index = road.turns.firstIndex(where: { $0.at > along }), road.turns.indices.contains(index + 1) else { return nil }
        return road.turns[index + 1]
    }
    var metersToTurn: Double { max((turn?.at ?? 0) - along, 0) }
    var metersLeft: Double { max((road?.path.length ?? 0) - along, 0) }
    var secondsLeft: Double {
        guard let road, road.path.length > 0 else { return 0 }
        return road.seconds * metersLeft / road.path.length
    }
    var arrival: Date { Date().addingTimeInterval(secondsLeft) }

    /// When each stop left is reached, from where the car is now.
    var arrivals: [UUID: Date] {
        guard let first = next else { return [:] }
        var clock: Date
        var result: [UUID: Date] = [:]
        if phase == .atStop {
            result[first.id] = stayed
            clock = max(leaveBy, Date())
        } else {
            clock = road == nil ? Date() : arrival
            result[first.id] = clock
            clock = clock.addingTimeInterval(Double(first.minutes) * 60)
        }
        for (a, b) in zip(stops, stops.dropFirst()) {
            clock = clock.addingTimeInterval(legs[Self.key(a.id, b.id)] ?? Self.guess(a.place, b.place))
            result[b.id] = clock
            clock = clock.addingTimeInterval(Double(b.minutes) * 60)
        }
        return result
    }

    private static func guess(_ a: Place, _ b: Place) -> Double { RoadService.estimate(a.item, b.item).seconds * 1.6 }

    /// How the trip stands against its arrival time.
    var standing: String {
        guard let last = stops.last, let end = arrivals[last.id] else { return "" }
        guard let deadline else {
            return stops.count == 1 ? "Final stop" : "\(last.place.name) at \(Format.time(end))"
        }
        let late = end.timeIntervalSince(deadline)
        return late < 60 ? "On time for \(Format.time(deadline))" : "About \(Format.duration(late)) late for \(Format.time(deadline))"
    }

    var isLate: Bool {
        guard let deadline, let last = stops.last, let end = arrivals[last.id] else { return false }
        return end.timeIntervalSince(deadline) >= 60
    }

    // MARK: Stops

    /// Here, by GPS or because the driver said so.
    func arrive() {
        guard phase == .driving, let stop = next else { return }
        routing?.cancel()
        routing = nil
        looking?.cancel()
        dropOffer()
        road = nil
        along = 0
        slowTicks = 0
        stopLocation()
        if stops.count == 1 {
            finish(stop)
            return
        }
        phase = .atStop
        stayed = Date()
        leaveBy = Date().addingTimeInterval(Double(stop.minutes) * 60)
        nextLeg = nil
        lookUpNextLeg()
    }

    private func lookUpNextLeg() {
        guard phase == .atStop, stops.count > 1 else { return }
        let from = stops[0], to = stops[1]
        nextLeg = nil
        Task { @MainActor in
            let edge = RouteEdges.Edge(0, 1)
            let found = try? await roads.legs([edge], items: [from.place.item, to.place.item], progress: { _ in })
            guard let leg = found?[edge], leg.seconds.isFinite, phase == .atStop, stops.count > 1, stops[1].id == to.id else { return }
            legs[Self.key(from.id, to.id)] = leg.seconds
            nextLeg = leg
        }
    }

    func stay(_ minutes: Int) { leaveBy = max(leaveBy, Date()).addingTimeInterval(Double(minutes) * 60) }

    /// Drive on to the next stop.
    func goOn() {
        guard phase == .atStop, let stop = next else { return }
        done.append(Finished(id: stop.id, name: stop.place.name, time: Date()))
        stops.removeFirst()
        phase = .driving
        trouble = .lookingForYou
        car = nil
        announcer = Announcer()
        startLocation()
    }

    private func finish(_ stop: Stop) {
        done.append(Finished(id: stop.id, name: stop.place.name, time: Date()))
        stops = []
        phase = .finished
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func skip(_ id: UUID) {
        guard let index = stops.firstIndex(where: { $0.id == id }), stops.count > 1, !(phase == .atStop && index == 0) else { return }
        stops.remove(at: index)
        changed(next: index == 0)
    }

    func setOrder(_ ids: [UUID]) {
        let fixed = phase == .atStop ? Array(stops.prefix(1)) : []
        let moved = ids.compactMap { id in stops.first { $0.id == id } }
        guard moved.count + fixed.count == stops.count else { return }
        let was = next?.id
        stops = fixed + moved
        changed(next: next?.id != was)
    }

    /// Adds a stop where it takes the car least out of its way, always before the final stop.
    func add(_ place: Place) {
        let stop = Stop(id: place.id, place: place, minutes: StopMinutes.usual)
        func spot(_ place: Place) -> CLLocation { CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude) }
        var path = stops.map { spot($0.place) }
        if phase == .driving, let car { path.insert(car, at: 0) } else if phase == .driving, let first = path.first { path.insert(first, at: 0) }
        let here = spot(place)
        let best = zip(path, path.dropFirst()).enumerated().min {
            func extra(_ pair: (CLLocation, CLLocation)) -> Double { pair.0.distance(from: here) + here.distance(from: pair.1) - pair.0.distance(from: pair.1) }
            return extra($0.element) < extra($1.element)
        }?.offset ?? 0
        let index = phase == .driving ? best : best + 1
        stops.insert(stop, at: min(index, stops.count))
        changed(next: index == 0)
    }

    private func changed(next isNext: Bool) {
        dropOffer()
        looking?.cancel()
        searching = false
        if phase == .atStop { lookUpNextLeg() } else if isNext {
            road = nil
            along = 0
            announcer = Announcer()
            findRoad()
        }
    }

    // MARK: A better order

    private var mode: AppSettings.ReplanMode {
        AppSettings.ReplanMode(rawValue: UserDefaults.standard.string(forKey: AppSettings.modeKey) ?? "") ?? .ask
    }

    /// Looks again at the order of the stops left, with traffic as it is now.
    private func lookForBetterOrder() {
        checkedOrder = Date()
        guard mode != .off, !ownOrder, offer == nil, looking == nil, stops.count >= 3 else { return }
        looking = Task { @MainActor in
            defer { if !Task.isCancelled { looking = nil } }
            guard let better = await bestOrder(), !Task.isCancelled, better.saves >= 300,
                  better.order != stops.map(\.id), !refused.contains(Self.name(better.order)) else { return }
            if mode == .automatic {
                take(better)
                return
            }
            offer = better
            let first = stops.first { $0.id == better.order.first }?.place.name ?? "another stop"
            voice.say("Traffic has changed. Going to \(first) first saves \(Int((better.saves / 60).rounded())) minutes.")
            offerTimeout = Task { @MainActor in
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { keepOrder() }
            }
        }
    }

    private static func name(_ order: [UUID]) -> String { order.map(\.uuidString).joined() }

    func takeOffer() {
        if let offer { take(offer) }
    }

    private func take(_ better: Offer) {
        let was = next?.id
        stops = better.order.compactMap { id in stops.first { $0.id == id } }
        dropOffer()
        if let next { voice.say("New order. Next stop, \(next.place.name).") }
        changed(next: next?.id != was)
    }

    /// No, or no answer: the order stays, and the same idea isn't offered again.
    func keepOrder() {
        if let offer { refused.insert(Self.name(offer.order)) }
        dropOffer()
    }

    private func dropOffer() {
        offerTimeout?.cancel()
        offerTimeout = nil
        offer = nil
    }

    func findFastest() {
        guard !searching else { return }
        searching = true
        note = nil
        Task { @MainActor in
            let better = await bestOrder()
            guard searching else { return }
            searching = false
            if let better, better.saves >= 60, better.order != movable.map(\.id) {
                setOrder(better.order)
                note = "New order saves \(Format.duration(better.saves))."
            } else {
                note = better == nil ? "Couldn't check right now. Your order hasn't changed." : "This is already the fastest order."
            }
        }
    }

    /// Stops whose order can still change.
    var movable: [Stop] { phase == .atStop ? Array(stops.dropFirst()) : stops }

    private func bestOrder() async -> Offer? {
        let left = movable
        let from = phase == .atStop ? stops.first?.place.item : car.map { MKMapItem(placemark: MKPlacemark(coordinate: $0.coordinate)) }
        guard let from, left.count >= 2, left.count <= 10 else { return nil }
        let items = [from] + left.map(\.place.item)
        let spots = items.map { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude) }
        let straight: (Int, Int) -> Double = { spots[$0].distance(from: spots[$1]) / 1609.344 }
        var before: [Int: Set<Int>] = [:]
        var after: [Int: Int] = [:]
        for rule in rules {
            guard let a = left.firstIndex(where: { $0.id == rule.first }), let b = left.firstIndex(where: { $0.id == rule.then }) else { continue }
            if rule.backToBack, after[b + 1] == nil, !after.values.contains(a + 1) { after[b + 1] = a + 1 } else { before[b + 1, default: []].insert(a + 1) }
        }
        let now = Date()
        var times: [Int: ClosedRange<Double>] = [:]
        for (index, stop) in left.enumerated() {
            guard let window = windows[stop.id], window.latest > now else { continue }
            times[index + 1] = max(window.earliest.timeIntervalSince(now), 0)...window.latest.timeIntervalSince(now)
        }
        let trip = FlexibleTrip(candidates: left.indices.map { [$0 + 1] }, nodeCount: items.count, fixedEnd: false, lockLast: true,
                                requiredBefore: before, directlyAfter: after, windows: times,
                                dwell: Dictionary(uniqueKeysWithValues: left.enumerated().map { ($0 + 1, Double($1.minutes) * 60) }))
        guard let outcome = try? await FlexibleRoute.solve(trip, objective: .time, straightMiles: straight, fetch: { edges in
            try await self.roads.legs(edges, items: items, progress: { _ in })
        }), outcome.estimatedLegs == 0, movable.map(\.id) == left.map(\.id) else { return nil }
        for (edge, leg) in outcome.known where edge.from > 0 && leg.seconds.isFinite {
            legs[Self.key(left[edge.from - 1].id, left[edge.to - 1].id)] = leg.seconds
        }
        let plan = outcome.result.plan
        guard let original = plan.original else { return nil }
        let start = phase == .atStop ? max(leaveBy, now) : now
        return Offer(order: plan.order.map { left[$0 - 1].id }, saves: original.seconds - plan.estimate.seconds,
                     arrive: start.addingTimeInterval(plan.estimate.seconds), instead: start.addingTimeInterval(original.seconds))
    }

    #if DEBUG
    /// For tests and screenshots: pretend traffic made another order faster.
    func demoOffer() {
        guard stops.count >= 3 else { return }
        var order = stops.map(\.id)
        order.swapAt(0, 1)
        offer = Offer(order: order, saves: 540, arrive: Date().addingTimeInterval(2640), instead: Date().addingTimeInterval(3180))
    }
    #endif
}

#if DEBUG
import SwiftUI

/// Drives the real route in the simulator, faster than life. Launch with `-demoDrive YES`.
/// `-demoWrongTurn YES` leaves the road once, to test finding a new way.
@MainActor
final class DriveDemo {
    static var on: Bool { UserDefaults.standard.bool(forKey: "demoDrive") || DemoTrip.driveScreen != nil }
    /// The session being shown, so the fake car can follow its road.
    static weak var session: DriveSession?
    var paused = false
    private var here: CLLocationCoordinate2D
    private var strayed = 0
    private let strays = UserDefaults.standard.bool(forKey: "demoWrongTurn")
    /// Meters per tick. `-demoPace` slows it down for screenshots.
    private let pace = DemoTrip.driveScreen != nil ? 4 : UserDefaults.standard.object(forKey: "demoPace") == nil ? 60.0 : UserDefaults.standard.double(forKey: "demoPace")

    init(_ start: CLLocationCoordinate2D) { here = start }

    func run(_ moved: @escaping (CLLocation) -> Void) {
        Task { @MainActor in
            while let session = Self.session {
                try? await Task.sleep(for: .milliseconds(300))
                guard !paused, session.phase == .driving else { continue }
                var speed = 0.0, course = 0.0
                if let road = session.road, !session.rerouting {
                    let next = session.along + pace
                    if strays, strayed < 12, next > road.path.length * 0.3 {
                        strayed += 1
                        here.longitude += 0.0006
                        speed = 15
                        course = 90
                    } else if let spot = road.path.spot(at: next) {
                        here = CLLocationCoordinate2D(latitude: spot.point.latitude, longitude: spot.point.longitude)
                        speed = next < road.path.length ? 13 : 0
                        course = spot.heading
                    }
                }
                moved(CLLocation(coordinate: here, altitude: 1800, horizontalAccuracy: 5, verticalAccuracy: 5, course: course, speed: speed, timestamp: Date()))
            }
        }
    }
}
#endif
