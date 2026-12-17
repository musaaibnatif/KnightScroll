import XCTest
import UIKit

/// Launch the same executable and saved preferences as Run in Xcode. A UI
/// interaction guards against a rendered title whose main thread is blocked.
final class AppLaunchTests: XCTestCase {
    func testNormalTitleAcceptsInputAfterLaunchAndRelaunch() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        for attempt in 1...2 {
            let start = Date()
            app.launch()
            let action = app.buttons.matching(
                NSPredicate(format: "identifier == 'play' OR identifier == 'start-run'")
            ).firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 6))
            XCTAssertTrue(action.isHittable)
            let elapsed = Date().timeIntervalSince(start)
            print("KnightScroll launch \(attempt) to hittable title including XCTest overhead \(elapsed) s")
            let settings = app.buttons.matching(
                NSPredicate(format: "identifier == 'settings' OR label == 'Settings'")
            ).firstMatch
            settings.tap()
            let done = app.buttons.matching(
                NSPredicate(format: "identifier == 'settings-done' OR label == 'Done'")
            ).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 4))
            done.tap()
            XCTAssertTrue(action.waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["reward-supplies"].exists)
            app.terminate()
        }
    }
}

final class KnightScrollUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testSimpleFirstRun() throws {
        let app = launch(["-ui-test-stage"], simple: true)
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        try checkStage(attachScreenshot("First visit — Play", app: app), title: true)
        app.buttons["play"].tap()

        let hud = app.descendants(matching: .any)
        let march = hud["hud-march"].firstMatch
        let hit = app.buttons["control-hit"]
        let jump = app.buttons["control-jump"]
        XCTAssertTrue(hit.waitForExistence(timeout: 4))
        XCTAssertTrue(jump.isHittable)
        XCTAssertTrue(hit.isHittable)
        XCTAssertFalse(app.buttons["control-right"].exists)
        XCTAssertFalse(app.buttons["control-left"].exists)
        XCTAssertFalse(hud["hud-valor"].firstMatch.exists)
        XCTAssertFalse(hud["route-progress"].firstMatch.exists)
        for action in [hit, jump] {
            XCTAssertGreaterThanOrEqual(min(action.frame.width, action.frame.height), 44)
        }
        XCTAssertLessThan(jump.frame.maxX, hit.frame.minX)

