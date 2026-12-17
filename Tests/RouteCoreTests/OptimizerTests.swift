import XCTest
@testable import RouteCore

final class OptimizerTests: XCTestCase {
    func testAvoidsBacktracking() throws {
        let matrix: [[Double]] = [[0,9,2],[9,0,3],[2,3,0]]
        XCTAssertEqual(try Optimizer.order(cost: matrix, stopCount: 2, fixedEnd: false), [2,1])
    }
    func testEndChangesOrder() throws {
        let matrix: [[Double]] = [[0,1,2,9],[1,0,1,1],[2,1,0,10],[9,1,10,0]]
        XCTAssertEqual(try Optimizer.order(cost: matrix, stopCount: 2, fixedEnd: true), [2,1])
    }
    func testUnreachable() {
        XCTAssertThrowsError(try Optimizer.order(cost: [[0,.infinity],[1,0]], stopCount: 1, fixedEnd: false))
    }
    func testEmpty() throws {
        XCTAssertEqual(try Optimizer.order(cost: [[0]], stopCount: 0, fixedEnd: false), [])
    }
}
