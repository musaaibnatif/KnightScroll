import UIKit
import XCTest

/// Test inventory is available only to this separate simulator app.
final class GoogleDemoSmokeTests: XCTestCase {
    func testLoadAndPresentGooglesSampleRewardedAd() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-classic"]
        app.launch()
        XCTAssertTrue(app.buttons["start-run"].waitForExistence(timeout: 6))
        let offer = app.buttons["reward-supplies"]
        guard offer.waitForExistence(timeout: 40) else {
            throw XCTSkip("Google test inventory or consent clearance unavailable on this runner.")
        }
        offer.tap()
        // The game starts only after dismissal and reward. During presentation,
        // the native ad controller covers the title and hosts the Google creative.
        let creative = app.webViews.firstMatch
        XCTAssertTrue(creative.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertFalse(app.buttons["start-run"].isHittable)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "Google sample rewarded ad"
        image.lifetime = .keepAlways
        add(image)
        app.terminate()
    }
}