        // The lesson waits for input at both encounters. A single tap should
        // release each stop, with no held direction or simultaneous touches.
        waitForMeters(march, in: 5...9)
        XCTAssertEqual(hud["hud-vitality"].firstMatch.value as? String, "100 / 100")
        attachScreenshot("First visit — safe duel", app: app)
        hit.tap()
        waitForMeters(march, in: 15...18)
        attachScreenshot("First visit — jump the cart", app: app)
        app.buttons["pause"].tap()
        app.buttons["resume"].tap()
        jump.tap()
        waitForMeters(march, in: 25...80)
        app.buttons["pause"].tap()
        app.buttons["home"].tap()
        XCTAssertTrue(app.buttons["kingdom"].waitForExistence(timeout: 4))
        app.buttons["kingdom"].tap()
        XCTAssertTrue(app.buttons["build-bridge"].waitForExistence(timeout: 4),
                      "Rescuing the crew should bank both supplies even before a fire.")
    }

    func testSimpleWatchfire() {
        let app = launch(["-ui-test-watchfire"], simple: true)
        app.buttons["play"].tap()
        let health = app.descendants(matching: .any)["hud-vitality"].firstMatch
        XCTAssertTrue(health.waitForExistence(timeout: 4))
        let healed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "97 / 100"),
                                               object: health)
        wait(for: [healed], timeout: 5)
        XCTAssertFalse(app.buttons["fire-heal"].exists)
        XCTAssertTrue(app.buttons["control-hit"].isHittable)
        attachScreenshot("First fire — automatic recovery", app: app)
    }

    func testJumpTrailAwardsAndTownProgress() {
        // This fixture holds just before takeoff and after the third star.
        // One real Jump tap drives movement and collection between the two.
        let app = launch(["-ui-test-stars"], simple: true)
        let hud = app.descendants(matching: .any)
        XCTAssertTrue(hud["best-distance"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["play"].tap()
        let stars = hud["hud-stars"].firstMatch
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        XCTAssertEqual(stars.value as? String, "0")
        XCTAssertFalse(stars.frame.intersects(hud["hud-march"].firstMatch.frame))
        XCTAssertEqual(hud["hud-vitality"].firstMatch.value as? String, "80 / 100")
        attachScreenshot("Star trail and previous record", app: app)
        app.buttons["control-jump"].tap()
        XCTAssertTrue(hud["hud-buff-damage"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(stars.value as? String, "3")
        XCTAssertEqual(hud["hud-vitality"].firstMatch.value as? String, "86 / 100")
        attachScreenshot("Three stars with Damage", app: app)
        app.buttons["pause"].tap()
        app.buttons["home"].tap()
        app.buttons["kingdom"].tap()
        app.buttons["town-looks"].tap()
        let seal = hud["seal-progress"].firstMatch
        XCTAssertTrue(seal.waitForExistence(timeout: 5))
        XCTAssertTrue(seal.label.contains("3 of 18 stars"))
        attachScreenshot("Looks — two routes to a seal", app: app)
    }

    func testHeldHitSurvivesAutomaticWatchfire() {
        // The fixture waits one step before the fire until the first touch.
        // Only a new swing *after* recovery can set the probe. The first hit
        // and the button's highlighted state are insufficient evidence.
        let app = launch(["-ui-test-watchfire", "-ui-test-hold"], simple: true)
        app.buttons["play"].tap()
        let hit = app.buttons["control-hit"]
        XCTAssertTrue(hit.waitForExistence(timeout: 4))
        hit.press(forDuration: 2.5)
        XCTAssertEqual(app.buttons["pause"].value as? String, "Repeated",
                       "Repeated swings must continue across the fire without a new touch.")
        XCTAssertFalse(app.buttons["fire-heal"].exists)
        XCTAssertFalse(hit.isSelected)
    }

    func testHeldHitDoesNotSilenceJumpLesson() {
        let app = launch(simple: true)
        app.buttons["play"].tap()
        let march = app.descendants(matching: .any)["hud-march"].firstMatch
        let hit = app.buttons["control-hit"]
        let jump = app.buttons["control-jump"]
        XCTAssertTrue(hit.waitForExistence(timeout: 4))
        waitForMeters(march, in: 5...9)
        hit.tap()
        waitForMeters(march, in: 15...18)
        // The prompt should appear after three seconds at the cart even
        // when the player keeps holding the wrong button.
        hit.press(forDuration: 5)
        XCTAssertEqual(jump.value as? String, "Tap to jump")
        XCTAssertFalse(jump.isSelected, "A demonstration is not a physical press.")
        XCTAssertEqual(app.descendants(matching: .any)["hud-vitality"].firstMatch.value as? String, "100 / 100")
    }

    func testRunnerBuffAndSettings() {
        let app = launch(["-ui-test-supplies"], simple: true)
        app.buttons["settings"].tap()
        let done = app.buttons["settings-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        XCTAssertTrue(done.isHittable)
        let highRefresh = app.switches["game-high-refresh"].firstMatch
        if highRefresh.exists {
            XCTAssertEqual(highRefresh.value as? String, "0", "A fresh install starts at 60 FPS")
            highRefresh.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(highRefresh.value as? String, "1")
        }
        attachScreenshot("Settings — Auto-run", app: app)
        done.tap()
        app.buttons["play"].tap()
        let hud = app.descendants(matching: .any)
        let speed = hud["hud-buff-speed"].firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 4))
        XCTAssertEqual(speed.label, "Speed")
        XCTAssertFalse(speed.frame.intersects(hud["hud-march"].firstMatch.frame))
        XCTAssertFalse(speed.frame.intersects(app.buttons["pause"].frame))
        attachScreenshot("Auto-run — active Speed", app: app)
    }

    func testSimpleResultsAndBuilding() throws {
        // A ready ad fixture makes an accidental offer immediately observable
        // without contacting the network.
        let app = launch(["-ui-test-result", "-ui-test-reward-success", "-ui-test-stage"],
                         simple: true, disableAds: false)
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["reward-supplies"].exists)
        app.buttons["play"].tap()
        let again = app.buttons["again"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        XCTAssertTrue(again.isHittable)
        XCTAssertFalse(app.buttons["new-march"].exists)
        XCTAssertFalse(app.buttons["reward-revive"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["result-supplies"].firstMatch.label, "Earned 2 supplies")
        XCTAssertFalse(app.descendants(matching: .any)["result-seals"].firstMatch.exists)
        try checkStage(attachScreenshot("Homecoming — Again", app: app))
        app.buttons["kingdom"].tap()
        let build = app.buttons["build-bridge"]
        XCTAssertTrue(build.waitForExistence(timeout: 4))
        XCTAssertTrue(build.isHittable)
        attachScreenshot("Homecoming — two supplies", app: app)
        build.tap()
        XCTAssertFalse(build.exists)
        attachScreenshot("Homecoming — bridge restored", app: app)
        app.buttons["kingdom-back"].tap()
        again.tap()
        let bridge = app.buttons["crossing-bridge"]
        XCTAssertTrue(bridge.waitForExistence(timeout: 10), "Again must use the newly repaired bridge.")
        XCTAssertFalse(app.buttons["crossing-ferry"].exists)
        XCTAssertTrue(app.buttons["crossing-street"].isHittable)
        bridge.tap()
        XCTAssertTrue(app.buttons["control-jump"].waitForExistence(timeout: 4))
    }

    func testResultKeepsBothEarningsAfterSpendingInTown() {
        let app = launch(["-ui-test-result", "-ui-test-receipt"], simple: true)
        let elements = app.descendants(matching: .any)
        func checkReceipt() {
            XCTAssertTrue(app.buttons["again"].waitForExistence(timeout: 5))
            XCTAssertEqual(elements["result-supplies"].firstMatch.label, "Earned 5 supplies")
            XCTAssertEqual(elements["result-seals"].firstMatch.label, "Earned 1 seal")
        }
        app.buttons["play"].tap()
        checkReceipt()
        app.buttons["kingdom"].tap()
        app.buttons["build-bridge"].tap()
        XCTAssertEqual(elements["kingdom-wallet"].firstMatch.label, "3 supplies")
        app.buttons["town-looks"].tap()
        XCTAssertEqual(elements["seal-balance"].firstMatch.label, "1 seal")
        app.buttons["open-seal"].tap()
        app.buttons["seal-choice-0"].tap()
        app.buttons["claim-seal"].tap()
        XCTAssertTrue(app.staticTexts["seal-reward"].waitForExistence(timeout: 4))
        app.buttons["seal-done"].tap()
        XCTAssertEqual(app.buttons["town-looks"].label, "Looks")
        app.buttons["kingdom-back"].tap()
        checkReceipt()
        attachScreenshot("Homecoming — earnings after spending in Town", app: app)
    }

    func testSimpleCrossing() {
        let app = launch(["-ui-test-town", "-ui-test-crossing"], simple: true)
        app.buttons["kingdom"].tap()
        app.buttons["project-keep"].tap()
        XCTAssertTrue(app.buttons["banner-free"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["banner-wall-highRoad"].value as? String, "Won")
        for district in ["wall", "gatehouse", "crypt"] {
            for goal in ["highRoad", "riverGuard"] {
                XCTAssertTrue(app.buttons["banner-" + district + "-" + goal].isHittable)
            }
        }
        app.buttons["banner-crypt-riverGuard"].tap()
        XCTAssertTrue(app.buttons["banner-crypt-riverGuard"].isSelected)
        XCTAssertTrue(app.staticTexts["banner-goal"].label.contains("both ferries"))
        attachScreenshot("Keep — six banner goals", app: app)
        app.buttons["banner-play"].tap()
        let ferry = app.buttons["crossing-ferry"]
        XCTAssertTrue(ferry.waitForExistence(timeout: 5))
        XCTAssertEqual(ferry.value as? String, "Banner route")
        XCTAssertNotEqual(app.buttons["crossing-bridge"].value as? String, "Banner route")
        XCTAssertFalse(app.buttons["control-hit"].exists)
        XCTAssertFalse(app.buttons["control-jump"].exists)
        let march = app.descendants(matching: .any)["hud-march"].firstMatch
        let stopped = march.value as? String
        XCTAssertNotNil(stopped)
        for route in ["bridge", "street", "ferry"] {
            XCTAssertTrue(app.buttons["crossing-" + route].isHittable)
        }
        attachScreenshot("Crossing — choose a path", app: app)
        app.buttons["pause"].tap()
        app.buttons["resume"].tap()
        XCTAssertTrue(ferry.waitForExistence(timeout: 4))
        XCTAssertEqual(march.value as? String, stopped)
        // Tap the sail itself, independently of the overlay's frame. At this
        // fixed fork the camera starts 10 units before the post with a 15%
        // lead. The 92-unit sail sits 258 units left of the post, centered
        // at world y = -2. The camera is at y = 149 in a 560-unit viewport.
        let window = app.windows.firstMatch
        let size = window.frame.size
        let sail = CGVector(dx: 0.35 - 248 * size.height / (560 * size.width), dy: 431.0 / 560.0)
        window.coordinate(withNormalizedOffset: sail).tap()
        XCTAssertTrue(app.buttons["control-hit"].waitForExistence(timeout: 4))
        XCTAssertFalse(ferry.exists)
        attachScreenshot("Crossing — aboard the ferry", app: app)
    }

    func testDirectCollectionAndCompleteSet() {
        let app = launch(["-ui-test-town"], simple: true)
        app.buttons["kingdom"].tap()
        for name in ["jade", "ivy", "leaf"] {
            app.buttons["town-looks"].tap()
            app.buttons["set-grove"].tap()
            app.buttons["preview-" + name].tap()
            app.buttons["claim-seal"].tap()
            let item = app.staticTexts["seal-reward"]
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            XCTAssertEqual(item.label.lowercased(), name)
            app.buttons["seal-done"].tap()
        }
        app.buttons["town-looks"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["seal-balance"].firstMatch.label, "1 seal")
        app.buttons["preview-jade"].tap()
        app.buttons["equip-cosmetic"].tap()
        app.buttons["set-grove"].tap()
        app.buttons["wear-set"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["set-worn"].firstMatch.exists)
        attachScreenshot("Looks — matching Grove set", app: app)
    }

    func testSimpleSealChoices() throws {
        let app = launch(["-ui-test-town", "-ui-test-stage"], simple: true)
        XCTAssertTrue(app.buttons["kingdom"].waitForExistence(timeout: 5))
        try checkStage(attachScreenshot("Greywatch — restored home", app: app), title: true)
        app.buttons["kingdom"].tap()
        func reveal() -> [String] {
            app.buttons["town-looks"].tap()
            app.buttons["open-seal"].tap()
            let choices = (0..<3).map { app.buttons["seal-choice-\($0)"] }
            XCTAssertTrue(choices[0].waitForExistence(timeout: 4))
            XCTAssertTrue(choices.allSatisfy { $0.isHittable })
            let names = choices.map { $0.label }
            XCTAssertEqual(Set(names).count, 3)
            return names
        }
        let choices = reveal()
        attachScreenshot("Looks — three surprises", app: app)
        app.buttons["seal-choice-1"].tap()
        app.buttons["claim-seal"].tap()
        let unlock = app.staticTexts["seal-reward"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 4))
        XCTAssertTrue(unlock.label.localizedCaseInsensitiveContains(choices[1]))
        attachScreenshot("Looks — chosen item", app: app)
        app.buttons["seal-done"].tap()
        XCTAssertFalse(reveal().contains(choices[1]), "An owned cosmetic must leave the draw pool.")

        // Exercise the same fixed gameplay and Armory samples on all three CI devices.
        app.terminate()
        let alignment = launch(["-ui-test-alignment"], simple: true)
        XCTAssertTrue(alignment.staticTexts["alignment-ready"].waitForExistence(timeout: 10))
        let capture = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: capture)
        attachment.name = "Swing alignment — gameplay and Armory"
        attachment.lifetime = .keepAlways
        add(attachment)
        try checkAlignment(capture, width: alignment.windows.firstMatch.frame.width)
    }

    private func screenshotContext(_ capture: XCUIScreenshot) throws -> CGContext {
        let image = try XCTUnwrap(capture.image.cgImage)
        let w = image.width, h = image.height
        let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context
    }

    /// Inspect actual rendered pixels on the stationary pose, independently
    /// of the SwiftUI frame. A transparent image margin used to lift the boots.
    private func checkStage(_ capture: XCUIScreenshot, title: Bool = false) throws {
        let context = try screenshotContext(capture)
        defer { withExtendedLifetime(context) {} }
        let w = context.width, h = context.height
        let width = max(w, h), height = min(w, h)
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func matches(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int) -> Bool {
            let offset = (w > h ? (y * w + x) : (x * w + y)) * 4
            return abs(Int(bytes[offset]) - r) <= 4 && abs(Int(bytes[offset + 1]) - g) <= 4 &&
                   abs(Int(bytes[offset + 2]) - b) <= 4
        }
        // Locate the continuous platform trim from either screenshot orientation.
        let trim = (0..<height).filter { y in
            matches(width / 4, y, 104, 93, 78) && matches(3 * width / 4, y, 104, 93, 78)
        }
        let edge = try XCTUnwrap(trim.min { abs($0 - height / 2) < abs($1 - height / 2) },
                                 "Missing platform trim")
        let inward = edge < height / 2 ? 1 : -1
        if title {
            // Inspect both sides, since landscape captures may be rotated.
            // Compare actual gold title ink to the light pixels of the moon.
            var titleRadius = 0
            var moonRadius = width
            for row in stride(from: height / 10, to: height / 3, by: 4) {
                let y = inward < 0 ? row : height - 1 - row
                for x in stride(from: width / 10, to: width * 9 / 10, by: 3) {
                    let radius = abs(x - width / 2)
                    if matches(x, y, 255, 220, 130) { titleRadius = max(titleRadius, radius) }
                    if matches(x, y, 198, 204, 168) { moonRadius = min(moonRadius, radius) }
                }
            }
            XCTAssertGreaterThan(titleRadius, width / 8, "Missing title")
            XCTAssertLessThan(moonRadius, width / 2, "Missing moon")
            XCTAssertGreaterThan(moonRadius - titleRadius, width / 100, "Title overlaps the moon")
        }
        // The safe area protects buttons, but the platform must extend below
        // the home indicator and all the way to the left and right edges.
        for x in [width / 64, width - 1 - width / 64] {
            XCTAssertTrue(matches(x, edge, 104, 93, 78), "Platform trim ends early at x=\(x)")
        }
        let bottom = inward > 0 ? height / 64 : height - 1 - height / 64
        for x in [width / 4, 3 * width / 4] {
            XCTAssertTrue(matches(x, bottom, 24, 22, 30), "Backdrop leaks below floor at x=\(x)")
        }
        let center = width / 2
        let region = (center - width / 20)...(center + width / 20)
        for offset in -4...8 {
            let y = edge + inward * offset
            guard (0..<height).contains(y) else { continue }
            let ink = region.filter { matches($0, y, 26, 14, 19) }
            guard let left = ink.first, let right = ink.last, right - left > width / 50 else { continue }
            XCTAssertLessThanOrEqual(abs(offset - 1), 3, "Boots must rest on the platform")
            XCTAssertLessThanOrEqual(abs((left + right) / 2 - center), width / 100, "Knight is off-center")
            return
        }
        XCTFail("No boot outline at the platform edge")
    }

    /// Compare both poses in the fixed sheet, including the tinted mantle behind the knight.
    /// Use the long pixel axis because Simulator captures can have a portrait EXIF orientation.
    private func checkAlignment(_ capture: XCUIScreenshot, width: CGFloat) throws {
        let context = try screenshotContext(capture)
        let w = context.width, h = context.height
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let center = max(w, h) / 2
        let scale = Int((CGFloat(max(w, h)) / max(1, width)).rounded())
        let gap = 148 * scale
        let stride = w > h ? 4 : 4 * w
        let palettes = [(29, 186, 255), (255, 223, 33), (216, 207, 125)]
        guard scale > 0, center >= 304 * scale else { return XCTFail("Unexpected capture dimensions") }
        func color(_ i: Int) -> Int {
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            guard g > 160 else { return 0 }
            for (k, rgb) in palettes.enumerated() where abs(r - rgb.0) < 12 &&
                abs(g - rgb.1) < 12 && abs(b - rgb.2) < 12 { return k + 1 }
            return 0
        }
        for x0 in [center - 304 * scale, center + 8 * scale] {
            var union = [0,0,0,0], intersection = [0,0,0,0]
            for x in x0..<(x0 + gap) {
                for y in 0..<min(w, h) {
                    let offset = w > h ? (y * w + x) * 4 : (x * w + y) * 4
                    let a = color(offset), b = color(offset + gap * stride)
                    union[a] += 1
                    if a == b { intersection[a] += 1 } else { union[b] += 1 }
                }
            }
            for k in 1...3 {
                XCTAssertGreaterThan(union[k], 200, "Missing palette \(palettes[k-1])")
                // Allow the renderers to round nearest-neighbor edges differently.
                XCTAssertGreaterThan(Double(intersection[k]) / Double(max(1, union[k])), 0.85,
                                     "SpriteKit and SwiftUI disagree for \(palettes[k-1])")
            }
        }
        withExtendedLifetime(context) {}
    }

    private func waitForMeters(_ march: XCUIElement, in range: ClosedRange<Int>) {
        let values = range.map { "\($0)m" }
        let arrived = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value IN %@", values as NSArray),
                                                object: march)
        wait(for: [arrived], timeout: 6)
    }

    func testStartPauseResumeAndEnd() {
        let app = launch(["-ui-test-supplies"])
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
        let app = launch()
        app.buttons["start-run"].tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["resume"].waitForExistence(timeout: 5))
        app.buttons["resume"].tap()
        XCTAssertTrue(app.buttons["pause"].exists)
    }

    func testWatchfireRecoveryAndKingdomRepair() {
        let app = launch(["-ui-test-watchfire"])
        app.buttons["start-run"].tap()
        XCTAssertTrue(app.staticTexts["moonsteel-unlocked"].waitForExistence(timeout: 6))
        attachScreenshot("Greywatch — first fire", app: app)
        app.buttons["fire-heal"].tap()
        let vitality = app.descendants(matching: .any)["hud-vitality"].firstMatch
        XCTAssertTrue(vitality.waitForExistence(timeout: 3))
        XCTAssertEqual(vitality.value as? String, "97 / 100")
        app.buttons["pause"].tap()
        app.buttons["End run"].tap()
        app.buttons["kingdom"].tap()
        let build = app.buttons["build-bridge"]
        XCTAssertTrue(build.waitForExistence(timeout: 4))
        attachScreenshot("Greywatch — builders home", app: app)
        build.tap()
        XCTAssertTrue(app.staticTexts["kingdom-wallet"].label.contains("1 supply"))
        app.buttons["kingdom-tab-armory"].tap()
        attachScreenshot("Greywatch — Armory", app: app)
        app.buttons["kingdom-march"].tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 4))
        app.buttons["control-right"].press(forDuration: 2.7)
        attachScreenshot("Greywatch — restored bridge", app: app)
    }

    func testHeldMovementAdvancesMarch() {
        let app = launch(["-ui-test-font"])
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

    func testRestoredTownArmoryPracticeAndCharter() {
        let app = launch(["-ui-test-town"])
        app.buttons["kingdom"].tap()
        app.buttons["project-keep"].tap()
        attachScreenshot("Greywatch — the Keep", app: app)
        app.buttons["kingdom-tab-armory"].tap()
        let seal = app.buttons["open-seal"]
        XCTAssertTrue(seal.waitForExistence(timeout: 3))
        seal.tap()
        XCTAssertTrue(app.staticTexts["seal-reward"].waitForExistence(timeout: 3))
        attachScreenshot("Greywatch — cosmetic unlock", app: app)
        app.buttons["equip-cosmetic"].tap()
        XCTAssertTrue(app.staticTexts["kingdom-wallet"].label.contains("3 seals"))
        app.buttons["kingdom-tab-forge"].tap()
        app.buttons["reserve-ironOath"].tap()
        app.buttons["practice-falcon"].tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 4))
        attachScreenshot("Greywatch — Forge practice", app: app)
        app.buttons["pause"].tap()
        app.buttons["End run"].tap()
        app.buttons["kingdom"].tap()
        app.buttons["kingdom-tab-forge"].tap()
        XCTAssertTrue(app.buttons["reserve-ironOath"].isSelected)
        XCTAssertFalse(app.buttons["reserve-falcon"].isSelected)
        app.buttons["kingdom-tab-route"].tap()
        app.buttons["district-crypt"].tap()
        app.buttons["charter-riverGuard"].tap()
        attachScreenshot("Greywatch — route choice", app: app)
        app.buttons["kingdom-march"].tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 4))
        attachScreenshot("Greywatch — Crypt", app: app)
    }

    func testBestiaryDrillsBeforeRestoringTown() {
        let app = launch(["-ui-test-bestiary"])
        for foe in ["hound", "skull", "mage"] {
            XCTAssertTrue(app.buttons["kingdom"].waitForExistence(timeout: 4))
            app.buttons["kingdom"].tap()
            XCTAssertTrue(app.staticTexts["kingdom-wallet"].label.contains("0 supplies"))
            app.buttons["kingdom-tab-bestiary"].tap()
            app.buttons["foe-" + foe].tap()
            if foe == "mage" { attachScreenshot("Bestiary — tactics", app: app) }
            let drill = app.buttons["drill-" + foe]
            XCTAssertTrue(drill.waitForExistence(timeout: 4))
            drill.tap()
            XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 5))
            attachScreenshot("Bestiary — " + foe, app: app)
            app.buttons["pause"].tap()
            app.buttons["End run"].tap()
        }
    }

    func testSimplePracticeKeepsOneTipOnScreen() {
        let app = launch(["-ui-test-town", "-ui-test-bestiary"], simple: true)
        app.buttons["kingdom"].tap()
        app.buttons["town-practice"].tap()
        app.buttons["drill-mage"].tap()
        let tip = app.staticTexts["practice-tip"]
        XCTAssertTrue(tip.waitForExistence(timeout: 4))
        XCTAssertEqual(tip.label, "Hit the fireball back")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(tip.frame))
        XCTAssertFalse(tip.frame.intersects(app.buttons["pause"].frame))
        XCTAssertFalse(tip.frame.intersects(app.descendants(matching: .any)["hud-vitality"].firstMatch.frame))
        XCTAssertFalse(app.descendants(matching: .any)["hud-march"].firstMatch.exists)
        attachScreenshot("Practice — returning the fireball", app: app)
    }

    func testHeldStrikeEarnsValorThroughTheTouchControls() {
        let app = launch(["-ui-test-combat"])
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
        let app = launch(["-ui-test-duel"])
        app.buttons["start-run"].tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
        let retry = app.buttons["Retry same route"]
        XCTAssertTrue(retry.waitForExistence(timeout: 24), app.debugDescription)
        XCTAssertTrue(retry.isHittable, "Retry must be visible without scrolling")
        XCTAssertTrue(app.buttons["new-march"].exists)
        attachScreenshot("Endless March — result", app: app)
        retry.tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
    }

    func testRewardedReviveRestoresVitality() {
        let app = launch(["-ui-test-duel", "-ui-test-reward-success"], disableAds: false)
        app.buttons["start-run"].tap()
        let retry = app.buttons["Retry same route"]
        XCTAssertTrue(retry.waitForExistence(timeout: 24))
        XCTAssertTrue(retry.isHittable)
        let revive = app.buttons["reward-revive"]
        XCTAssertTrue(revive.waitForExistence(timeout: 3))
        revive.tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
        let vitality = app.descendants(matching: .any)["hud-vitality"].firstMatch
        XCTAssertEqual(vitality.value as? String, "50 / 100")
    }

    func testClosingRewardedAdLeavesFreeRetryAvailable() {
        let app = launch(["-ui-test-duel", "-ui-test-reward-cancel"], disableAds: false)
        app.buttons["start-run"].tap()
        let revive = app.buttons["reward-revive"]
        XCTAssertTrue(revive.waitForExistence(timeout: 24))
        revive.tap()
        let notice = app.staticTexts["ad-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 3))
        XCTAssertEqual(notice.label, "Ad closed. No reward earned.")
        XCTAssertFalse(app.buttons["pause"].exists)
        let retry = app.buttons["Retry same route"]
        XCTAssertTrue(retry.isHittable)
        retry.tap()
        XCTAssertTrue(app.buttons["pause"].waitForExistence(timeout: 3))
    }

    func testSupplyAdStartsMarchWithShield() {
        let app = launch(["-ui-test-reward-success"], disableAds: false)
        let supplies = app.buttons["reward-supplies"]
        XCTAssertTrue(supplies.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["start-run"].isHittable)
        supplies.tap()
        let shield = app.descendants(matching: .any)["hud-buff-shield"].firstMatch
        XCTAssertTrue(shield.waitForExistence(timeout: 3))
    }

    func testReportingRemainsAvailableWithoutAnAdResponseID() {
        let app = launch(["-ui-test-reward-cancel"], disableAds: false)
        let supplies = app.buttons["reward-supplies"]
        XCTAssertTrue(supplies.waitForExistence(timeout: 3))
        supplies.tap()
        XCTAssertTrue(app.staticTexts["ad-notice"].waitForExistence(timeout: 3))
        app.buttons["Settings"].tap()
        let report = app.buttons["report-ad"]
        for _ in 0..<3 where !report.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(report.isHittable)
        XCTAssertTrue(app.staticTexts["last-ad-time"].exists)
        XCTAssertFalse(app.buttons["copy-ad-response-id"].exists)
    }

    private func launch(_ arguments: [String] = [], simple: Bool = false, disableAds: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [simple ? "-ui-test-simple" : "-ui-test-classic"] + arguments
        if disableAds { app.launchArguments.append("-ui-test-disable-ads") }
        app.launch()
        return app
    }

    @discardableResult
    private func attachScreenshot(_ name: String, app: XCUIApplication) -> XCUIScreenshot {
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height, "The game should occupy a landscape window")
        let capture = XCUIScreen.main.screenshot()
        let image = XCTAttachment(screenshot: capture)
        image.name = name
        image.lifetime = .keepAlways
        add(image)
        return capture
    }

    func testPlaytestSettingsAreReachable() {
        let app = launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Local playtest"].exists || app.buttons["Join playtest"].exists || app.buttons["Export playtest report"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["start-run"].exists)
    }
}
