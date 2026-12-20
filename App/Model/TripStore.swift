import MapKit
import Observation
import RouteCore
import SwiftUI

/// Where the trip finishes. `nil` on the store means the user has not chosen yet.
enum TripEnd: String, CaseIterable, Identifiable {
    case open = "Anywhere"
    case start = "Back to start"
    case home = "Home"
    case work = "Work"
    case custom = "Custom"

    var id: String { rawValue }
}

/// The next thing the trip needs before it can be optimized.
enum SetupStep {
    case start, stops, end

    var action: String {
        switch self {
        case .start: return "Choose where you start"
        case .stops: return "Add your first stop"
        case .end: return "Choose where to end"
        }
    }
}

/// "Visit `first` before `then`", e.g. pick up a coffee before dropping it off.
/// Back-to-back means nothing else may come between them (the coffee stays hot).
struct OrderRule: Hashable {
    let first: UUID
    let then: UUID
    var backToBack = true
}

/// A stop that may use any of several locations: "any Starbucks" or "any coffee shop".
/// The optimizer picks the one that makes the whole trip fastest; the stop's place shows the current pick.
struct FlexibleStop {
    /// What the user sees, e.g. "UPS" or "coffee shop".
    let label: String
    /// What to search Apple Maps for.
    var query: String
    /// Any business of a kind (coffee) rather than one brand (Starbucks).
    var anyOfType: Bool
    /// Known locations. Grows as the trip area is searched.
    var pool: [MKMapItem]
    /// The user chose one location in Choose Location; the optimizer leaves it alone.
    var locked = false

    init(label: String, query: String? = nil, anyOfType: Bool = false, pool: [MKMapItem]) {
        self.label = label
        self.query = query ?? label
        self.anyOfType = anyOfType
        self.pool = pool
    }
}

/// What the last plan learned. Node indexes refer to `nodes`.
struct LastSolve {
    let trip: FlexibleTrip
    let nodes: [MKMapItem]
    var known: [RouteEdges.Edge: Leg]
    let calibration: FlexibleRoute.Calibration
    let choice: [Int]
    /// Stop numbers in driving order.
    let order: [Int]
    let objective: Plan.Objective
}

/// Locations of one chain that suit the trip about equally well, for the user to choose between.
struct CloseChoice: Identifiable {
    struct Option: Identifiable {
        let id = UUID()
        let item: MKMapItem
        let milesFromStart: Double?
        /// Where it falls in the trip, counted from 1.
        let position: Int
        let extraSeconds: Double
        let extraMiles: Double
        let isPick: Bool
    }
    /// The stop.
    let id: UUID
    let label: String
    let options: [Option]

    /// The other location that changes the trip least.
    var runnerUp: Option? { options.first { !$0.isPick } }
    /// Same places as before means the question was already asked.
    var key: String {
        options.map { String(format: "%.4f,%.4f", $0.item.placemark.coordinate.latitude, $0.item.placemark.coordinate.longitude) }.sorted().joined(separator: "|")
    }
}

/// One location in Choose Location, with how it compares to the pick.
struct LocationChoice: Identifiable {
    let id = UUID()
    let item: MKMapItem
    /// Straight-line miles from the trip start.
    let milesFromStart: Double?
    /// Seconds (or miles, for distance/fuel) the whole trip changes compared with the current pick.
    /// Negative means faster than the pick.
    let extra: Double?
    /// True when `extra` uses real drive times for every leg; otherwise it's an estimate.
    let exact: Bool
    let isPick: Bool
}

/// One row of the optimized timeline: the leg that arrives at `place`.
struct TimelineStop: Identifiable {
    let id = UUID()
    let place: Place
    /// Stop number in the optimized order, or nil for the trip's end.
    let number: Int?
    let leg: Leg
    let arrival: Date
    /// Minutes planned here before driving on; nil at the last place, where the trip is over.
    let minutes: Int?

    var leaves: Date { arrival.addingTimeInterval(Double(minutes ?? 0) * 60) }
}

/// Shared trip state for every screen. Route math stays in RouteCore.
@MainActor
@Observable
final class TripStore {
    private(set) var start: Place?
    private(set) var stops: [Place] = []
    private(set) var windows: [UUID: ArrivalWindow] = [:]
    private(set) var end: Place?
    private(set) var endKind: TripEnd?
    private(set) var objective: Plan.Objective
    private(set) var lockFirst = false
    private(set) var lockLast = false
    /// The stops stay in the order the user put them in, instead of the fastest order.
    private(set) var ownOrder = false
    private(set) var rules: [OrderRule] = []
    private(set) var flexible: [UUID: FlexibleStop] = [:]
    private(set) var timing = TripTiming.now
    private(set) var avoid = AvoidRoads.usual
    /// Alerts are set for when to leave. The trip is then kept in Trips so the alert can open it.
    private(set) var leaveAlert = false
    /// Minutes at stops the user set; the rest use the usual time from Settings.
    private(set) var stopMinutes: [UUID: Int] = [:]
    /// The saved trip this came from or was saved as, and whether it changed since.
    private(set) var savedID: UUID?
    private(set) var savedName = ""
    private(set) var isSaved = false
    /// Set when a saved trip is opened from Trips, so Home plans and shows it.
    var openRequested = false
    /// A short note about the plan, such as a saved time that had passed.
    private(set) var note: String?
    /// Seconds past the wanted arrival when it can no longer be made, even leaving now.
    private(set) var lateBy: Double?
    /// What the last plan learned, so other locations can be compared without new lookups.
    @ObservationIgnored private var lastSolve: LastSolve?
    /// Bumped when Choose Location learns more drive times, so its list refreshes.
    private(set) var locationsVersion = 0
    /// Legs of the current route that are estimates because Apple Maps couldn't answer.
    private(set) var estimatedLegs = 0
    private(set) var refiningLocations = false
    /// The trip area each flexible stop was last searched for, so recalculating doesn't search again.
    @ObservationIgnored private var searchedArea: [UUID: String] = [:]

