import CoreLocation
import XCTest

/// Drives the sample trip along Apple Maps' real roads with a simulated car, faster than life.
final class DriveTests: XCTestCase {
    private func open(_ arguments: [String] = []) throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoScreen", "route", "-demoDrive", "YES"] + arguments
        app.launch()
        guard app.buttons["Start navigation"].waitForExistence(timeout: 120) else { throw XCTSkip("No drive times from Apple Maps") }
        return app
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func turnCard(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'In ' AND (label CONTAINS 'turn' OR label CONTAINS 'onto' OR label CONTAINS 'arrive')")).firstMatch
    }

    /// Safety page first, then the whole trip: turns, an automatic arrival, the next stop, and the end.
    func testDrivesTheWholeTrip() throws {
        let app = try open(["-driveTerms", "none"])
        app.buttons["Start navigation"].tap()
        XCTAssertTrue(app.staticTexts["Before you drive"].waitForExistence(timeout: 10))
        let start = app.buttons["Start driving"]
        XCTAssertFalse(start.isEnabled, "the terms must be accepted first")
        snap("drive-safety")
        app.descendants(matching: .any)["I understand and accept the terms"].firstMatch.tap()
        XCTAssertTrue(start.isEnabled)
        start.tap()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        sleep(4)
        snap("drive-turn")
        XCTAssertTrue(app.staticTexts["You're at Museum"].waitForExistence(timeout: 180), "arrives by itself")
        sleep(3)
        snap("drive-at-stop")
        app.buttons["5 more min"].tap()
        app.buttons["Go to Library"].tap()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        app.buttons["See the whole route"].tap()
        sleep(3)
        snap("drive-whole")
        app.buttons["Follow my car"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        snap("drive-sideways")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        app.buttons["I'm here"].tap()
        XCTAssertTrue(app.staticTexts["You're at Library"].waitForExistence(timeout: 10))
        app.buttons["Go to Movie Theater"].tap()
        XCTAssertTrue(app.staticTexts["You've arrived"].waitForExistence(timeout: 300))
        snap("drive-finished")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Start navigation"].waitForExistence(timeout: 10))
    }

    /// No simulated car: the iPhone's own location, permission question included.
    func testRealLocationGivesDirections() throws {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 38.8339, longitude: -104.8214))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-demoScreen", "route", "-driveTerms", "2026-12-20"]
        app.launch()
        guard app.buttons["Start navigation"].waitForExistence(timeout: 120) else { throw XCTSkip("No drive times from Apple Maps") }
        app.buttons["Start navigation"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 15) {
            snap("drive-permission")
            allow.tap()
        }
        for step in 0..<6 {
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 38.8339 + Double(step) * 0.0003, longitude: -104.8216))
            sleep(1)
        }
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        // Another app in front, then back: the drive is still on.
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 30))
        snap("drive-real-location")
    }

    func testWrongTurnFindsANewWay() throws {
        let app = try open(["-driveTerms", "2026-12-20", "-demoWrongTurn", "YES", "-demoPace", "25"])
        app.buttons["Start navigation"].tap()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Finding a new way'")).firstMatch.waitForExistence(timeout: 120)
            || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Finding a new way'")).firstMatch.exists)
        snap("drive-rerouting")
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        snap("drive-rerouted")
    }

    func testStopsCanBeSkippedAndTheDriveEnded() throws {
        let app = try open(["-driveTerms", "2026-12-20", "-demoPace", "10"])
        app.buttons["Start navigation"].tap()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        app.buttons["All stops"].tap()
        XCTAssertTrue(app.staticTexts["Stops left"].waitForExistence(timeout: 10))
        snap("drive-stops")
        app.buttons["Skip Museum"].tap()
        XCTAssertTrue(app.buttons["Skip Museum"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Skip Movie Theater"].exists, "the final stop stays")
        app.buttons["Back to driving"].tap()
        XCTAssertTrue(turnCard(app).waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Library'")).firstMatch.waitForExistence(timeout: 10)
            || app.otherElements.matching(NSPredicate(format: "label BEGINSWITH 'Library'")).firstMatch.exists)
        app.buttons["End drive"].tap()
        let sure = app.buttons.matching(NSPredicate(format: "label == 'End drive'")).allElementsBoundByIndex.last
        sure?.tap()
        XCTAssertTrue(app.buttons["Start navigation"].waitForExistence(timeout: 10))
    }

    func testPickingACar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoScreen", "settings"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your car'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        app.buttons["Pickup"].tap()
        app.buttons["Blue"].tap()
        snap("drive-cars")
        app.buttons["Use blue pickup"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Blue pickup'")).firstMatch.waitForExistence(timeout: 10))
    }
}
