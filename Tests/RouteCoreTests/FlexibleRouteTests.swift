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
        let outcome = try await FlexibleRoute.solve(trip, objective: .time, straightMiles: { abs(positions[$0] - positions[$1]) },
                                                    fetch: { edges in
            asked += edges.count
            return Dictionary(uniqueKeysWithValues: edges.map { ($0, real[$0.from][$0.to]) })
        })
        let result = outcome.result
        XCTAssertEqual(result.choice[0], 1)
        let coffee = try XCTUnwrap(result.plan.order.firstIndex(of: 1))
        XCTAssertEqual(result.plan.order[coffee + 1], 2)
        XCTAssertEqual(result.plan.estimate.miles, 60)
        XCTAssertLessThan(asked, 7 * 6, "should not look up every pair of places")
        XCTAssertEqual(result.lookups, asked)
    }

    /// The owner's UPS case: a store on a fast road looks farther as the crow flies but is quicker to reach.
    /// It must not be ruled out by a guess.
    func testFastRoadLocationIsNotSkipped() async throws {
        // 0 start, UPS candidates 1 (beside a fast road), 2 (slow side streets), 3 school (end).
        let positions: [Double] = [0, 6, 5, 10]
        func leg(_ i: Int, _ j: Int) -> Leg {
            let miles = abs(positions[i] - positions[j])
            let fast = i == 1 || j == 1
            return Leg(seconds: miles * (fast ? 52 : 150), miles: miles * 1.2)
        }
        let trip = FlexibleTrip(candidates: [[2, 1]], nodeCount: 4, fixedEnd: true)
        let outcome = try await FlexibleRoute.solve(trip, objective: .time, straightMiles: { abs(positions[$0] - positions[$1]) },
                                                    fetch: { edges in
            Dictionary(uniqueKeysWithValues: edges.map { ($0, leg($0.from, $0.to)) })
        })
        XCTAssertEqual(outcome.result.choice, [1])
    }

    func testShortlistKeepsLocationsOnTheWay() {
        // 0 start, 1...8 UPS stores spread out, 9 school, 10 home. The school is at 10; stores near the path win.
        let positions: [Double] = [0, -30, -20, 4, 6, 40, 50, 60, 70, 10, 0]
        let trip = FlexibleTrip(candidates: [Array(1...8), [9]], nodeCount: 11, fixedEnd: true)
        let short = FlexibleRoute.shortlist(trip, objective: .time, keep: 2,
                                            straightMiles: { abs(positions[$0] - positions[$1]) })
        XCTAssertEqual(Set(short.candidates[0]), [3, 4])
        XCTAssertEqual(short.candidates[1], [9])
    }

    /// Apple Maps busy for some legs: the route is still built, and the estimated legs are counted.
    func testBusyRoadServiceStillPlans() async throws {
        let positions: [Double] = [0, 5, 10, 12]
        let real = line(positions)
        let trip = FlexibleTrip(candidates: [[1], [2]], nodeCount: 4, fixedEnd: true)
        let outcome = try await FlexibleRoute.solve(trip, objective: .time, straightMiles: { abs(positions[$0] - positions[$1]) },
                                                    fetch: { edges in
            Dictionary(uniqueKeysWithValues: edges.filter { $0.to != 3 }.map { ($0, real[$0.from][$0.to]) })
        })
        XCTAssertEqual(outcome.result.plan.order, [1, 2])
        XCTAssertEqual(outcome.estimatedLegs, 1)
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
