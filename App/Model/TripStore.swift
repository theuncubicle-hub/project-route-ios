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
struct OrderRule: Hashable {
    let first: UUID
    let then: UUID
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

    func addStop(_ place: Place) {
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

    func addRule(first: Place, then: Place) {
        guard !wouldConflict(first: first, then: then) else { return }
        rules.removeAll { $0.first == then.id && $0.then == first.id }
        if !rules.contains(OrderRule(first: first.id, then: then.id)) {
            rules.append(OrderRule(first: first.id, then: then.id))
        }
        // Pins that the rule would contradict give way to the rule.
        if isFirst(then) { lockFirst = false }
        if isLast(first) { lockLast = false }
        edited(replan: true, always: true)
    }

    func removeRule(_ rule: OrderRule) {
        rules.removeAll { $0 == rule }
        edited(replan: true, always: true)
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

    func clear() {
        invalidate()
        start = nil
        stops = []
        windows = [:]
        rules = []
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
            guard pair.count == 2, stops.indices.contains(pair[0]), stops.indices.contains(pair[1]),
                  pair[0] != pair[1] else { return nil }
            return OrderRule(first: stops[pair[0]].id, then: stops[pair[1]].id)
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
                return [a, b]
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

    private func invalidate() {
        replanOffer = false
        failure = nil
        task?.cancel()
        linesTask?.cancel()
        roads.cancel()
        task = nil
        linesTask = nil
        plan = nil
        timeline = []
        routeLines = []
        status = nil
        progress = nil
    }

    func calculate() {
        invalidate()
        guard canPlan, let start else {
            status = missing
            return
        }
        guard windows.isEmpty || stops.count <= 15 else {
            status = "Trips with arrival times support up to 15 stops. Remove a stop or an arrival time."
            return
        }
        let points = [start] + stops + [end].compactMap { $0 }
        let fixed = end != nil
        let goal = objective, keepFirst = lockFirst, keepLast = lockLast
        let schedule = windows
        // Matrix index of each stop is its position in `points`.
        var before: [Int: Set<Int>] = [:]
        for rule in rules {
            if let a = stops.firstIndex(where: { $0.id == rule.first }),
               let b = stops.firstIndex(where: { $0.id == rule.then }) {
                before[b + 1, default: []].insert(a + 1)
            }
        }
        let order = before
        progress = "Checking roads…"
        task = Task { @MainActor in
            defer { if !Task.isCancelled { task = nil; progress = nil } }
            do {
                let (matrix, nearby) = try await roads.matrix(points, fixedEnd: fixed, lockFirst: keepFirst, lockLast: keepLast,
                                                              requiredBefore: order) { done, count in
                    self.progress = "Checking roads · \(done) of \(count)"
                }
                try Task.checkCancellation()
                let leaving = Date()
                var times: [Int: ClosedRange<Double>] = [:]
                for (index, place) in points.enumerated() {
                    if let window = schedule[place.id] {
                        times[index] = window.earliest.timeIntervalSince(leaving)...window.latest.timeIntervalSince(leaving)
                    }
                }
                let constraints = times
                let result = try await Task.detached(priority: .userInitiated) {
                    try Plan(matrix: matrix, fixedEnd: fixed, objective: goal,
                             lockFirst: keepFirst, lockLast: keepLast, windows: constraints, nearby: nearby,
                             requiredBefore: order)
                }.value
                try Task.checkCancellation()
                hasPlanned = true
                departure = leaving
                plan = result
                timeline = Self.timeline(matrix: matrix, points: points, order: result.order,
                                         fixedEnd: fixed, departure: leaving, windows: constraints)
                status = nil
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
                let request = MKDirections.Request()
                request.source = from.item
                request.destination = to.item
                request.transportType = .automobile
                if let route = try? await MKDirections(request: request).calculate().routes.first {
                    guard !Task.isCancelled else { return }
                    lines.append(route.polyline)
                    routeLines = lines
                }
                try? await Task.sleep(for: .seconds(1.2))
            }
        }
    }
}
