import Foundation

/// A trip where a stop may have several possible locations ("any Starbucks", "any coffee shop").
/// Node indexes point into one shared matrix: 0 is the start, then every candidate location,
/// then the end as the last node when `fixedEnd` is true.
/// Stop numbers in rules, pins and windows are logical stops, counted from 1.
public struct FlexibleTrip {
    /// For each logical stop, the node indexes it may use. One entry means a fixed place.
    public var candidates: [[Int]]
    public var nodeCount: Int
    public var fixedEnd: Bool
    public var lockFirst: Bool
    public var lockLast: Bool
    public var requiredBefore: [Int: Set<Int>]
    public var directlyAfter: [Int: Int]
    public var windows: [Int: ClosedRange<Double>]
    /// Seconds spent at each logical stop.
    public var dwell: [Int: Double]
    /// Arrive at the last place by this time, on the same clock as `windows`.
    public var deadline: Double?

    public init(candidates: [[Int]], nodeCount: Int, fixedEnd: Bool,
                lockFirst: Bool = false, lockLast: Bool = false,
                requiredBefore: [Int: Set<Int>] = [:], directlyAfter: [Int: Int] = [:],
                windows: [Int: ClosedRange<Double>] = [:],
                dwell: [Int: Double] = [:], deadline: Double? = nil) {
        self.candidates = candidates
        self.nodeCount = nodeCount
        self.fixedEnd = fixedEnd
        self.lockFirst = lockFirst
        self.lockLast = lockLast
        self.requiredBefore = requiredBefore
        self.directlyAfter = directlyAfter
        self.windows = windows
        self.dwell = dwell
        self.deadline = deadline
    }

    var endNode: Int? { fixedEnd ? nodeCount - 1 : nil }
}

public struct FlexibleResult {
    /// The node chosen for each logical stop.
    public let choice: [Int]
    /// The plan over the chosen places: 0 = start, 1...n = logical stops, n + 1 = end.
    public let plan: Plan
    /// Drive legs between the chosen places, in the plan's indexing.
    public let matrix: [[Leg]]
    /// Road lookups made while solving.
    public let lookups: Int
}

public enum FlexibleRoute {
    /// Limits work so the exact solver stays fast on a phone.
    static let budget = 20_000_000.0

    /// Every pick of one location per stop, trimmed to what the solver can afford.
    public static func combinations(_ candidates: [[Int]]) -> [[Int]] {
        let n = candidates.count
        let perCombo = n <= 15 ? Double(max(1, (1 << n) * n * n)) : budget / 8
        let allowed = max(1, Int(budget / perCombo))
        var lists = candidates.map { $0.isEmpty ? [] : $0 }
        guard !lists.contains(where: \.isEmpty) else { return [] }
        func product() -> Int { lists.reduce(1) { min($0 * $1.count, Int.max / 64) } }
        // Drop the least likely (last-listed) locations first, from the stop with the most choices.
        while product() > allowed, let widest = lists.indices.max(by: { lists[$0].count < lists[$1].count }),
              lists[widest].count > 1 {
            lists[widest].removeLast()
        }
        var result: [[Int]] = [[]]
        for list in lists {
            result = result.flatMap { prefix in list.map { prefix + [$0] } }
        }
        return result
    }

    /// The cheapest plans over all location picks (one per pick, best first), using `matrix` (node × node).
    public static func ranked(_ trip: FlexibleTrip, matrix: [[Leg]], objective: Plan.Objective,
                              limit: Int = 1) throws -> [FlexibleResult] {
        var scored: [(score: Double, result: FlexibleResult)] = []
        for choice in combinations(trip.candidates) {
            let nodes = [0] + choice + (trip.endNode.map { [$0] } ?? [])
            let sub = nodes.map { i in nodes.map { j in i == j ? Leg.zero : matrix[i][j] } }
            guard let plan = try? Plan(matrix: sub, fixedEnd: trip.fixedEnd, objective: objective,
                                       lockFirst: trip.lockFirst, lockLast: trip.lockLast, windows: trip.windows,
                                       requiredBefore: trip.requiredBefore, directlyAfter: trip.directlyAfter,
                                       dwell: trip.dwell, deadline: trip.deadline)
            else { continue }
            let score = objective == .time ? plan.estimate.seconds : plan.estimate.miles
            scored.append((score, FlexibleResult(choice: choice, plan: plan, matrix: sub, lookups: 0)))
        }
        guard !scored.isEmpty else { throw OptimizationError.noRoute }
        return scored.sorted { $0.score < $1.score }.prefix(max(1, limit)).map(\.result)
    }

