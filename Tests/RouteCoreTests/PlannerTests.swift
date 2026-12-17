import XCTest
import RouteCore

final class PlannerTests: XCTestCase {
    func testComparableTotalsAndLocks() throws {
        let slow = Leg(seconds: 20, miles: 1)
        let fast = Leg(seconds: 5, miles: 3)
        let matrix: [[Leg]] = [[.zero, slow, fast, .missing], [.missing, .zero, slow, fast],
                               [.missing, fast, .zero, slow], [.missing, .missing, .missing, .zero]]
        let plan = try Plan(matrix: matrix, fixedEnd: true, objective: .time)
        XCTAssertEqual(plan.order, [2, 1])
        XCTAssertEqual(plan.original?.seconds, 60)
        XCTAssertEqual(plan.estimate.seconds, 15)
        XCTAssertEqual(plan.estimate.fuelCost(mpg: 18, dollarsPerGallon: 4), 2)
        XCTAssertNil(plan.estimate.fuelCost(mpg: 0, dollarsPerGallon: 4))
        XCTAssertEqual(try Plan(matrix: matrix, fixedEnd: true, objective: .fuel).order, [1, 2])
        for first in [true, false] {
            XCTAssertEqual(try Plan(matrix: matrix, fixedEnd: true, objective: .time,
                                    lockFirst: first, lockLast: !first).order, [1, 2])
        }
    }

    func testUnavailableBaseline() throws {
        let matrix: [[Leg]] = [[.zero, .missing, .zero], [.missing, .zero, .missing], [.missing, .zero, .zero]]
        let plan = try Plan(matrix: matrix, fixedEnd: false, objective: .time)
        XCTAssertNil(plan.original)
        XCTAssertEqual(plan.order, [2, 1])
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time, lockLast: true))
    }

    func testAppointmentForcesOrderAndIncludesWait() throws {
        let road = Leg(seconds: 3, miles: 1)
        let matrix = Array(repeating: Array(repeating: road, count: 3), count: 3)
        let plan = try Plan(matrix: matrix, fixedEnd: false, objective: .time,
                            windows: [1: 20...25, 2: 3...5])
        XCTAssertEqual(plan.order, [2, 1])
        XCTAssertEqual(plan.estimate.seconds, 20)
        XCTAssertNil(plan.original)
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time,
                                      windows: [1: 0...2]))
    }

    func testLargerRoute() throws {
        var matrix = Array(repeating: Array(repeating: Leg(seconds: 10, miles: 1), count: 19), count: 19)
        let path = [0, 1] + Array((2...16).reversed()) + [17, 18]
        for (i, j) in zip(path, path.dropFirst()) { matrix[i][j] = .zero }
        let plan = try Plan(matrix: matrix, fixedEnd: true, objective: .time, lockFirst: true, lockLast: true)
        XCTAssertTrue(plan.approximate)
        XCTAssertEqual(plan.order, Array(path.dropFirst().dropLast()))
        XCTAssertEqual(plan.estimate.seconds, 0)
    }

    /// Pick up at stop 1 (coffee) before dropping off at stop 2, even when 2 is closer.
    func testPickupBeforeDropOff() throws {
        let far = Leg(seconds: 30, miles: 3)
        let near = Leg(seconds: 5, miles: 1)
        // Start is next to 2 and 3; stop 1 is far from everything.
        let matrix: [[Leg]] = [[.zero, far, near, near],
                               [far, .zero, far, far],
                               [near, far, .zero, near],
                               [near, far, near, .zero]]
        let free = try Plan(matrix: matrix, fixedEnd: false, objective: .time)
        XCTAssertNotEqual(free.order.firstIndex(of: 1)!, 0)
        let ruled = try Plan(matrix: matrix, fixedEnd: false, objective: .time, requiredBefore: [2: [1]])
        XCTAssertLessThan(ruled.order.firstIndex(of: 1)!, ruled.order.firstIndex(of: 2)!)
        XCTAssertEqual(Set(ruled.order), [1, 2, 3])
    }

    func testConflictingRulesHaveNoRoute() {
        let road = Leg(seconds: 3, miles: 1)
        let matrix = Array(repeating: Array(repeating: road, count: 3), count: 3)
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time,
                                      requiredBefore: [1: [2], 2: [1]]))
        // Stop 1 is pinned first but must follow stop 2.
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time,
                                      lockFirst: true, requiredBefore: [1: [2]]))
    }

    func testLargeRouteRespectsRules() throws {
        var matrix = Array(repeating: Array(repeating: Leg(seconds: 10, miles: 1), count: 18), count: 18)
        for j in 1...17 { matrix[0][j] = Leg(seconds: Double(j), miles: 1) }
        let plan = try Plan(matrix: matrix, fixedEnd: false, objective: .time, requiredBefore: [1: [17]])
        XCTAssertTrue(plan.approximate)
        XCTAssertLessThan(plan.order.firstIndex(of: 17)!, plan.order.firstIndex(of: 1)!)
        XCTAssertEqual(Set(plan.order), Set(1...17))
    }
}
