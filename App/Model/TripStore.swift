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
        case .start: return "Choose a Start"
        case .stops: return "Add Your First Stop"
        case .end: return "Choose Where to End"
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
    let known: [RouteEdges.Edge: Leg]
    let calibration: FlexibleRoute.Calibration
    let choice: [Int]
    let objective: Plan.Objective
}

/// One location in Choose Location, with how it compares to the pick.
struct LocationChoice: Identifiable {
    let id = UUID()
    let item: MKMapItem
    /// Straight-line miles from the trip start.
    let milesFromStart: Double?
    /// Extra seconds (or miles, for distance/fuel) the whole trip takes compared with the best location.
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
    private(set) var rules: [OrderRule] = []
    private(set) var flexible: [UUID: FlexibleStop] = [:]
    /// What the last plan learned, so other locations can be compared without new lookups.
    @ObservationIgnored private var lastSolve: LastSolve?
    /// The trip area each flexible stop was last searched for, so recalculating doesn't search again.
    @ObservationIgnored private var searchedArea: [UUID: String] = [:]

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
        case .open: return "Ends at last stop"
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
        case .open: return "At last stop"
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
        if offsets.contains(0) { lockFirst = false }
        if offsets.contains(stops.count - 1) { lockLast = false }
        for index in offsets {
            let id = stops[index].id
            windows[id] = nil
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

    /// Manual reordering is the user's own order; pins are cleared so nothing moves unexpectedly.
    func moveStops(from source: IndexSet, to destination: Int) {
        stops.move(fromOffsets: source, toOffset: destination)
        lockFirst = false
        lockLast = false
        edited(replan: true)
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
        if isFirst(place) { lockFirst = false }
        rules.removeAll { $0.first == place.id }
        stops.removeAll { $0.id == place.id }
        stops.append(place)
        lockLast = true
        edited(replan: true)
    }

    // MARK: Order rules

    func stop(_ id: UUID) -> Place? { stops.first { $0.id == id } }

    /// "Any coffee" for a flexible stop, else the place name.
    func displayName(_ id: UUID) -> String {
        if let option = flexible[id], !option.locked { return "any " + option.label }
        return stop(id)?.name ?? ""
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

    /// Choose Location: every known location of a "best on route" stop, nearest to the start first,
    /// with how much each one adds to the whole trip compared with the best.
    func locations(for place: Place) -> [LocationChoice] {
        guard let option = flexible[place.id], let index = stops.firstIndex(where: { $0.id == place.id }) else { return [] }
        let startSpot = start.map { CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        func spot(_ item: MKMapItem) -> CLLocation {
            CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
        }
        func same(_ a: MKMapItem, _ b: MKMapItem) -> Bool { spot(a).distance(from: spot(b)) < 30 }

        // Compare with the last plan's real drive times where known; estimate the rest.
        var cost: [Int: (Double, Bool)] = [:]
        var bestCost: Double?
        if let solve = lastSolve, plan != nil, solve.trip.candidates.count == stops.count {
            let spots = solve.nodes.map(spot)
            let straight: (Int, Int) -> Double = { spots[$0].distance(from: spots[$1]) / 1609.344 }
            func score(_ node: Int) -> (Double, Bool)? {
                var trip = solve.trip
                for other in trip.candidates.indices { trip.candidates[other] = [solve.choice[other]] }
                trip.candidates[index] = [node]
                guard let result = try? FlexibleRoute.evaluate(trip, objective: solve.objective, calibration: solve.calibration,
                                                               straightMiles: straight, known: { solve.known[RouteEdges.Edge($0, $1)] })
                else { return nil }
                let exact = FlexibleRoute.edges(trip, choice: result.choice, order: result.plan.order).allSatisfy { solve.known[$0] != nil }
                let value = solve.objective == .time ? result.plan.estimate.seconds : result.plan.estimate.miles
                return (value, exact)
            }
            for node in solve.trip.candidates[index] {
                if let value = score(node) { cost[node] = value }
            }
            bestCost = cost.values.map(\.0).min()
            func node(of item: MKMapItem) -> Int? {
                solve.trip.candidates[index].first { same(solve.nodes[$0], item) }
            }
            return option.pool.map { item in
                let found = node(of: item).flatMap { cost[$0] }
                return LocationChoice(item: item, milesFromStart: startSpot.map { $0.distance(from: spot(item)) / 1609.344 },
                                      extra: found.flatMap { value in bestCost.map { max(0, value.0 - $0) } },
                                      exact: found?.1 ?? false, isPick: same(item, place.item))
            }.sorted { ($0.milesFromStart ?? 0) < ($1.milesFromStart ?? 0) }
        }
        return option.pool.map { item in
            LocationChoice(item: item, milesFromStart: startSpot.map { $0.distance(from: spot(item)) / 1609.344 },
                           extra: nil, exact: false, isPick: same(item, place.item))
        }.sorted { ($0.milesFromStart ?? 0) < ($1.milesFromStart ?? 0) }
    }

    /// Use one particular location for a "best on route" stop.
    func useLocation(_ item: MKMapItem, for place: Place) {
        guard let index = stops.firstIndex(where: { $0.id == place.id }), flexible[place.id] != nil else { return }
        stops[index] = Place(item: item, id: place.id)
        flexible[place.id]?.locked = true
        edited(replan: true, always: true)
    }

    /// Let TidyRoute pick the location again.
    func useBestLocation(for place: Place) {
        guard flexible[place.id] != nil else { return }
        flexible[place.id]?.locked = false
        edited(replan: true, always: true)
    }

    /// Let a stop use any location from `option` again.
    func makeFlexible(_ place: Place, _ option: FlexibleStop) {
        guard option.pool.count > 1 else { return }
        flexible[place.id] = option
        edited(replan: true)
    }

    func letAppDecide(_ place: Place) {
        if isFirst(place) { lockFirst = false }
        if isLast(place) { lockLast = false }
        edited(replan: true)
    }

    func setWindow(_ window: ArrivalWindow?, for place: Place) {
        windows[place.id] = window
        if window != nil { objective = .time }
        edited(replan: false)
    }

    func setEnd(_ kind: TripEnd, place: Place? = nil) {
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
        lastSolve = nil
        end = nil
        endKind = nil
        lockFirst = false
        lockLast = false
        hasPlanned = false
    }

    func load(_ saved: SavedTrip) {
        clear()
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
    }

    func snapshot() -> SavedTrip {
        SavedTrip(
            start: start.flatMap { $0.isCurrentLocation ? nil : $0.saved },
            stops: stops.map(\.saved),
            end: end?.saved,
            endKind: endKind?.rawValue,
            order: rules.compactMap { rule in
                guard let a = stops.firstIndex(where: { $0.id == rule.first }),
                      let b = stops.firstIndex(where: { $0.id == rule.then }) else { return nil }
                return [a, b, rule.backToBack ? 1 : 0]
            }
        )
    }

    // MARK: Planning

    /// `always` re-optimizes right away when a route was already planned (used for before/after rules,
    /// which the user expects to take effect immediately).
    private func edited(replan: Bool, always: Bool = false) {
        invalidate()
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
        if !keepVisible {
            plan = nil
            timeline = []
            routeLines = []
        }
        status = nil
        progress = nil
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
        let goal = objective, keepFirst = lockFirst, keepLast = lockLast
        let schedule = windows

        // Rules use stop numbers 1...n.
        var before: [Int: Set<Int>] = [:]
        var directly: [Int: Int] = [:]
        for rule in rules {
            guard let a = stops.firstIndex(where: { $0.id == rule.first }),
                  let b = stops.firstIndex(where: { $0.id == rule.then }) else { continue }
            if rule.backToBack, directly[b + 1] == nil, !directly.values.contains(a + 1) {
                directly[b + 1] = a + 1
            } else {
                before[b + 1, default: []].insert(a + 1)
            }
        }
        let leaving = Date()
        var times: [Int: ClosedRange<Double>] = [:]
        for (index, stop) in stops.enumerated() {
            if let window = schedule[stop.id] {
                times[index + 1] = window.earliest.timeIntervalSince(leaving)...window.latest.timeIntervalSince(leaving)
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
                var items: [MKMapItem] = [start.item]
                var candidates: [[Int]] = []
                for stop in stops {
                    var options = [stop.item]
                    if let option = flexible[stop.id], !option.locked, !option.pool.isEmpty { options = option.pool }
                    candidates.append(options.map { item in items.append(item); return items.count - 1 })
                }
                if let end { items.append(end.item) }
                let nodes = items
                let spots = nodes.map { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude) }
                let straight: (Int, Int) -> Double = { spots[$0].distance(from: spots[$1]) / 1609.344 }
                let whole = FlexibleTrip(candidates: candidates, nodeCount: nodes.count, fixedEnd: fixed,
                                         lockFirst: keepFirst, lockLast: keepLast,
                                         requiredBefore: before, directlyAfter: directly, windows: constraints)

                // 3. Shortlist the locations that suit the whole trip, then look up real drive times only as needed.
                let short = FlexibleRoute.shortlist(whole, objective: goal, straightMiles: straight)
                var checked = 0
                let outcome = try await FlexibleRoute.solve(short, objective: goal, straightMiles: straight) { edges in
                    try await self.roads.legs(edges, items: nodes) { count in
                        checked += count
                        self.progress = "Checking roads · \(checked)"
                    }
                }
                try Task.checkCancellation()
                let result = outcome.result
                // Flexible stops take the location picked for this trip; they stay flexible for the next plan.
                for (index, node) in result.choice.enumerated() where flexible[stops[index].id] != nil {
                    stops[index] = Place(item: nodes[node], id: stops[index].id)
                }
                let points = [start] + stops + [end].compactMap { $0 }
                hasPlanned = true
                departure = leaving
                plan = result.plan
                lastSolve = LastSolve(trip: whole, nodes: nodes, known: outcome.known, calibration: outcome.calibration,
                                      choice: result.choice, objective: goal)
                timeline = Self.timeline(matrix: result.matrix, points: points, order: result.plan.order,
                                         fixedEnd: fixed, departure: leaving, windows: constraints)
                status = nil
                routeLines = []
                loadLines([start] + timeline.map(\.place))
            } catch {
                guard !Task.isCancelled else { return }
                if error is OptimizationError {
                    status = "No route fits. A stop may be unreachable by car, or an arrival time, pinned stop or before/after rule can't be met. Check those, then try again."
                } else if (error as? MKError)?.code == .loadingThrottled {
                    status = "Apple Maps is limiting requests right now. Wait a minute, then try again."
                } else {
                    status = "Couldn't reach Apple Maps for drive times. Check your internet connection, then try again."
                }
                failure = status
            }
        }
    }

    private static func timeline(matrix: [[Leg]], points: [Place], order: [Int], fixedEnd: Bool,
                                 departure: Date, windows: [Int: ClosedRange<Double>]) -> [TimelineStop] {
        let last = points.count - 1
        let path = [0] + order + (fixedEnd ? [last] : [])
        var elapsed = 0.0
        var rows: [TimelineStop] = []
        for (position, (from, to)) in zip(path, path.dropFirst()).enumerated() {
            let leg = matrix[from][to]
            elapsed += leg.seconds
            if let window = windows[to] { elapsed = max(elapsed, window.lowerBound) }
            let isEnd = fixedEnd && to == last
            rows.append(TimelineStop(place: points[to], number: isEnd ? nil : position + 1,
                                     leg: leg, arrival: departure.addingTimeInterval(elapsed)))
        }
        return rows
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
