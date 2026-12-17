import Foundation

public struct Leg {
    public let seconds: Double
    public let miles: Double

    public init(seconds: Double, miles: Double) {
        self.seconds = seconds
        self.miles = miles
    }

    public static let zero = Leg(seconds: 0, miles: 0)
    public static let missing = Leg(seconds: .infinity, miles: .infinity)

    public func fuelCost(mpg: Double, dollarsPerGallon: Double) -> Double? {
        guard mpg.isFinite, mpg > 0, dollarsPerGallon.isFinite, dollarsPerGallon > 0 else { return nil }
        return miles / mpg * dollarsPerGallon
    }
}

public struct Plan {
    public enum Objective: String, CaseIterable {
        case time = "Time", distance = "Distance", fuel = "Fuel cost"
    }

    public let order: [Int]
    public let original: Leg?
    public let estimate: Leg
    public let approximate: Bool

    /// Input order defines the baseline and any locked endpoints.
    public init(matrix: [[Leg]], fixedEnd: Bool, objective: Objective,
                lockFirst: Bool = false, lockLast: Bool = false,
                windows: [Int: ClosedRange<Double>] = [:], nearby: [Int]? = nil) throws {
        let n = matrix.count - (fixedEnd ? 2 : 1)
        guard n > 0, matrix.allSatisfy({ row in
            row.count == matrix.count && row.allSatisfy { $0.seconds >= 0 && $0.miles >= 0 }
        }) else { throw OptimizationError.invalidMatrix }

        guard windows.isEmpty || (objective == .time && n <= 15) else {
            throw OptimizationError.invalidMatrix
        }
        // A constant vehicle efficiency and price make fuel proportional to distance.
        var costs = matrix.map { row in row.map { leg -> Double in
            guard leg.seconds.isFinite, leg.miles.isFinite else { return .infinity }
            return objective == .time ? leg.seconds : leg.miles
        }}
        let input = Array(1...n)
        if lockFirst {
            for j in input where j != 1 { costs[0][j] = .infinity }
        }
        if lockLast {
            for j in input { costs[n][j] = .infinity }
        }

        func total(_ stops: [Int]) -> Leg? {
            let path = [0] + stops + (fixedEnd ? [n + 1] : [])
            var sum = Leg.zero
            for (i, j) in zip(path, path.dropFirst()) {
                let leg = matrix[i][j]
                var arrival = sum.seconds + leg.seconds
                if let window = windows[j] {
                    guard arrival <= window.upperBound else { return nil }
                    arrival = max(arrival, window.lowerBound)
                }
                sum = Leg(seconds: arrival, miles: sum.miles + leg.miles)
            }
            return sum.seconds.isFinite && sum.miles.isFinite ? sum : nil
        }

        original = total(input)
        approximate = n > 15
        if n <= 15 {
            order = try Optimizer.order(cost: costs, stopCount: n, fixedEnd: fixedEnd, windows: windows)
        } else {
            // Nearest neighbor with a reserved last stop and input-order fallback.
            var pool = lockLast ? Array(input.dropLast()) : input
            var path = [0]
            while let from = path.last, let index = pool.indices.min(by: {
                costs[from][pool[$0]] < costs[from][pool[$1]]
            }) {
                path.append(pool.remove(at: index))
            }
            if lockLast { path.append(n) }
            let candidate = Array(path.dropFirst())
            func score(_ value: Leg?) -> Double {
                guard let value else { return .infinity }
                return objective == .time ? value.seconds : value.miles
            }
            var best = score(total(candidate)) < score(original) ? candidate : input
            if let nearby, nearby.sorted() == input,
               !lockFirst || nearby.first == 1, !lockLast || nearby.last == n,
               score(total(nearby)) < score(total(best)) {
                best = nearby
            }
            order = best
        }
        guard let result = total(order) else { throw OptimizationError.noRoute }
        estimate = result
    }
}
