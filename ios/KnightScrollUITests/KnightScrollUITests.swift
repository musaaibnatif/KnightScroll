import XCTest

final class KnightScrollUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testStartPauseResumeAndEnd() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["start-run"].tap()
        app.buttons["pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].exists)
        app.buttons["resume"].tap()
        XCTAssertTrue(app.buttons["control-jump"].exists)
        app.buttons["pause"].tap()
        app.buttons["End run"].tap()
        XCTAssertTrue(app.buttons["start-run"].exists)
    }

    func testBackgroundPausesUntilExplicitResume() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["start-run"].tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["resume"].waitForExistence(timeout: 5))
        app.buttons["resume"].tap()
        XCTAssertTrue(app.buttons["pause"].exists)
    }

    func testDefeatOffersReplayOptions() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["start-run"].tap()
        let right = app.buttons["control-right"]
        XCTAssertTrue(right.waitForExistence(timeout: 5))
        right.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 14)
        let retry = app.buttons["Retry same route"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["New route"].exists)
        retry.tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 5))
    }

    func testPlaytestSettingsAreReachable() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.switches["Join the local playtest"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["start-run"].exists)
    }
}