    /// The cheapest plan over all location picks, using `matrix` (node × node).
    public static func best(_ trip: FlexibleTrip, matrix: [[Leg]], objective: Plan.Objective) throws -> FlexibleResult {
        try ranked(trip, matrix: matrix, objective: objective)[0]
    }

    /// Narrows each "any location" stop to the `keep` locations that make the whole trip cheapest,
    /// judged with typical drive speeds. Exact drive times are then looked up only among these.
    /// `always` names one location per stop (by index) that is kept however it scores.
    public static func shortlist(_ trip: FlexibleTrip, objective: Plan.Objective, keep: Int = 4,
                                 always: [Int: Int] = [:],
                                 straightMiles: (Int, Int) -> Double,
                                 calibration: Calibration = .typical) -> FlexibleTrip {
        var trip = trip
        let matrix = (0..<trip.nodeCount).map { i in
            (0..<trip.nodeCount).map { j in i == j ? Leg.zero : calibration.guess(straightMiles(i, j)) }
        }
        for index in trip.candidates.indices where trip.candidates[index].count > keep {
            var scores: [(node: Int, score: Double)] = []
            for node in trip.candidates[index] {
                var single = trip
                single.candidates[index] = [node]
                // Other wide stops: judge against their nearest few so this stays quick.
                for other in single.candidates.indices where other != index && single.candidates[other].count > keep {
                    single.candidates[other] = Array(single.candidates[other].prefix(keep))
                }
                guard let plan = try? best(single, matrix: matrix, objective: objective).plan else { continue }
                scores.append((node, objective == .time ? plan.estimate.seconds : plan.estimate.miles))
            }
            var kept = scores.sorted { $0.score < $1.score }.prefix(keep).map(\.node)
            if let node = always[index], trip.candidates[index].contains(node), !kept.contains(node) { kept.append(node) }
            if !kept.isEmpty { trip.candidates[index] = kept }
        }
        return trip
    }

    /// Node-to-node edges driven by a plan, in order.
    public static func edges(_ trip: FlexibleTrip, choice: [Int], order: [Int]) -> [RouteEdges.Edge] {
        let path = [0] + order.map { choice[$0 - 1] } + (trip.endNode.map { [$0] } ?? [])
        return zip(path, path.dropFirst()).compactMap { $0 == $1 ? nil : RouteEdges.Edge($0, $1) }
    }

    /// Turns straight-line distance into a drive guess.
    public struct Calibration {
        public var milesFactor: Double
        public var secondsPerMile: Double

        public init(milesFactor: Double, secondsPerMile: Double) {
            self.milesFactor = milesFactor
            self.secondsPerMile = secondsPerMile
        }

        /// Never slower or longer than a real drive (straight line at 70 mph), so no location is ruled out by a bad guess.
        public static let bound = Calibration(milesFactor: 1.0, secondsPerMile: 3600.0 / 70)
        /// A typical drive in town, for ranking and for "about" figures.
        public static let typical = Calibration(milesFactor: 1.3, secondsPerMile: 3600.0 / 30)

        public func guess(_ straightMiles: Double) -> Leg {
            Leg(seconds: straightMiles * secondsPerMile, miles: straightMiles * milesFactor)
        }

        /// Average of real legs seen on this trip, for "about" figures; typical when too few are known.
        public static func learned(_ samples: [(straightMiles: Double, real: Leg)]) -> Calibration {
            let usable = samples.filter { $0.straightMiles > 0.5 && $0.real.seconds.isFinite && $0.real.miles.isFinite }
            guard usable.count >= 3 else { return .typical }
            let miles = usable.map { $0.real.miles / $0.straightMiles }.reduce(0, +) / Double(usable.count)
            let seconds = usable.map { $0.real.seconds / $0.straightMiles }.reduce(0, +) / Double(usable.count)
            return Calibration(milesFactor: max(1.0, min(2.0, miles)), secondsPerMile: max(3600.0 / 70, min(3600.0 / 10, seconds)))
        }
    }

    /// The best plan using real legs where known and calibrated guesses elsewhere. No lookups.
    public static func evaluate(_ trip: FlexibleTrip, objective: Plan.Objective, calibration: Calibration,
                                straightMiles: (Int, Int) -> Double, known: (Int, Int) -> Leg?) throws -> FlexibleResult {
        let matrix = (0..<trip.nodeCount).map { i in
            (0..<trip.nodeCount).map { j in
                i == j ? Leg.zero : (known(i, j) ?? calibration.guess(straightMiles(i, j)))
            }
        }
        return try best(trip, matrix: matrix, objective: objective)
    }

