import XCTest
import RouteCore

/// The user's own order is sent as "each stop straight after the one above it".
final class OwnOrderTests: XCTestCase {
    private func line(_ count: Int) -> [[Leg]] {
        // Places on a line, entered in a zigzag so the fastest order is never the entered one.
        let spots = [0.0] + (1...count).map { $0 % 2 == 0 ? Double($0) : Double(count * 2 - $0) }
        return spots.map { a in spots.map { b in Leg(seconds: abs(a - b) * 60, miles: abs(a - b)) } }
    }

    private func chain(_ count: Int) -> [Int: Int] { Dictionary(uniqueKeysWithValues: (2...count).map { ($0, $0 - 1) }) }

    func testOrderIsKeptForSmallAndLargeTrips() throws {
        for count in [4, 15, 18] {
            let plan = try Plan(matrix: line(count), fixedEnd: false, objective: .time, directlyAfter: chain(count))
            XCTAssertEqual(plan.order, Array(1...count))
        }
        XCTAssertNotEqual(try Plan(matrix: line(4), fixedEnd: false, objective: .time).order, [1, 2, 3, 4])
    }

    func testOrderIsKeptWithSetTimesAndDeadline() throws {
        let plan = try Plan(matrix: line(4), fixedEnd: false, objective: .time, windows: [2: 0...36000],
                            directlyAfter: chain(4), dwell: [1: 300, 2: 300], deadline: 40000)
        XCTAssertEqual(plan.order, [1, 2, 3, 4])
    }
}
