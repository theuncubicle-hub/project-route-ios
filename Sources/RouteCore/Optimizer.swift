import Foundation

public enum OptimizationError: Error { case invalidMatrix, tooManyStops, noRoute }

/// Exact minimum-cost open or closed itinerary with fixed start and optional fixed end.
/// Matrix indexes: start = 0, stops = 1...stopCount, optional end = stopCount + 1.
public enum Optimizer {
    /// `requiredBefore[j]` lists stops that must be visited before stop `j` (e.g. pick up before drop off).
    /// `dwell[j]` is time spent at stop `j`, in the same unit as `cost`.
    /// `directlyAfter[j] = i` means stop `j` must come immediately after stop `i`, with nothing between.
    public static func order(cost: [[Double]], stopCount n: Int, fixedEnd: Bool,
                             windows: [Int: ClosedRange<Double>] = [:],
                             requiredBefore: [Int: Set<Int>] = [:],
                             directlyAfter: [Int: Int] = [:],
                             dwell: [Int: Double] = [:]) throws -> [Int] {
        guard n >= 0, n <= 15 else { throw OptimizationError.tooManyStops }
        let size = n + 1 + (fixedEnd ? 1 : 0)
        guard cost.count == size, cost.allSatisfy({ $0.count == size && $0.allSatisfy { !$0.isNaN && $0 >= 0 } }) else { throw OptimizationError.invalidMatrix }
        guard windows.keys.allSatisfy({ $0 > 0 && $0 <= n }) else { throw OptimizationError.invalidMatrix }
        guard dwell.allSatisfy({ $0.key > 0 && $0.key <= n && $0.value.isFinite && $0.value >= 0 }) else { throw OptimizationError.invalidMatrix }
        let stay = (0..<n).map { dwell[$0 + 1] ?? 0 }
        guard requiredBefore.allSatisfy({ key, value in
            key > 0 && key <= n && value.allSatisfy { $0 > 0 && $0 <= n && $0 != key }
        }) else { throw OptimizationError.invalidMatrix }
        guard directlyAfter.allSatisfy({ $0.key > 0 && $0.key <= n && $0.value > 0 && $0.value <= n && $0.key != $0.value }),
              Set(directlyAfter.values).count == directlyAfter.count else { throw OptimizationError.invalidMatrix }
        // With time costs, earlier arrival dominates because waiting is allowed.
        func arrival(_ time: Double, at index: Int) -> Double {
            guard let window = windows[index] else { return time }
            return time <= window.upperBound ? max(time, window.lowerBound) : .infinity
        }
        if n == 0 {
            if fixedEnd && !cost[0][1].isFinite { throw OptimizationError.noRoute }
            return []
        }
        let count = 1 << n
        // Bit mask of the stops that must already be visited before each stop.
        let needs: [Int] = (0..<n).map { j in
            var stops = requiredBefore[j + 1] ?? []
            if let previous = directlyAfter[j + 1] { stops.insert(previous) }
            return stops.reduce(0) { $0 | (1 << ($1 - 1)) }
        }
        // Zero-based required predecessor / successor, or -1.
        var pred = Array(repeating: -1, count: n)
        var succ = Array(repeating: -1, count: n)
        for (then, first) in directlyAfter {
            pred[then - 1] = first - 1
            succ[first - 1] = then - 1
        }
        var dp = Array(repeating: Double.infinity, count: count * n)
        var parent = Array(repeating: -1, count: count * n)
        for j in 0..<n where needs[j] == 0 && pred[j] < 0 { dp[(1 << j) * n + j] = arrival(cost[0][j + 1], at: j + 1) }
        for mask in 1..<count {
            for j in 0..<n where mask & (1 << j) != 0 {
                let previous = mask ^ (1 << j)
                if previous == 0 || previous & needs[j] != needs[j] { continue }
                for k in 0..<n where previous & (1 << k) != 0 {
                    if pred[j] >= 0 && pred[j] != k { continue }
                    if succ[k] >= 0 && succ[k] != j { continue }
                    let candidate = arrival(dp[previous * n + k] + stay[k] + cost[k + 1][j + 1], at: j + 1)
                    if candidate < dp[mask * n + j] {
                        dp[mask * n + j] = candidate
                        parent[mask * n + j] = k
                    }
                }
            }
        }
        var mask = count - 1
        var best = Double.infinity
        var last = -1
        for j in 0..<n {
            let candidate = dp[mask * n + j] + stay[j] + (fixedEnd ? cost[j + 1][n + 1] : 0)
            if candidate < best { best = candidate; last = j }
        }
        guard last >= 0, best.isFinite else { throw OptimizationError.noRoute }
        var result: [Int] = []
        while last >= 0 {
            result.append(last + 1)
            let next = parent[mask * n + last]
            mask ^= 1 << last
            last = next
        }
        return Array(result.reversed())
    }
}
