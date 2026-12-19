import XCTest

/// Taps and drags on the real screens, with the sample trips in `DemoTrip`.
final class OrderTests: XCTestCase {
    private func open(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoScreen", screen]
        app.launch()
        return app
    }

    private func handle(_ name: String, _ app: XCUIApplication) -> XCUIElement { app.buttons["Move \(name)"] }

    private func drag(_ from: String, below to: String, _ app: XCUIApplication) {
        let start = handle(from, app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = handle(to, app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.2))
        start.press(forDuration: 0.4, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    private func names(_ app: XCUIApplication) -> [String] {
        ["Library", "Museum", "Movie Theater"].sorted { handle($0, app).frame.minY < handle($1, app).frame.minY }
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testDraggingSetsMyOrderAndFinalStop() {
        let app = open("plan")
        XCTAssertTrue(handle("Library", app).waitForExistence(timeout: 30))
        XCTAssertEqual(names(app), ["Library", "Museum", "Movie Theater"])
        drag("Library", below: "Movie Theater", app)
        XCTAssertEqual(names(app), ["Museum", "Movie Theater", "Library"])
        XCTAssertTrue(app.buttons["My order"].isSelected)
        XCTAssertTrue(app.buttons["Library, Final stop"].exists)
        drag("Library", below: "Museum", app)
        XCTAssertEqual(names(app), ["Museum", "Library", "Movie Theater"])
    }

    func testPageStillScrollsAndButtonsStillWork() {
        let app = open("plan")
        XCTAssertTrue(handle("Library", app).waitForExistence(timeout: 30))
        app.swipeUp()
        app.swipeDown()
        XCTAssertEqual(names(app), ["Library", "Museum", "Movie Theater"])
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Library'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["How long will you be here?"].waitForExistence(timeout: 5))
    }

    func testChoosingTheFinalStop() {
        let app = open("end")
        XCTAssertTrue(app.staticTexts["At one of your stops"].waitForExistence(timeout: 30))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Museum'")).element(boundBy: app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Museum'")).count - 1).tap()
        XCTAssertTrue(app.buttons["Museum, Final stop"].waitForExistence(timeout: 5))
        XCTAssertEqual(names(app), ["Library", "Movie Theater", "Museum"])
        XCTAssertTrue(app.buttons["Best order"].isSelected)
    }

    /// Needs Apple Maps, so it's skipped when the simulator can't reach it.
    func testDraggingOnTheRoute() throws {
        let app = open("route")
        guard app.buttons["Start navigation"].waitForExistence(timeout: 90) else { throw XCTSkip("No drive times from Apple Maps") }
        app.swipeUp()
        let before = names(app)
        XCTAssertEqual(before.last, "Movie Theater")
        snap(app, "route-before")
        drag(before[0], below: before[2], app)
        XCTAssertTrue(app.staticTexts["This is your order."].waitForExistence(timeout: 60))
        XCTAssertEqual(names(app), [before[1], before[2], before[0]])
        snap(app, "route-after")
        app.buttons["Use best order"].tap()
        XCTAssertTrue(app.staticTexts["This is your order."].waitForNonExistence(timeout: 60))
    }
}
