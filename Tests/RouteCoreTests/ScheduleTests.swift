import XCTest
import RouteCore

final class ScheduleTests: XCTestCase {
    private func minutes(_ value: Double) -> Double { value * 60 }

    /// The owner's trip: home, pick up two people (a couple of minutes each), at the theater by 12:45.
    func testOwnerMovieTripLeaveTime() throws {
        let legs = [12.0, 8, 15].map(minutes)
        let stays = [2.0, 2, 5].map(minutes)
        let deadline = minutes(12 * 60 + 45)
        let leave = try XCTUnwrap(Schedule.latestDeparture(legs: legs, stays: stays, windows: [nil, nil, nil], deadline: deadline))
        // 35 min of driving + 4 min at the pickups; time at the theater itself doesn't count.
        XCTAssertEqual(leave, minutes(12 * 60 + 6))
        let arrivals = Schedule.arrivals(departure: leave, legs: legs, stays: stays, windows: [nil, nil, nil])
        XCTAssertEqual(arrivals, [12 * 60 + 18, 12 * 60 + 28, 12 * 60 + 45].map(minutes))
    }

    func testWindowMovesDepartureEarlierAndWaits() throws {
        let windows: [ClosedRange<Double>?] = [50...60, nil]
        let leave = try XCTUnwrap(Schedule.latestDeparture(legs: [10, 10], stays: [5, 0], windows: windows, deadline: 200))
        XCTAssertEqual(leave, 50)
        XCTAssertEqual(Schedule.arrivals(departure: 0, legs: [10, 10], stays: [5, 0], windows: windows), [50, 65])
        XCTAssertNil(Schedule.latestDeparture(legs: [10, 10], stays: [5, 0], windows: windows, deadline: 60))
    }

    func testTimeAtStopsNeverChangesOrderWithoutWindows() throws {
        let positions = [0.0, 10, 20, 15]
        let matrix = positions.map { a in positions.map { b in Leg(seconds: abs(a - b), miles: abs(a - b)) } }
        let plain = try Plan(matrix: matrix, fixedEnd: false, objective: .time)
        let timed = try Plan(matrix: matrix, fixedEnd: false, objective: .time, dwell: [1: 5000, 2: 1, 3: 300])
        XCTAssertEqual(plain.order, timed.order)
        XCTAssertEqual(timed.estimate.seconds, plain.estimate.seconds + 5301)
        XCTAssertEqual(try Plan(matrix: matrix, fixedEnd: false, objective: .distance, dwell: [1: 5000]).estimate.seconds,
                       plain.estimate.seconds)
    }

    func testTimeAtStopCanMissALaterAppointment() throws {
        let road = Leg(seconds: 10, miles: 1)
        let matrix = Array(repeating: Array(repeating: road, count: 3), count: 3)
        // Both orders fit on drive time alone; a long stay at 1 forces 2 (due by 25) to go first.
        let plan = try Plan(matrix: matrix, fixedEnd: false, objective: .time, windows: [2: 0...25], dwell: [1: 30])
        XCTAssertEqual(plan.order, [2, 1])
        XCTAssertThrowsError(try Plan(matrix: matrix, fixedEnd: false, objective: .time, lockFirst: true,
                                      windows: [2: 0...25], dwell: [1: 30]))
    }

    /// Checks the reversed solver against every order, with stays, windows, rules and both kinds of ending.
    func testDeadlineWithWindowsMatchesBruteForce() throws {
        var seed: UInt64 = 42
        func random(_ limit: Int) -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) % UInt64(limit))
        }
        func permutations(_ items: [Int]) -> [[Int]] {
            items.count < 2 ? [items] : items.flatMap { first in permutations(items.filter { $0 != first }).map { [first] + $0 } }
        }
        var solved = 0
        for round in 0..<60 {
            let n = 4, fixedEnd = round % 2 == 0, size = n + (fixedEnd ? 2 : 1)
            let matrix = (0..<size).map { i in (0..<size).map { j in i == j ? Leg.zero : Leg(seconds: 1 + random(40), miles: 1) } }
            let dwell = Dictionary(uniqueKeysWithValues: (1...n).map { ($0, random(20)) })
            let low = 100 + random(80)
            let windows = [1: low...(low + 40)]
            let deadline = 260.0
            let rules: [Int: Set<Int>] = round % 3 == 0 ? [3: [2]] : [:]
            var best: Double?
            for order in permutations(Array(1...n)) {
                if !rules.isEmpty, order.firstIndex(of: 2)! > order.firstIndex(of: 3)! { continue }
                let path = [0] + order + (fixedEnd ? [n + 1] : [])
                let places = Array(path.dropFirst())
                if let leave = Schedule.latestDeparture(legs: zip(path, places).map { matrix[$0][$1].seconds },
                                                        stays: places.map { dwell[$0] ?? 0 },
                                                        windows: places.map { windows[$0] }, deadline: deadline) {
                    best = max(best ?? -.infinity, leave)
                }
            }
            let plan = try? Plan(matrix: matrix, fixedEnd: fixedEnd, objective: .time, windows: windows,
                                 requiredBefore: rules, dwell: dwell, deadline: deadline)
            XCTAssertEqual(plan.map { deadline - $0.estimate.seconds }, best, "round \(round)")
            if plan != nil { solved += 1 }
        }
        XCTAssertGreaterThan(solved, 20)
    }

    func testPinsHoldWhenPlanningBackward() throws {
        let road = Leg(seconds: 10, miles: 1)
        let matrix = Array(repeating: Array(repeating: road, count: 4), count: 4)
        let plan = try Plan(matrix: matrix, fixedEnd: false, objective: .time, lockFirst: true, lockLast: true,
                            windows: [2: 0...500], deadline: 600)
        XCTAssertEqual(plan.order, [1, 2, 3])
        let linked = try Plan(matrix: matrix, fixedEnd: false, objective: .time, windows: [2: 0...500],
                              directlyAfter: [1: 3], deadline: 600)
        XCTAssertEqual(linked.order[linked.order.firstIndex(of: 3)! + 1], 1)
    }
}
