import XCTest
import RouteCore

final class ReferenceTests: XCTestCase {
    func testExactPlannerAgainstAllPermutations() throws {
        for count in 1...6 {
            let indexes = Array(1...count)
            for fixed in [false, true] {
                let size = count + (fixed ? 2 : 1)
                var matrix = Array(repeating: Array(repeating: Leg.zero, count: size), count: size)
                for i in 0..<size {
                    for j in 0..<size where i != j {
                        let seconds = Double((i * 17 + j * 7 + i * j) % 13 + 1)
                        matrix[i][j] = Leg(seconds: seconds, miles: 1)
                    }
                }
                for first in [false, true] {
                    for last in [false, true] {
                        var best = Double.infinity
                        func visit(_ current: Int, _ remaining: [Int], _ elapsed: Double) {
                            if remaining.isEmpty {
                                let extra = fixed ? matrix[current][count + 1].seconds : 0
                                best = min(best, elapsed + extra)
                                return
                            }
                            for next in remaining {
                                if first && current == 0 && next != 1 { continue }
                                if last && remaining.count > 1 && next == count { continue }
                                let arrival = elapsed + matrix[current][next].seconds
                                if next == 1 && arrival > 100 { continue }
                                visit(next, remaining.filter { $0 != next }, next == 1 ? max(12, arrival) : arrival)
                            }
                        }
                        visit(0, indexes, 0)
                        let edges = RouteEdges.requests(stops: count, fixedEnd: fixed, lockFirst: first, lockLast: last) { _, _ in 0 }
                        var requested = Array(repeating: Array(repeating: Leg.missing, count: size), count: size)
                        for edge in edges { requested[edge.from][edge.to] = matrix[edge.from][edge.to] }
                        let plan = try Plan(matrix: requested, fixedEnd: fixed, objective: .time,
                                            lockFirst: first, lockLast: last, windows: [1: 12...100])
                        XCTAssertEqual(plan.estimate.seconds, best)
                        XCTAssertEqual(plan.order.sorted(), indexes)
                        if first { XCTAssertEqual(plan.order.first, 1) }
                        if last { XCTAssertEqual(plan.order.last, count) }
                    }
                }
            }
        }
    }

    func testLargeRequestBudgetAndBaseline() throws {
        let edges = RouteEdges.requests(stops: 40, fixedEnd: true, lockFirst: true, lockLast: true) { _, j in Double(41 - j) }
        XCTAssertLessThanOrEqual(edges.count, 82)
        XCTAssertEqual(Set(edges).count, edges.count)
        for i in 0...40 { XCTAssertTrue(edges.contains(.init(i, i + 1))) }
        let order = RouteEdges.nearbyOrder(stops: 40, lockFirst: true, lockLast: true) { _, j in Double(41 - j) }
        XCTAssertEqual(order.first, 1)
        XCTAssertEqual(order.last, 40)
        var matrix = Array(repeating: Array(repeating: Leg.missing, count: 42), count: 42)
        for edge in edges {
            matrix[edge.from][edge.to] = Leg(seconds: edge.to == edge.from + 1 ? 10 : 1, miles: 1)
        }
        let plan = try Plan(matrix: matrix, fixedEnd: true, objective: .time, lockFirst: true, lockLast: true, nearby: order)
        XCTAssertEqual(plan.order, order)
        XCTAssertEqual(plan.original?.seconds, 410)
    }

    func testRejectsInvalidInput() {
        for value in [-1.0, .nan] {
            let bad = Leg(seconds: value, miles: 1)
            XCTAssertThrowsError(try Plan(matrix: [[.zero, bad], [.zero, .zero]], fixedEnd: false, objective: .distance))
        }
        XCTAssertThrowsError(try Plan(matrix: [[.zero], []], fixedEnd: false, objective: .time))
        XCTAssertThrowsError(try Optimizer.order(cost: [], stopCount: 16, fixedEnd: false))
    }
}
