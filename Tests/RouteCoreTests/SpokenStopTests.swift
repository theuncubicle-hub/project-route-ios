import XCTest
import RouteCore

final class SpokenStopTests: XCTestCase {
    func testCommandsPreserveAddress() {
        XCTAssertEqual(SpokenStop.query(" Please add a stop at 12 Main St "), "12 Main St")
        XCTAssertEqual(SpokenStop.query("Find Central Library"), "Central Library")
        XCTAssertEqual(SpokenStop.query("Addison Avenue"), "Addison Avenue")
        XCTAssertEqual(SpokenStop.query("  "), "")
    }
}