    /// Finds the best route while asking for as few real drive times as possible.
    /// Unknown legs use a guess that is never slower than the real drive. Each round looks up the legs
    /// of the few best-looking routes; when the best route uses only real legs, no other pick can beat it.
    public static func solve(_ trip: FlexibleTrip, objective: Plan.Objective,
                             straightMiles: (Int, Int) -> Double,
                             fetch: ([RouteEdges.Edge]) async throws -> [RouteEdges.Edge: Leg],
                             maxRounds: Int = 30, routesPerRound: Int = 2,
                             compareWithOriginal: Bool = true) async throws -> FlexibleOutcome {
        var known: [RouteEdges.Edge: Leg] = [:]
        /// Legs the road service couldn't answer (busy or offline). They use a typical-speed estimate.
        var unavailable = Set<RouteEdges.Edge>()
        /// Starts at the never-slower bound; once a few real legs are in, tightens to well under this
        /// trip's own average speed (70% of it), so only legs far faster than the area's roads could be misjudged.
        func guide() -> Calibration {
            let samples = known.map { (straightMiles: straightMiles($0.key.from, $0.key.to), real: $0.value) }
            let usable = samples.filter { $0.straightMiles > 0.5 && $0.real.seconds.isFinite }
            guard usable.count >= 4 else { return .bound }
            let average = Calibration.learned(samples)
            return Calibration(milesFactor: max(Calibration.bound.milesFactor, average.milesFactor * 0.85),
                               secondsPerMile: max(Calibration.bound.secondsPerMile, average.secondsPerMile * 0.7))
        }
        func typical() -> Calibration {
            .learned(known.map { (straightMiles: straightMiles($0.key.from, $0.key.to), real: $0.value) })
        }
        func matrix() -> [[Leg]] {
            let calibration = guide(), fallback = typical()
            return (0..<trip.nodeCount).map { i in
                (0..<trip.nodeCount).map { j in
                    let edge = RouteEdges.Edge(i, j)
                    if i == j { return .zero }
                    if let leg = known[edge] { return leg }
                    return unavailable.contains(edge) ? fallback.guess(straightMiles(i, j)) : calibration.guess(straightMiles(i, j))
                }
            }
        }
        func settled(_ edge: RouteEdges.Edge) -> Bool { known[edge] != nil || unavailable.contains(edge) }
        func learn(_ edges: [RouteEdges.Edge]) async throws {
            var seen = Set<RouteEdges.Edge>()
            let missing = edges.filter { !settled($0) && seen.insert($0).inserted }
            guard !missing.isEmpty else { return }
            let found = try await fetch(missing)
            for edge in missing {
                if let leg = found[edge] { known[edge] = leg } else { unavailable.insert(edge) }
            }
        }

        var candidates = try ranked(trip, matrix: matrix(), objective: objective, limit: routesPerRound)
        var rounds = 0
        while rounds < maxRounds {
            let route = edges(trip, choice: candidates[0].choice, order: candidates[0].plan.order)
            if route.allSatisfy(settled) { break }
            try await learn(candidates.flatMap { edges(trip, choice: $0.choice, order: $0.plan.order) })
            rounds += 1
            candidates = try ranked(trip, matrix: matrix(), objective: objective, limit: routesPerRound)
        }
        let result = candidates[0]
        // Real legs for the user's own order too, so the savings are honest.
        if compareWithOriginal {
            try await learn(edges(trip, choice: result.choice, order: Array(1...trip.candidates.count)))
        }
        let full = matrix()
        let nodes = [0] + result.choice + (trip.endNode.map { [$0] } ?? [])
        let sub = nodes.map { i in nodes.map { j in i == j ? Leg.zero : full[i][j] } }
        let plan = try Plan(matrix: sub, fixedEnd: trip.fixedEnd, objective: objective,
                            lockFirst: trip.lockFirst, lockLast: trip.lockLast, windows: trip.windows,
                            requiredBefore: trip.requiredBefore, directlyAfter: trip.directlyAfter,
                                       dwell: trip.dwell, deadline: trip.deadline)
        let estimated = edges(trip, choice: result.choice, order: plan.order).filter { unavailable.contains($0) }.count
        return FlexibleOutcome(result: FlexibleResult(choice: result.choice, plan: plan, matrix: sub, lookups: known.count),
                               known: known, calibration: typical(), rounds: rounds, estimatedLegs: estimated)
    }
}

