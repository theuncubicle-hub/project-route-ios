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
}