    /// Stops where another location of the same chain suits the trip about as well.
    private(set) var closeChoices: [UUID: CloseChoice] = [:]
    /// The close call to ask about now. Closing the question keeps TidyRoute's pick.
    var question: CloseChoice?
    @ObservationIgnored private var asked: [UUID: String] = [:]
    @ObservationIgnored private var closeTask: Task<Void, Never>?

    private(set) var plan: Plan?
    private(set) var timeline: [TimelineStop] = []
    private(set) var departure = Date()
    private(set) var routeLines: [MKPolyline] = []
    private(set) var status: String?
    private(set) var progress: String?
    /// A route that could not be built, shown as an alert with Try Again.
    var failure: String?
    var replanOffer = false

    var isCalculating: Bool { task != nil }
    /// True while a new plan is being found and the previous one is still on screen (dimmed).
    var isRefreshing: Bool { isCalculating && plan != nil }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var linesTask: Task<Void, Never>?
    @ObservationIgnored private let roads = RoadService()
    @ObservationIgnored private var hasPlanned = false

    init() {
        let saved = UserDefaults.standard.string(forKey: AppSettings.objectiveKey) ?? ""
        objective = Plan.Objective(rawValue: saved) ?? .time
    }

    // MARK: Trip details

    var canPlan: Bool {
        start != nil && !stops.isEmpty && endChosen
    }

    var endChosen: Bool {
        guard let endKind else { return false }
        return endKind == .open || end != nil
    }

    var endLabel: String {
        guard let endKind else { return "End not set" }
        switch endKind {
        case .open: return endsAtPinnedStop ? "Ends at " + (stops.last?.name ?? "last stop") : "Ends wherever is fastest"
        case .start: return "Ends back at start"
        case .home: return "Ends at Home"
        case .work: return "Ends at Work"
        case .custom: return "Ends at " + (end?.name ?? "custom place")
        }
    }

    var nextStep: SetupStep? {
        if start == nil { return .start }
        if stops.isEmpty { return .stops }
        if !endChosen { return .end }
        return nil
    }

    var startLabel: String { start?.name ?? "Not set" }

    var endValue: String {
        guard let endKind else { return "Not set" }
        switch endKind {
        case .open: return endsAtPinnedStop ? (stops.last?.name ?? "Last stop") : "Wherever is fastest"
        case .start: return "Back to start"
        case .home: return "Home"
        case .work: return "Work"
        case .custom: return end?.name ?? "Not set"
        }
    }

    /// Plain-language list of what is still needed before planning.
    var missing: String? {
        var items: [String] = []
        if start == nil { items.append("a start") }
        if stops.isEmpty { items.append("at least one stop") }
        if !endChosen { items.append("where to end") }
        guard !items.isEmpty else { return nil }
        return "Add " + ListFormatter.localizedString(byJoining: items) + "."
    }

    func setStart(_ place: Place) {
        start = place
        if endKind == .start { end = Place(item: place.item) }
        edited(replan: true)
    }

    func addStop(_ place: Place, flexible option: FlexibleStop? = nil) {
        if let option, option.pool.count > 1 { flexible[place.id] = option }
        if lockLast && !stops.isEmpty {
            stops.insert(place, at: stops.count - 1)
        } else {
            stops.append(place)
        }
        edited(replan: true)
    }

    func removeStops(at offsets: IndexSet) {
        // Without its final stop the trip has no end, so ask again instead of picking one.
        if !ownOrder && endsAtPinnedStop && offsets.contains(stops.count - 1) { endKind = nil }
        if offsets.contains(0) { lockFirst = false }
        if offsets.contains(stops.count - 1) { lockLast = false }
        for index in offsets {
            let id = stops[index].id
            windows[id] = nil
            stopMinutes[id] = nil
            flexible[id] = nil
            searchedArea[id] = nil
            rules.removeAll { $0.first == id || $0.then == id }
        }
        stops.remove(atOffsets: offsets)
        edited(replan: true)
    }

    func remove(_ place: Place) {
        guard let index = stops.firstIndex(where: { $0.id == place.id }) else { return }
        removeStops(at: IndexSet(integer: index))
    }

    func isFirst(_ place: Place) -> Bool { lockFirst && stops.first?.id == place.id && stops.count > 1 }
    func isLast(_ place: Place) -> Bool { lockLast && stops.last?.id == place.id && stops.count > 1 }

    /// Pin a stop to the start of the trip.
    func goFirst(_ place: Place) {
        if isLast(place) { lockLast = false }
        rules.removeAll { $0.then == place.id }
        stops.removeAll { $0.id == place.id }
        stops.insert(place, at: 0)
        lockFirst = true
        edited(replan: true)
    }

    /// Pin a stop to the end of the trip (also used for refrigerated or frozen items).
    func goLast(_ place: Place) {
        if endKind == nil || endKind == .open { endAt(place); return }
        pinLast(place)
        edited(replan: true)
    }

    /// Finish the trip at one of its stops.
    func endAt(_ place: Place) {
        endKind = .open
        end = nil
        pinLast(place)
        edited(replan: true)
    }

    // MARK: The user's own order

    /// Put the stops in exactly this order and keep them there.
    func setOrder(_ ids: [UUID]) {
        let sorted = ids.compactMap { stop($0) }
        guard sorted.count == stops.count, Set(ids).count == ids.count else { return }
        stops = sorted
        ownOrder = true
        retimed()
    }

    /// Keep the order shown, or go back to the fastest one. The final stop stays final either way.
    func keepOrder(_ keep: Bool) {
        guard keep != ownOrder else { return }
        ownOrder = keep
        retimed()
    }