/// Another location for a stop that changes the whole trip so little that the user may prefer it.
public struct CloseCall: Equatable {
    public let node: Int
    /// How the whole trip changes compared with the current pick. Negative is better than the pick.
    public let extraSeconds: Double
    public let extraMiles: Double
    /// Where the stop falls in the trip with this location, counted from 1.
    public let position: Int
}

public extension FlexibleRoute {
    /// Locations for one stop within `maxSeconds` and `maxMiles` of the current pick, everything else held.
    /// Only locations whose every leg has a real drive time are returned: first the best one, then
    /// `nearest` (the one by the start) when it is also close. `known` gains the legs looked up here.
    static func closeCalls(_ trip: FlexibleTrip, choice: [Int], stop index: Int, nearest: Int?,
                           objective: Plan.Objective, calibration: Calibration,
                           known: inout [RouteEdges.Edge: Leg],
                           maxSeconds: Double = 180, maxMiles: Double = 1, contenders: Int = 4,
                           straightMiles: (Int, Int) -> Double,
                           fetch: ([RouteEdges.Edge]) async throws -> [RouteEdges.Edge: Leg]) async throws -> [CloseCall] {
        let pick = choice[index]
        let end = trip.fixedEnd ? [trip.nodeCount - 1] : []

        func plan(_ node: Int) -> (plan: Plan, edges: [RouteEdges.Edge])? {
            var mine = choice
            mine[index] = node
            let nodes = [0] + mine + end
            let matrix = nodes.map { i in
                nodes.map { j in i == j ? Leg.zero : (known[RouteEdges.Edge(i, j)] ?? calibration.guess(straightMiles(i, j))) }
            }
            guard let plan = try? Plan(matrix: matrix, fixedEnd: trip.fixedEnd, objective: objective,
                                       lockFirst: trip.lockFirst, lockLast: trip.lockLast, windows: trip.windows,
                                       requiredBefore: trip.requiredBefore, directlyAfter: trip.directlyAfter,
                                       dwell: trip.dwell, deadline: trip.deadline) else { return nil }
            return (plan, edges(trip, choice: mine, order: plan.order))
        }
        guard let start = plan(pick) else { return [] }

        // The cheapest places to slip each location into the trip, as the crow flies.
        let rest = [0] + start.plan.order.filter { $0 != index + 1 }.map { choice[$0 - 1] } + end
        func detour(_ node: Int) -> Double {
            var best = zip(rest, rest.dropFirst()).map { straightMiles($0, node) + straightMiles(node, $1) - straightMiles($0, $1) }.min() ?? .infinity
            if !trip.fixedEnd, let last = rest.last { best = min(best, straightMiles(last, node)) }
            return best
        }
        var checked = Array(trip.candidates[index].filter { $0 != pick }.map { ($0, detour($0)) }
            .sorted { $0.1 < $1.1 }.prefix(contenders).map(\.0))
        if let nearest, nearest != pick, trip.candidates[index].contains(nearest), !checked.contains(nearest) { checked.append(nearest) }

        // Learning a leg can change the best order, so look again a few times.
        for _ in 0..<3 {
            let missing = Set(([pick] + checked).flatMap { plan($0)?.edges ?? [] }.filter { known[$0] == nil })
            guard !missing.isEmpty else { break }
            let found = try await fetch(Array(missing))
            for (edge, leg) in found { known[edge] = leg }
            if found.isEmpty { break }
        }
        guard let base = plan(pick), base.edges.allSatisfy({ known[$0] != nil }) else { return [] }
        let close = checked.compactMap { node -> CloseCall? in
            guard let mine = plan(node), mine.edges.allSatisfy({ known[$0] != nil }),
                  let position = mine.plan.order.firstIndex(of: index + 1) else { return nil }
            let seconds = mine.plan.estimate.seconds - base.plan.estimate.seconds
            let miles = mine.plan.estimate.miles - base.plan.estimate.miles
            guard seconds <= maxSeconds, miles <= maxMiles else { return nil }
            return CloseCall(node: node, extraSeconds: seconds, extraMiles: miles, position: position + 1)
        }.sorted { objective == .time ? $0.extraSeconds < $1.extraSeconds : $0.extraMiles < $1.extraMiles }
        guard let best = close.first else { return [] }
        return [best] + close.dropFirst().filter { $0.node == nearest }
    }
}

/// Everything learned while solving, kept so other location picks can be compared without new lookups.
public struct FlexibleOutcome {
    public let result: FlexibleResult
    public let known: [RouteEdges.Edge: Leg]
    public let calibration: FlexibleRoute.Calibration
    public let rounds: Int
    /// Legs of the chosen route that are estimates because the road service couldn't answer.
    public let estimatedLegs: Int
}
