import XCTest

final class KnightScrollUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testStartPauseResumeAndEnd() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-supplies"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Endless March"].exists)
        attachScreenshot("Endless March — title", app: app)
        app.buttons["start-run"].tap()
        let hud = app.descendants(matching: .any)
        XCTAssertTrue(hud["hud-buff-speed"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(hud["hud-vitality"].firstMatch.value as? String, "55 / 100")
        attachScreenshot("Endless March — vitality and Speed", app: app)
        app.buttons["pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].exists)
        attachScreenshot("Endless March — paused", app: app)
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

    func testHeldMovementAdvancesMarch() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-font"]
        app.launch()
        app.buttons["start-run"].tap()
        let right = app.buttons["control-right"]
        XCTAssertTrue(right.waitForExistence(timeout: 5))
        attachScreenshot("Endless March — opening", app: app)
        let hud = app.descendants(matching: .any)
        let march = hud["hud-march"].firstMatch
        let initialValue = march.value as? String
        XCTAssertNotNil(initialValue)
        XCTAssertTrue(hud["hud-valor"].firstMatch.exists)
        XCTAssertEqual(hud["hud-vitality"].firstMatch.value as? String, "100 / 100")
        XCTAssertEqual(app.buttons["pause"].value as? String, "BrokenConsole-Bold",
                       "The bundled display font should resolve by its PostScript name")
        right.press(forDuration: 0.8)
        XCTAssertNotEqual(march.value as? String, initialValue)
        attachScreenshot("Endless March — first duel", app: app)
        app.buttons["control-strike"].press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["pause"].exists)
    }

    func testHeldStrikeEarnsValorThroughTheTouchControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-combat"]
        app.launch()
        app.buttons["start-run"].tap()
        let strike = app.buttons["control-strike"]
        XCTAssertTrue(strike.waitForExistence(timeout: 5))
        strike.press(forDuration: 4)
        let score = app.descendants(matching: .any)["hud-valor"].firstMatch
        let valor = Int(score.value as? String ?? "") ?? 0
        XCTAssertTrue((15...24).contains(valor), "Defeating the opening guard should earn Valor")
        app.buttons["pause"].tap()
        app.buttons["End run"].tap()
        XCTAssertTrue(app.buttons["start-run"].exists)
    }

    func testDefeatOffersInstantRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-duel"]
        app.launch()
        app.buttons["start-run"].tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
        let retry = app.buttons["Retry same route"]
        XCTAssertTrue(retry.waitForExistence(timeout: 24), app.debugDescription)
        XCTAssertTrue(retry.isHittable, "Retry must be visible without scrolling")
        XCTAssertTrue(app.buttons["New route"].exists)
        attachScreenshot("Endless March — result", app: app)
        retry.tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
    }

    private func attachScreenshot(_ name: String, app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height, "The game should occupy a landscape window")
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testPlaytestSettingsAreReachable() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Local playtest"].exists || app.buttons["Join playtest"].exists || app.buttons["Export playtest report"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["start-run"].exists)
    }
}