    /// Pins and rules only describe the fastest order. In the user's order the last stop is simply the last one,
    /// and rules the order breaks are dropped.
    private func settleOwnOrder() {
        guard ownOrder else { return }
        lockFirst = false
        lockLast = endKind == .open
        rules.removeAll { rule in
            guard let a = stops.firstIndex(where: { $0.id == rule.first }),
                  let b = stops.firstIndex(where: { $0.id == rule.then }) else { return true }
            return rule.backToBack ? b != a + 1 : b < a
        }
    }

    private func pinLast(_ place: Place) {
        if isFirst(place) { lockFirst = false }
        rules.removeAll { $0.first == place.id }
        stops.removeAll { $0.id == place.id }
        stops.append(place)
        lockLast = true
    }

    // MARK: Order rules

    func stop(_ id: UUID) -> Place? { stops.first { $0.id == id } }

    /// "Any coffee" for a flexible stop, else the place name.
    func displayName(_ id: UUID) -> String {
        if let option = flexible[id], !option.locked { return "any " + option.label }
        return stop(id)?.name ?? ""
    }

    /// What a stop is called on screen: "Any Walmart" until one location is chosen.
    func title(_ place: Place) -> String {
        flexible[place.id].map { $0.locked ? place.name : "Any " + $0.label } ?? place.name
    }

    /// Stops this one must come after.
    func mustFollow(_ place: Place) -> [Place] {
        rules.filter { $0.then == place.id }.compactMap { stop($0.first) }
    }

    /// Stops this one must come before.
    func mustPrecede(_ place: Place) -> [Place] {
        rules.filter { $0.first == place.id }.compactMap { stop($0.then) }
    }

    /// True if adding "first before then" would contradict existing rules.
    func wouldConflict(first: Place, then: Place) -> Bool {
        guard first.id != then.id else { return true }
        // Conflict if `then` already (directly or indirectly) must come before `first`.
        var queue = [then.id]
        var seen = Set<UUID>()
        while let current = queue.popLast() {
            if current == first.id { return true }
            guard seen.insert(current).inserted else { continue }
            queue += rules.filter { $0.first == current }.map(\.then)
        }
        return false
    }

    /// Whether `first` could still be joined back-to-back with `then`: a stop can be directly followed
    /// by only one stop, and directly preceded by only one.
    func canLinkBackToBack(first: Place, then: Place) -> Bool {
        !rules.contains { $0.backToBack && (($0.first == first.id && $0.then != then.id) || ($0.then == then.id && $0.first != first.id)) }
    }

    func addRule(first: Place, then: Place, backToBack: Bool = true) {
        guard !wouldConflict(first: first, then: then) else { return }
        rules.removeAll { ($0.first == then.id && $0.then == first.id) || ($0.first == first.id && $0.then == then.id) }
        rules.append(OrderRule(first: first.id, then: then.id,
                               backToBack: backToBack && canLinkBackToBack(first: first, then: then)))
        // Pins that the rule would contradict give way to the rule.
        if isFirst(then) { lockFirst = false }
        if isLast(first) { lockLast = false }
        edited(replan: true, always: true)
    }

    func removeRule(_ rule: OrderRule) {
        rules.removeAll { $0.first == rule.first && $0.then == rule.then }
        edited(replan: true, always: true)
    }

    /// Switch a rule between back-to-back and "anytime before".
    func toggleBackToBack(_ rule: OrderRule) {
        guard let index = rules.firstIndex(where: { $0.first == rule.first && $0.then == rule.then }) else { return }
        if rules[index].backToBack {
            rules[index].backToBack = false
        } else if let first = stop(rule.first), let then = stop(rule.then), canLinkBackToBack(first: first, then: then) {
            rules[index].backToBack = true
        } else {
            return
        }
        edited(replan: true, always: true)
    }

