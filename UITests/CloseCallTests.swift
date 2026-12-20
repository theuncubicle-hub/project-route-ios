import XCTest

/// A chain with locations that suit the trip about equally: TidyRoute asks, and the choice can be switched.
final class CloseCallTests: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Needs Apple Maps: the locations and drive times are real.
    func testAsksWhichOneThenSwitches() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoScreen", "close"]
        app.launch()
        let start = app.buttons["Start navigation"]
        let question = app.staticTexts["Which Starbucks?"]
        guard question.waitForExistence(timeout: 120) || start.exists else { throw XCTSkip("No drive times from Apple Maps") }
        snap("close-question")
        XCTAssertTrue(question.exists, "no question was asked")
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop ' AND label CONTAINS 'from your start'"))
        XCTAssertGreaterThanOrEqual(options.count, 2)
        options.firstMatch.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10))
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Switch to the Starbucks'")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 120))
        XCTAssertFalse(question.exists, "answered questions stay answered")
        app.swipeUp()
        snap("close-chosen")
        // The button then offers the way back, so its label changes.
        let before = app.buttons[other.label]
        before.tap()
        XCTAssertTrue(before.waitForNonExistence(timeout: 60))
        XCTAssertTrue(other.waitForExistence(timeout: 120))
        XCTAssertFalse(question.exists)
        snap("close-switched")
    }
}
