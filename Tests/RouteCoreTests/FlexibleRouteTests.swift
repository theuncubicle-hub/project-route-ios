import XCTest
import RouteCore

/// Places on a straight road; a leg costs the distance between them.
private func line(_ positions: [Double]) -> [[Leg]] {
    positions.map { a in positions.map { b in Leg(seconds: abs(a - b) * 60, miles: abs(a - b)) } }
}

final class FlexibleRouteTests: XCTestCase {
    func testBackToBackKeepsPairTogether() throws {
        // Start 0, pickup 10, drop-off 20, other errand 15, open end.
        let matrix = line([0, 10, 20, 15])
        XCTAssertEqual(try Plan(matrix: matrix, fixedEnd: false, objective: .time).order, [1, 3, 2])
        let linked = try Plan(matrix: matrix, fixedEnd: false, objective: .time, directlyAfter: [2: 1])
        XCTAssertEqual(linked.order, [1, 2, 3])
    }

    func testBackToBackConflictsWithPinHasNoRoute() {
        let matrix = line([0, 10, 20, 15])
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time,
                                      lockFirst: true, directlyAfter: [1: 3]))
    }

    func testBackToBackOnLargeRoute() throws {
        let positions = [0.0] + (1...17).map(Double.init)
        let plan = try Plan(matrix: line(positions), fixedEnd: false, objective: .distance,
                            directlyAfter: [17: 1])
        let first = try XCTUnwrap(plan.order.firstIndex(of: 1))
        XCTAssertEqual(plan.order[first + 1], 17)
        XCTAssertEqual(plan.order.sorted(), Array(1...17))
    }

    /// The owner's case: a Starbucks right by the start and one across town; coffee goes straight to the school.
    func testPicksStarbucksOnTheWay() async throws {
        // Nodes: 0 start, 1 near Starbucks, 2 far Starbucks, 3 school, 4 Hobby Lobby, 5 UPS, 6 home (end).
        let positions: [Double] = [0, 1, -40, 10, 20, 30, 0]
        let real = line(positions)
        let trip = FlexibleTrip(candidates: [[2, 1], [3], [4], [5]], nodeCount: 7, fixedEnd: true,
                                directlyAfter: [2: 1])
        var asked = 0
        let result = try await FlexibleRoute.solve(trip, objective: .time, estimate: { i, j in
            Leg(seconds: real[i][j].seconds * 0.8, miles: real[i][j].miles * 0.8)
        }, fetch: { edges in
            asked += edges.count
            return Dictionary(uniqueKeysWithValues: edges.map { ($0, real[$0.from][$0.to]) })
        })
        XCTAssertEqual(result.choice[0], 1)
        let coffee = try XCTUnwrap(result.plan.order.firstIndex(of: 1))
        XCTAssertEqual(result.plan.order[coffee + 1], 2)
        XCTAssertEqual(result.plan.estimate.miles, 60)
        XCTAssertLessThan(asked, 7 * 6, "should not look up every pair of places")
        XCTAssertEqual(result.lookups, asked)
    }

    func testCombinationsStayWithinBudget() {
        let many = Array(repeating: Array(0..<10), count: 12)
        let combos = FlexibleRoute.combinations(many)
        XCTAssertGreaterThan(combos.count, 0)
        XCTAssertLessThanOrEqual(combos.count, 33)
        XCTAssertEqual(FlexibleRoute.combinations([[1, 2], [3], [4, 5]]).count, 4)
        XCTAssertTrue(FlexibleRoute.combinations([[1], []]).isEmpty)
    }
}