    /// Scores one location for a stop with everything else held at the last plan's picks.
    /// Returns the whole-trip cost, whether every leg of it is a real drive time, and the legs it uses.
    private func score(_ node: Int, stop index: Int, in solve: LastSolve) -> (value: Double, exact: Bool, edges: [RouteEdges.Edge])? {
        let spots = solve.nodes.map { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude) }
        var trip = solve.trip
        for other in trip.candidates.indices { trip.candidates[other] = [solve.choice[other]] }
        trip.candidates[index] = [node]
        guard let result = try? FlexibleRoute.evaluate(trip, objective: solve.objective, calibration: solve.calibration,
                                                       straightMiles: { spots[$0].distance(from: spots[$1]) / 1609.344 },
                                                       known: { solve.known[RouteEdges.Edge($0, $1)] })
        else { return nil }
        let edges = FlexibleRoute.edges(trip, choice: result.choice, order: result.plan.order)
        let value = solve.objective == .time ? result.plan.estimate.seconds : result.plan.estimate.miles
        return (value, edges.allSatisfy { solve.known[$0] != nil }, edges)
    }

    private func node(of item: MKMapItem, stop index: Int, in solve: LastSolve) -> Int? {
        solve.trip.candidates[index].first { Self.spot(solve.nodes[$0]).distance(from: Self.spot(item)) < 30 }
    }

    private static func spot(_ item: MKMapItem) -> CLLocation {
        CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
    }

    /// Choose Location: every known location of a "best on route" stop, nearest to the start first,
    /// with how each one changes the whole trip compared with the current pick.
    func locations(for place: Place) -> [LocationChoice] {
        _ = locationsVersion
        guard let option = flexible[place.id], let index = stops.firstIndex(where: { $0.id == place.id }) else { return [] }
        let startSpot = start.map { Self.spot($0.item) }
        var pickValue: Double?
        var scored: [Int: (value: Double, exact: Bool, edges: [RouteEdges.Edge])] = [:]
        let solve = (plan != nil && lastSolve?.trip.candidates.count == stops.count) ? lastSolve : nil
        if let solve {
            for node in solve.trip.candidates[index] {
                if let value = score(node, stop: index, in: solve) { scored[node] = value }
            }
            pickValue = node(of: place.item, stop: index, in: solve).flatMap { scored[$0]?.value }
        }
        return option.pool.map { item in
            let found = solve.flatMap { node(of: item, stop: index, in: $0) }.flatMap { scored[$0] }
            let isPick = Self.spot(item).distance(from: Self.spot(place.item)) < 30
            return LocationChoice(item: item, milesFromStart: startSpot.map { $0.distance(from: Self.spot(item)) / 1609.344 },
                                  extra: found.flatMap { value in pickValue.map { value.value - $0 } },
                                  exact: found?.exact ?? false, isPick: isPick)
        }.sorted { ($0.milesFromStart ?? 0) < ($1.milesFromStart ?? 0) }
    }

    /// Looks up real drive times for the locations most likely to compete with the pick, so Choose Location
    /// shows measured differences instead of estimates for them.
    func refineLocations(for place: Place, count: Int = 6) async {
        guard !refiningLocations, let index = stops.firstIndex(where: { $0.id == place.id }),
              plan != nil, var solve = lastSolve, solve.trip.candidates.count == stops.count else { return }
        refiningLocations = true
        defer { refiningLocations = false }
        let ranked = solve.trip.candidates[index]
            .compactMap { node in score(node, stop: index, in: solve).map { (node, $0.value) } }
            .sorted { $0.1 < $1.1 }
            .prefix(count)
            .map(\.0)
        for _ in 0..<3 {
            var missing: [RouteEdges.Edge] = []
            for node in ranked {
                guard let result = score(node, stop: index, in: solve), !result.exact else { continue }
                missing += result.edges.filter { solve.known[$0] == nil }
            }
            guard !missing.isEmpty else { break }
            guard let found = try? await roads.legs(Array(Set(missing)), items: solve.nodes, progress: { _ in }) else { break }
            // Stop if the trip changed while looking.
            guard let current = lastSolve, current.choice == solve.choice, current.nodes.count == solve.nodes.count else { return }
            for (edge, leg) in found { solve.known[edge] = leg }
            lastSolve = solve
            locationsVersion += 1
        }
    }

    /// Use one particular location for a "best on route" stop.
    func useLocation(_ item: MKMapItem, for place: Place) {
        guard let index = stops.firstIndex(where: { $0.id == place.id }), flexible[place.id] != nil else { return }
        stops[index] = Place(item: item, id: place.id)
        flexible[place.id]?.locked = true
        edited(replan: true, always: true)
    }

    /// Finds locations that are a close call with the pick, for every stop that may use any location.
    private func findCloseChoices() async {
        guard var solve = lastSolve, solve.trip.candidates.count == stops.count else { return }
        let nodes = solve.nodes
        let spots = nodes.map(Self.spot)
        let straight: (Int, Int) -> Double = { spots[$0].distance(from: spots[$1]) / 1609.344 }
        var found: [UUID: CloseChoice] = [:]
        for (index, stop) in stops.enumerated() {
            guard let option = flexible[stop.id], solve.trip.candidates[index].count > 1 else { continue }
            let nearest = solve.trip.candidates[index].min { straight(0, $0) < straight(0, $1) }
            guard let calls = try? await FlexibleRoute.closeCalls(
                solve.trip, choice: solve.choice, stop: index, nearest: nearest, objective: solve.objective,
                calibration: solve.calibration, known: &solve.known, straightMiles: straight,
                fetch: { try await self.roads.legs($0, items: nodes, progress: { _ in }) }) else { return }
            guard !Task.isCancelled else { return }
            guard !calls.isEmpty else { continue }
            let pick = solve.choice[index]
            let order = solve.order
            let options = [CloseChoice.Option(item: nodes[pick], milesFromStart: straight(0, pick),
                                              position: (order.firstIndex(of: index + 1) ?? 0) + 1,
                                              extraSeconds: 0, extraMiles: 0, isPick: true)]
                + calls.map { CloseChoice.Option(item: nodes[$0.node], milesFromStart: straight(0, $0.node), position: $0.position,
                                                 extraSeconds: $0.extraSeconds, extraMiles: $0.extraMiles, isPick: false) }
            found[stop.id] = CloseChoice(id: stop.id, label: option.label, options: options)
        }
        lastSolve = solve
        closeChoices = found
    }

    /// Asks about the first close call the user hasn't answered. One at a time: an answer plans again.
    private func askCloseCall() {
        #if DEBUG
        if DemoTrip.screen == "locations" || DemoTrip.screen == "routeclose" { return }
        #endif
        guard let next = stops.lazy.compactMap({ self.closeChoices[$0.id] })
            .first(where: { self.flexible[$0.id]?.locked == false && self.asked[$0.id] != $0.key }) else { return }
        asked[next.id] = next.key
        question = next
    }

    /// The user's answer to a close call, or Switch on Your route.
    func choose(_ option: CloseChoice.Option, for id: UUID) {
        question = nil
        guard let place = stop(id), flexible[id] != nil else { return }
        if option.isPick {
            // Already in the route: just hold on to it.
            flexible[id]?.locked = true
            isSaved = false
            keepAlert()
            askCloseCall()
        } else {
            guard let index = stops.firstIndex(where: { $0.id == id }) else { return }
            stops[index] = Place(item: option.item, id: place.id)
            flexible[id]?.locked = true
            retimed()
        }
    }

    /// Let TidyRoute pick the location again.
    func useBestLocation(for place: Place) {
        guard flexible[place.id] != nil else { return }
        flexible[place.id]?.locked = false
        asked[place.id] = nil
        edited(replan: true, always: true)
    }

    /// Let a stop use any location from `option` again.
    func makeFlexible(_ place: Place, _ option: FlexibleStop) {
        guard option.pool.count > 1 else { return }
        flexible[place.id] = option
        edited(replan: true)
    }

    /// The trip ends at a stop the user pinned last.
    var endsAtPinnedStop: Bool { endKind == .open && (lockLast || stops.count == 1) && !stops.isEmpty }
    func isFinal(_ place: Place) -> Bool { endsAtPinnedStop && stops.last?.id == place.id }

    /// No pin, before/after rule or set time: the stop goes wherever is fastest.
    func isFree(_ place: Place) -> Bool {
        !isFirst(place) && !isLast(place) && windows[place.id] == nil && !rules.contains { $0.first == place.id || $0.then == place.id }
    }

    func letAppDecide(_ place: Place) {
        if isFirst(place) { lockFirst = false }
        if isLast(place) { lockLast = false }
        rules.removeAll { $0.first == place.id || $0.then == place.id }
        windows[place.id] = nil
        edited(replan: true)
    }

    // MARK: Timing

    func minutes(at place: Place) -> Int { stopMinutes[place.id] ?? StopMinutes.usual }

    func minutesBinding(_ place: Place) -> Binding<Int> {
        Binding(get: { self.minutes(at: place) }, set: { self.setMinutes($0, at: place) })
    }

    func setMinutes(_ minutes: Int, at place: Place) {
        stopMinutes[place.id] = minutes
        retimed()
    }

    /// `finalStop` is the stop an arrival time applies to when the trip ends at its last stop.
    func setTiming(_ value: TripTiming, finalStop: UUID? = nil) {
        timing = value
        note = nil
        if case .now = value, leaveAlert { setLeaveAlert(false) }
        if let finalStop, let place = stop(finalStop) {
            if endKind == nil { endKind = .open }
            pinLast(place)
        }
        retimed()
    }

    /// Starts a trip for a calendar event: be there when it starts.
    func begin(_ title: String, at place: Place, by date: Date, from origin: Place?) {
        if start == nil, let origin { setStart(origin) }
        addStop(place)
        if savedName.isEmpty { savedName = title }
        setTiming(.arriveBy(date), finalStop: place.id)
    }

    // MARK: Roads to avoid

    func setAvoid(_ value: AvoidRoads) {
        guard value != avoid else { return }
        avoid = value
        retimed()
    }

    /// Driving time of the route on screen with other road choices; nil when Apple Maps can't say.
    func driveSeconds(avoiding roads: AvoidRoads) async -> Double? {
        guard let start, !timeline.isEmpty else { return nil }
        let items = [start.item] + timeline.map(\.place.item)
        let edges = items.indices.dropFirst().map { RouteEdges.Edge($0 - 1, $0) }
        guard let found = try? await self.roads.legs(edges, items: items, avoiding: roads, progress: { _ in }),
              edges.allSatisfy({ found[$0] != nil }) else { return nil }
        let total = edges.reduce(0) { $0 + (found[$1]?.seconds ?? 0) }
        return total.isFinite ? total : nil
    }

    // MARK: Leave alerts

    /// There is a leave time ahead to be told about.
    var canAlert: Bool {
        if case .now = timing { return false }
        return plan != nil && lateBy == nil && departure.timeIntervalSinceNow > 30
    }

    func setLeaveAlert(_ on: Bool) {
        leaveAlert = on
        if on {
            keepAlert()
        } else if let savedID {
            LeaveAlerts.cancel(savedID)
            if var saved = SavedTrip.stored(savedID), saved.leaveAlert == true {
                saved.leaveAlert = nil
                SavedTrip.store(saved)
            }
        }
    }

    /// The saved original keeps its alert; the copy being made doesn't get one.
    func copyWithoutAlert() { leaveAlert = false }

    /// Saves the trip as it is now and sets its alerts for the current leave time.
    private func keepAlert() {
        guard leaveAlert else { return }
        guard canAlert, let last = timeline.last else { setLeaveAlert(false); return }
        let saved = snapshot(id: savedID ?? UUID(), name: suggestedName)
        SavedTrip.store(saved)
        markSaved(saved)
        LeaveAlerts.schedule(saved, at: departure, final: last.place.name, arrives: last.arrival)
    }

    /// The last place of the trip, when it's known before planning.
    var finalPlace: Place? {
        if let end { return end }
        if let last = timeline.last { return last.place }
        return lockLast || stops.count == 1 ? stops.last : nil
    }

    /// Driving, waiting and stops in order, in minutes, for the dial.
    var dial: [TripDial.Part] {
        var parts: [TripDial.Part] = []
        var clock = departure
        for row in timeline {
            parts.append(.init(minutes: row.leg.seconds / 60, isStop: false))
            // Waiting for a set time counts as time at the stop.
            let wait = row.arrival.timeIntervalSince(clock) - row.leg.seconds
            let stay = max(wait, 0) / 60 + Double(row.minutes ?? 0)
            if stay > 0 { parts.append(.init(minutes: stay, isStop: true)) }
            clock = row.leaves
        }
        return parts
    }

    var driveSeconds: Double { timeline.reduce(0) { $0 + $1.leg.seconds } }
    var stopSeconds: Double { timeline.reduce(0) { $0 + Double($1.minutes ?? 0) * 60 } }

    /// Times changed but not the places: update a shown route in place, reusing known drive times.
    private func retimed() {
        if plan != nil && canPlan {
            isSaved = false
            settleOwnOrder()
            calculate(keepVisible: true)
        } else {
            edited(replan: true)
        }
    }

    func setWindow(_ window: ArrivalWindow?, for place: Place) {
        windows[place.id] = window
        if window != nil { objective = .time }
        edited(replan: false)
    }

    func setEnd(_ kind: TripEnd, place: Place? = nil) {
        // A stop pinned as the final one isn't special once the trip ends elsewhere, or anywhere.
        if endKind == .open || kind == .open { lockLast = false }
        endKind = kind
        switch kind {
        case .open: end = nil
        case .start: end = start.map { Place(item: $0.item) }
        default: end = place
        }
        edited(replan: true)
    }

    func setObjective(_ value: Plan.Objective) {
        objective = value
        edited(replan: false)
    }

    /// From the route screen: switch Time / Distance / Fuel and re-optimize right away.
    func switchObjective(_ value: Plan.Objective) {
        guard value != objective else { return }
        objective = value
        if canPlan { calculate(keepVisible: plan != nil) } else { edited(replan: false) }
    }

    func clear() {
        invalidate()
        start = nil
        stops = []
        windows = [:]
        rules = []
        flexible = [:]
        searchedArea = [:]
        asked = [:]
        lastSolve = nil
        end = nil
        endKind = nil
        lockFirst = false
        lockLast = false
        ownOrder = false
        hasPlanned = false
        timing = .now
        avoid = .usual
        leaveAlert = false
        stopMinutes = [:]
        savedID = nil
        savedName = ""
        isSaved = false
        note = nil
    }

    /// Opens a saved trip. A planned time that has passed moves to the next day with that time still ahead.
    /// From its alert, a leave time that just passed means leave now, not tomorrow.
    func load(_ saved: SavedTrip, fromAlert: Bool = false) {
        clear()
        savedID = saved.id
        savedName = saved.title
        isSaved = true
        openRequested = true
        start = saved.start.map(Place.init(saved:))
        stops = saved.stops.map(Place.init(saved:))
        endKind = saved.endKind.flatMap(TripEnd.init(rawValue:))
        switch endKind {
        case .open: end = nil
        case .start: end = start.map { Place(item: $0.item) }
        default: end = saved.end.map(Place.init(saved:))
        }
        if endKind != .open && end == nil { endKind = nil }
        rules = (saved.order ?? []).compactMap { pair in
            guard pair.count >= 2, stops.indices.contains(pair[0]), stops.indices.contains(pair[1]),
                  pair[0] != pair[1] else { return nil }
            return OrderRule(first: stops[pair[0]].id, then: stops[pair[1]].id, backToBack: pair.count > 2 && pair[2] == 1)
        }
        lockFirst = saved.lockFirst ?? false
        lockLast = saved.lockLast ?? false
        ownOrder = saved.ownOrder ?? false
        if let value = saved.objective.flatMap(Plan.Objective.init(rawValue:)) { objective = value }

        avoid = saved.avoid ?? AvoidRoads()
        timing = TripTiming(kind: saved.timing, date: saved.timingDate)
        if fromAlert, case .leaveAt(let date) = timing, date <= Date() { timing = .now }
        var days = 0
        if let date = timing.date, date <= Date() {
            let calendar = Calendar.current
            let behind = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
            days = behind
            if let moved = timing.moved(days: days).date, moved <= Date() { days += 1 }
            timing = timing.moved(days: days)
            if let new = timing.date {
                note = "This trip was planned for \(date.formatted(date: .abbreviated, time: .shortened)), so it was moved to \(Format.when(new))."
                isSaved = false
            }
        }
        if days == 0, timing != .now { leaveAlert = saved.leaveAlert == true }
        for (index, stop) in stops.enumerated() {
            if let minutes = saved.minutes, minutes.indices.contains(index) { stopMinutes[stop.id] = minutes[index] }
            if let all = saved.flexible, all.indices.contains(index), let option = all[index] {
                flexible[stop.id] = FlexibleStop(saved: option)
            }
            if let all = saved.windows, all.indices.contains(index), all[index].count == 2,
               let early = Calendar.current.date(byAdding: .day, value: days, to: all[index][0]),
               let late = Calendar.current.date(byAdding: .day, value: days, to: all[index][1]), late > Date(), early <= late {
                windows[stop.id] = ArrivalWindow(earliest: early, latest: late)
            }
        }
    }

    /// Remembers that this trip is stored as `saved`.
    func markSaved(_ saved: SavedTrip) {
        savedID = saved.id
        savedName = saved.title
        isSaved = true
    }

    /// A name to suggest when saving.
    var suggestedName: String {
        if !savedName.isEmpty { return savedName }
        if let place = end.flatMap({ endKind == .custom ? $0 : nil }) ?? (timeline.last { $0.number != nil }?.place ?? stops.last) {
            return place.name
        }
        return ""
    }

    func snapshot(id: UUID = UUID(), name: String? = nil) -> SavedTrip {
        // Keep where the trip was planned from, but don't call it the current location later.
        var from = start?.saved
        if start?.isCurrentLocation == true { from?.name = "Saved start" }
        return SavedTrip(
            id: id,
            start: from,
            stops: stops.map(\.saved),
            end: end?.saved,
            endKind: endKind?.rawValue,
            order: rules.compactMap { rule in
                guard let a = stops.firstIndex(where: { $0.id == rule.first }),
                      let b = stops.firstIndex(where: { $0.id == rule.then }) else { return nil }
                return [a, b, rule.backToBack ? 1 : 0]
            },
            name: name,
            timing: timing.kind,
            timingDate: timing.date,
            minutes: stops.map { minutes(at: $0) },
            windows: stops.map { stop in windows[stop.id].map { [$0.earliest, $0.latest] } ?? [] },
            flexible: stops.map { flexible[$0.id]?.saved },
            lockFirst: lockFirst,
            lockLast: lockLast,
            ownOrder: ownOrder ? true : nil,
            objective: objective.rawValue,
            avoid: avoid.isEmpty ? nil : avoid,
            leaveAlert: leaveAlert ? true : nil,
            leaves: plan == nil ? nil : departure,
            arrives: timeline.last?.arrival,
            dial: plan == nil ? nil : dial.map { [$0.minutes, $0.isStop ? 1 : 0] }
        )
    }

    // MARK: Planning

    /// `always` re-optimizes right away when a route was already planned (used for before/after rules,
    /// which the user expects to take effect immediately).
    private func edited(replan: Bool, always: Bool = false) {
        invalidate()
        isSaved = false
        settleOwnOrder()
        guard replan, hasPlanned, canPlan else { return }
        if always { calculate(); return }
        switch UserDefaults.standard.string(forKey: AppSettings.modeKey) ?? AppSettings.ReplanMode.ask.rawValue {
        case AppSettings.ReplanMode.automatic.rawValue: calculate()
        case AppSettings.ReplanMode.ask.rawValue: replanOffer = true
        default: break
        }
    }

    func cancel() { invalidate() }

    private func invalidate(keepVisible: Bool = false) {
        replanOffer = false
        failure = nil
        task?.cancel()
        linesTask?.cancel()
        roads.cancel()
        task = nil
        linesTask = nil
        closeTask?.cancel()
        closeTask = nil
        closeChoices = [:]
        question = nil
        if !keepVisible { dropPlan() }
        status = nil
        progress = nil
    }

    private func dropPlan() {
        plan = nil
        timeline = []
        routeLines = []
        lateBy = nil
    }

    /// `keepVisible` leaves the current route on screen until the new one is ready.
    func calculate(keepVisible: Bool = false) {
        invalidate(keepVisible: keepVisible)
        guard canPlan, let start else {
            status = missing
            return
        }
        guard windows.isEmpty || stops.count <= 15 else {
            status = "Trips with arrival times support up to 15 stops. Remove a stop or an arrival time."
            return
        }
        let fixed = end != nil
        let goal = objective, keepFirst = lockFirst && !ownOrder, keepLast = lockLast && !ownOrder
        let schedule = windows

        // Rules use stop numbers 1...n.
        var before: [Int: Set<Int>] = [:]
        var directly: [Int: Int] = [:]
        // The user's own order is every stop straight after the one above it.
        if ownOrder { for stop in stops.indices.dropFirst() { directly[stop + 1] = stop } }
        for rule in rules where !ownOrder {
            guard let a = stops.firstIndex(where: { $0.id == rule.first }),
                  let b = stops.firstIndex(where: { $0.id == rule.then }) else { continue }
            if rule.backToBack, directly[b + 1] == nil, !directly.values.contains(a + 1) {
                directly[b + 1] = a + 1
            } else {
                before[b + 1, default: []].insert(a + 1)
            }
        }
        // Every time below is in seconds from `leaving`: now, or the chosen leave time.
        let now = Date()
        var leaving = now
        if case .leaveAt(let date) = timing { leaving = max(date, now) }
        var target: Double?
        if case .arriveBy(let date) = timing { target = date.timeIntervalSince(leaving) }
        let deadline = target
        let stays = stops.map { Double(minutes(at: $0)) * 60 }
        let dwell = Dictionary(uniqueKeysWithValues: stays.enumerated().map { ($0 + 1, $1) })
        // Ask Apple Maps about the time of the drive, to the half hour so small edits reuse answers.
        var driving: Date?
        if case .leaveAt = timing { driving = leaving }
        if case .arriveBy(let date) = timing { driving = date.addingTimeInterval(-stays.reduce(0, +) - 1800) }
        if let time = driving {
            let rounded = Date(timeIntervalSince1970: (time.timeIntervalSince1970 / 1800).rounded() * 1800)
            driving = rounded > now.addingTimeInterval(600) ? rounded : nil
        }
        let base = leaving
        roads.departing = driving
        roads.avoid = avoid
        var times: [Int: ClosedRange<Double>] = [:]
        for (index, stop) in stops.enumerated() {
            if let window = schedule[stop.id] {
                times[index + 1] = window.earliest.timeIntervalSince(base)...window.latest.timeIntervalSince(base)
            }
        }
        let constraints = times
        progress = "Checking roads…"
        task = Task { @MainActor in
            defer { if !Task.isCancelled { task = nil; progress = nil } }
            do {
                // 1. Find every location of each "best on route" chain around the whole trip.
                let anchors = ([start] + stops.filter { flexible[$0.id] == nil } + [end].compactMap { $0 }).map(\.coordinate)
                for stop in stops {
                    guard var option = flexible[stop.id], !option.locked else { continue }
                    let key = anchors.map { String(format: "%.3f,%.3f", $0.latitude, $0.longitude) }.joined(separator: "|")
                    if searchedArea[stop.id] != key {
                        progress = "Finding every \(option.label) near your trip…"
                        option.pool = await PlaceLookup.searchAround(option, anchors: anchors)
                        try Task.checkCancellation()
                        if flexible[stop.id] != nil { flexible[stop.id]?.pool = option.pool }
                        searchedArea[stop.id] = key
                    }
                }
                progress = "Checking roads…"

                // 2. Nodes: the start, every possible location of every stop, then the end.
                // A stop locked in Choose Location still lists its other locations, for comparison only.
                var items: [MKMapItem] = [start.item]
                var candidates: [[Int]] = []
                var lockedNode: [Int: Int] = [:]
                for (index, stop) in stops.enumerated() {
                    var options = [stop.item]
                    if let option = flexible[stop.id], !option.pool.isEmpty {
                        options = option.pool
                        if option.locked {
                            if !options.contains(where: { Self.spot($0).distance(from: Self.spot(stop.item)) < 30 }) {
                                options.insert(stop.item, at: 0)
                            }
                        }
                    }
                    let first = items.count
                    candidates.append(options.map { item in items.append(item); return items.count - 1 })
                    if flexible[stop.id]?.locked == true,
                       let mine = options.firstIndex(where: { Self.spot($0).distance(from: Self.spot(stop.item)) < 30 }) {
                        lockedNode[index] = first + mine
                    }
                }
                if let end { items.append(end.item) }
                let nodes = items
                let spots = nodes.map { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude) }
                let straight: (Int, Int) -> Double = { spots[$0].distance(from: spots[$1]) / 1609.344 }
                let whole = FlexibleTrip(candidates: candidates, nodeCount: nodes.count, fixedEnd: fixed,
                                         lockFirst: keepFirst, lockLast: keepLast,
                                         requiredBefore: before, directlyAfter: directly, windows: constraints,
                                         dwell: dwell, deadline: deadline)

                // 3. Shortlist the locations that suit the whole trip, then look up real drive times only as needed.
                var solving = whole
                for (index, node) in lockedNode { solving.candidates[index] = [node] }
                // The location by the start is always checked against real roads; a straight line can mislead.
                var nearest: [Int: Int] = [:]
                for index in solving.candidates.indices where solving.candidates[index].count > 1 {
                    nearest[index] = solving.candidates[index].min { straight(0, $0) < straight(0, $1) }
                }
                let short = FlexibleRoute.shortlist(solving, objective: goal, always: nearest, straightMiles: straight)
                var checked = 0
                roads.clearFailure()
                // No "vs. your order" comparison (owner decision), so the order the stops were added in isn't looked up.
                let outcome = try await FlexibleRoute.solve(short, objective: goal, straightMiles: straight, fetch: { edges in
                    try await self.roads.legs(edges, items: nodes) { count in
                        checked += count
                        self.progress = "Checking roads · \(checked)"
                    }
                }, compareWithOriginal: false)
                try Task.checkCancellation()
                // Nothing answered at all: offline, so say so rather than show a guessed route.
                if outcome.known.isEmpty, let failure = roads.lastFailure { throw failure }
                estimatedLegs = outcome.estimatedLegs
                let result = outcome.result
                // Flexible stops take the location picked for this trip; they stay flexible for the next plan.
                for (index, node) in result.choice.enumerated() where flexible[stops[index].id] != nil {
                    stops[index] = Place(item: nodes[node], id: stops[index].id)
                }
                lastSolve = LastSolve(trip: whole, nodes: nodes, known: outcome.known, calibration: outcome.calibration,
                                      choice: result.choice, order: result.plan.order, objective: goal)
                // Other locations about as good: check before showing the route, so the question comes with it.
                // If Apple Maps needs a pause first, show the route now and ask when the answers are in.
                let open = stops.filter { flexible[$0.id] != nil }.count
                let ready = open > 0 && roads.hasRoom(for: open * 14)
                if ready {
                    progress = "Comparing locations…"
                    await findCloseChoices()
                    try Task.checkCancellation()
                }
                let points = [start] + stops + [end].compactMap { $0 }
                hasPlanned = true
                plan = result.plan
                buildTimeline(matrix: result.matrix, points: points, order: result.plan.order, fixedEnd: fixed,
                         base: base, deadline: deadline, stays: dwell, windows: constraints)
                status = nil
                // An alert always follows the newest leave time.
                keepAlert()
                routeLines = []
                loadLines([start] + timeline.map(\.place))
                if ready {
                    askCloseCall()
                } else if open > 0 {
                    closeTask = Task { @MainActor in
                        await findCloseChoices()
                        if !Task.isCancelled { askCloseCall() }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                // A route kept on screen while re-planning no longer matches the trip.
                dropPlan()
                if error is OptimizationError {
                    status = ownOrder && !windows.isEmpty
                        ? "Your order can't make every set time. Move a stop, change a time, or switch to Best order."
                        : "No route fits. A stop may be unreachable by car, or an arrival time, pinned stop or before/after rule can't be met. Check those, then try again."
                } else if (error as? MKError)?.code == .loadingThrottled {
                    status = "Apple Maps is limiting requests right now. Wait a minute, then try again."
                } else {
                    status = "Couldn't reach Apple Maps for drive times. Check your internet connection, then try again."
                }
                failure = status
            }
        }
    }

    /// Puts clock times on the chosen order. With an arrival time, works backward to the latest departure.
    private func buildTimeline(matrix: [[Leg]], points: [Place], order: [Int], fixedEnd: Bool, base: Date,
                          deadline: Double?, stays: [Int: Double], windows: [Int: ClosedRange<Double>]) {
        let last = points.count - 1
        let path = [0] + order + (fixedEnd ? [last] : [])
        let places = Array(path.dropFirst())
        let legs = zip(path, places).map { matrix[$0][$1] }
        let seconds = legs.map(\.seconds)
        let waits = places.enumerated().map { $0 == places.count - 1 ? 0 : (stays[$1] ?? 0) }
        let allowed = places.map { windows[$0] }
        var leave = 0.0
        if let deadline {
            let latest = Schedule.latestDeparture(legs: seconds, stays: waits, windows: allowed, deadline: deadline) ?? 0
            // Round down to the minute so the time shown is never too late.
            let clock = base.timeIntervalSinceReferenceDate
            leave = max(0, ((clock + latest) / 60).rounded(.down) * 60 - clock)
        }
        departure = base.addingTimeInterval(leave)
        let arrivals = Schedule.arrivals(departure: leave, legs: seconds, stays: waits, windows: allowed)
        let late = (arrivals.last ?? 0) - (deadline ?? .infinity)
        lateBy = late >= 60 ? late : nil
        timeline = places.enumerated().map { position, node in
            TimelineStop(place: points[node], number: fixedEnd && node == last ? nil : position + 1,
                         leg: legs[position], arrival: base.addingTimeInterval(arrivals[position]),
                         minutes: position == places.count - 1 ? nil : Int((stays[node] ?? 0) / 60))
        }
    }

    /// Drive lines for the map, one request per leg of the chosen order only.
    private func loadLines(_ path: [Place]) {
        linesTask = Task { @MainActor in
            var lines: [MKPolyline] = []
            for (from, to) in zip(path, path.dropFirst()) {
                guard !Task.isCancelled else { return }
                if let line = await roads.line(from: from.item, to: to.item) {
                    guard !Task.isCancelled else { return }
                    lines.append(line)
                    routeLines = lines
                }
            }
        }
    }
}
