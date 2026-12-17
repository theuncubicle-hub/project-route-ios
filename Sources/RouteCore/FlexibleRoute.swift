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

    public init(candidates: [[Int]], nodeCount: Int, fixedEnd: Bool,
                lockFirst: Bool = false, lockLast: Bool = false,
                requiredBefore: [Int: Set<Int>] = [:], directlyAfter: [Int: Int] = [:],
                windows: [Int: ClosedRange<Double>] = [:]) {
        self.candidates = candidates
        self.nodeCount = nodeCount
        self.fixedEnd = fixedEnd
        self.lockFirst = lockFirst
        self.lockLast = lockLast
        self.requiredBefore = requiredBefore
        self.directlyAfter = directlyAfter
        self.windows = windows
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

    /// The cheapest plan over all location picks, using `matrix` (node × node).
    public static func best(_ trip: FlexibleTrip, matrix: [[Leg]], objective: Plan.Objective) throws -> FlexibleResult {
        var winner: (score: Double, result: FlexibleResult)?
        for choice in combinations(trip.candidates) {
            let nodes = [0] + choice + (trip.endNode.map { [$0] } ?? [])
            let sub = nodes.map { i in nodes.map { j in i == j ? Leg.zero : matrix[i][j] } }
            guard let plan = try? Plan(matrix: sub, fixedEnd: trip.fixedEnd, objective: objective,
                                       lockFirst: trip.lockFirst, lockLast: trip.lockLast, windows: trip.windows,
                                       requiredBefore: trip.requiredBefore, directlyAfter: trip.directlyAfter)
            else { continue }
            let score = objective == .time ? plan.estimate.seconds : plan.estimate.miles
            if winner == nil || score < winner!.score {
                winner = (score, FlexibleResult(choice: choice, plan: plan, matrix: sub, lookups: 0))
            }
        }
        guard let winner else { throw OptimizationError.noRoute }
        return winner.result
    }

    /// Node-to-node edges driven by a plan, in order.
    public static func edges(_ trip: FlexibleTrip, choice: [Int], order: [Int]) -> [RouteEdges.Edge] {
        let path = [0] + order.map { choice[$0 - 1] } + (trip.endNode.map { [$0] } ?? [])
        return zip(path, path.dropFirst()).compactMap { $0 == $1 ? nil : RouteEdges.Edge($0, $1) }
    }

    /// Finds the best route while asking for as few real drive times as possible.
    /// Unknown legs use `estimate`, which should be on the low side. Each round asks the road service
    /// only for the legs of the current best route; when the best route uses only real legs, it is final.
    public static func solve(_ trip: FlexibleTrip, objective: Plan.Objective,
                             estimate: (Int, Int) -> Leg,
                             fetch: ([RouteEdges.Edge]) async throws -> [RouteEdges.Edge: Leg],
                             maxRounds: Int = 8) async throws -> FlexibleResult {
        var known: [RouteEdges.Edge: Leg] = [:]
        func matrix() -> [[Leg]] {
            (0..<trip.nodeCount).map { i in
                (0..<trip.nodeCount).map { j in
                    i == j ? .zero : (known[RouteEdges.Edge(i, j)] ?? estimate(i, j))
                }
            }
        }
        func learn(_ edges: [RouteEdges.Edge]) async throws {
            let missing = Array(Set(edges.filter { known[$0] == nil }))
            guard !missing.isEmpty else { return }
            let found = try await fetch(missing)
            for edge in missing { known[edge] = found[edge] ?? .missing }
        }

        var result = try best(trip, matrix: matrix(), objective: objective)
        var rounds = 0
        while rounds < maxRounds {
            let route = edges(trip, choice: result.choice, order: result.plan.order)
            if route.allSatisfy({ known[$0] != nil }) { break }
            try await learn(route)
            rounds += 1
            result = try best(trip, matrix: matrix(), objective: objective)
        }
        // Real legs for the final route and for the user's own order, so the savings are honest.
        let original = Array(1...trip.candidates.count)
        try await learn(edges(trip, choice: result.choice, order: result.plan.order)
                        + edges(trip, choice: result.choice, order: original))
        let full = matrix()
        let nodes = [0] + result.choice + (trip.endNode.map { [$0] } ?? [])
        let sub = nodes.map { i in nodes.map { j in i == j ? Leg.zero : full[i][j] } }
        let plan = try Plan(matrix: sub, fixedEnd: trip.fixedEnd, objective: objective,
                            lockFirst: trip.lockFirst, lockLast: trip.lockLast, windows: trip.windows,
                            requiredBefore: trip.requiredBefore, directlyAfter: trip.directlyAfter)
        return FlexibleResult(choice: result.choice, plan: plan, matrix: sub, lookups: known.count)
    }
}
