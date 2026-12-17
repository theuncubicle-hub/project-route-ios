/// Road queries for the exact solver, or two complete candidate itineraries for large inputs.
public enum RouteEdges {
    public struct Edge: Hashable {
        public let from: Int
        public let to: Int

        public init(_ from: Int, _ to: Int) {
            self.from = from
            self.to = to
        }
    }

    public static func requests(stops n: Int, fixedEnd: Bool, lockFirst: Bool, lockLast: Bool,
                                requiredBefore: [Int: Set<Int>] = [:],
                                proximity: (Int, Int) -> Double) -> [Edge] {
        guard n > 0 else { return [] }
        if n <= 15 {
            var pairs: [Edge] = []
            for i in 0...n {
                for j in 1...n where i != j {
                    if lockFirst && ((i == 0) != (j == 1)) { continue }
                    if lockLast && i == n { continue }
                    if lockLast && n > 1 && i == 0 && j == n { continue }
                    pairs.append(Edge(i, j))
                }
                if fixedEnd && i > 0 && (!lockLast || i == n) { pairs.append(Edge(i, n + 1)) }
            }
            return pairs
        }

        // Use proximity only to propose an order. Score both orders using road estimates.
        var path = [0] + nearbyOrder(stops: n, lockFirst: lockFirst, lockLast: lockLast,
                                     requiredBefore: requiredBefore, proximity: proximity)
        if fixedEnd { path.append(n + 1) }
        var pairs = (1..<path.count).map { Edge($0 - 1, $0) }
        for (a, b) in zip(path, path.dropFirst()) where b != a + 1 {
            pairs.append(Edge(a, b))
        }
        return pairs
    }

    public static func nearbyOrder(stops n: Int, lockFirst: Bool, lockLast: Bool,
                                   requiredBefore: [Int: Set<Int>] = [:],
                                   proximity: (Int, Int) -> Double) -> [Int] {
        guard n > 1 else { return n == 1 ? [1] : [] }
        var path = [0]
        var pool = Array(1...n)
        if lockLast { pool.removeLast() }
        if lockFirst { path.append(pool.removeFirst()) }
        while let from = path.last {
            let visited = Set(path)
            let ready = pool.indices.filter { (requiredBefore[pool[$0]] ?? []).isSubset(of: visited) }
            // If rules conflict, fall back to any remaining stop so the list stays complete.
            let choices = ready.isEmpty ? Array(pool.indices) : ready
            guard let next = choices.min(by: { proximity(from, pool[$0]) < proximity(from, pool[$1]) }) else { break }
            path.append(pool.remove(at: next))
        }
        if lockLast { path.append(n) }
        return Array(path.dropFirst())
    }
}
