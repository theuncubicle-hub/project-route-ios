import XCTest

/// Calendar events on Plan, roads to avoid, and leave alerts that really arrive.
final class BeforeDriveTests: XCTestCase {
    private func open(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoScreen", screen]
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testCalendarEventStartsATrip() {
        let app = open("calendar")
        let add = app.buttons["Add Holiday concert"]
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        add.tap()
        XCTAssertTrue(app.staticTexts["Your trip"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Movie Theater, Final stop"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Arrive by' AND label CONTAINS '12:45'")).firstMatch.exists)
    }

    /// Needs Apple Maps. The sample trip drives Interstate 25, so avoiding highways must cost time.
    func testAvoidingHighwaysChangesTheRoute() throws {
        let app = open("avoid")
        guard app.staticTexts["Roads to avoid"].waitForExistence(timeout: 90) else { throw XCTSkip("No drive times from Apple Maps") }
        let highways = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Highways'")).firstMatch
        XCTAssertTrue(highways.waitForExistence(timeout: 10))
        let known = NSPredicate(format: "label CONTAINS 'Would add about'")
        expectation(for: known, evaluatedWith: highways)
        waitForExpectations(timeout: 60)
        snap("avoid")
        highways.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(highways.value as? String, "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Roads to avoid, Highways"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["Start navigation"].waitForExistence(timeout: 60))
        snap("avoided")
    }

    /// Needs Apple Maps. Turns the alert on, leaves the app, waits for the real notification and opens it.
    func testLeaveAlertArrivesAndOpensTheTrip() throws {
        let app = open("alert")
        guard app.buttons["Start navigation"].waitForExistence(timeout: 90) else { throw XCTSkip("No drive times from Apple Maps") }
        let alert = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Tell me when to leave'")).firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = board.buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: alert)
        waitForExpectations(timeout: 10)
        snap("alert-on")
        XCUIDevice.shared.press(.home)
        let banner = board.otherElements.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Time to leave'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 180))
        snap("alert-banner")
        banner.tap()
        XCTAssertTrue(app.staticTexts["Leave now"].waitForExistence(timeout: 90) || app.buttons["Start navigation"].waitForExistence(timeout: 30))
        snap("alert-opened")
    }
}
