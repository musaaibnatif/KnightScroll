import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import KnightScrollCore

final class PresentationTests: XCTestCase {
    func testCameraFollowsFerryOnSimulationTicksAtAnyRefreshRate() {
        for hz in [20, 30, 60, 120] {
            var camera = RoadCamera()
            var clock = SimulationClock()
            camera.follow(playerX: 1_760, width: 910, leadingInset: 0, simple: true,
                          classicRoad: false, aboard: false, reduced: false, reset: true)
            var ticks = 0
            for frame in 0...hz {
                for _ in 0..<clock.steps(at: Double(frame) / Double(hz)) {
                    ticks += 1
                    camera.follow(playerX: 1_760, width: 910, leadingInset: 0, simple: true,
                                  classicRoad: false, aboard: ticks <= 30, reduced: false)
                    let bottom = 108 + 41 * pow(0.86, Double(min(30, ticks)))
                    let expected = 149 + (bottom - 149) * pow(0.86, Double(max(0, ticks - 30)))
                    XCTAssertEqual(camera.motion.sample(1).y, expected, accuracy: 1e-7)
                }
            }
            XCTAssertEqual(ticks, 60)
            camera.follow(playerX: 0, width: 910, leadingInset: 50, simple: false,
                          classicRoad: false, aboard: true, reduced: true, reset: true)
            XCTAssertLessThanOrEqual(camera.motion.sample(0).x - 455, -210)
            XCTAssertEqual(camera.motion.sample(0).y, 108)
        }
    }

    func testProMotionProducesIntermediatePositionsAndSnapsAtDiscontinuities() {
        var clock = SimulationClock()
        var track = MotionTrack()
        track.move(to: .zero)
        for frame in 0...120 {
            for _ in 0..<clock.steps(at: Double(frame) / 120) {
                track.move(to: CGPoint(x: track.sample(1).x + 10, y: 0))
            }
            XCTAssertEqual(track.sample(clock.fraction).x, Double(max(0, frame - 2)) * 5, accuracy: 1e-7)
        }
        track.move(to: CGPoint(x: 1200, y: 0))
        XCTAssertEqual(track.sample(0.5).x, 1200)
        track.move(to: CGPoint(x: 1180, y: 0), continuous: false)
        XCTAssertEqual(track.sample(0).x, 1180)
        clock.reset()
        XCTAssertEqual(clock.fraction, 0)
    }

    func testRateRequiresPreferenceHardwareAndPowerBudget() {
        for enabled in [false, true] {
            for hz in [60, 120] {
                for pressure in [false, true] {
                    for low in [false, true] {
                        let rate = DisplayRate.requested(highRefresh: enabled, maximum: hz,
                                                         lowPower: low, thermalPressure: pressure)
                        XCTAssertEqual(rate, enabled && hz == 120 && !pressure && !low ? 120 : 60)
                    }
                }
            }
        }
    }

    func testWrongHoldCannotSuppressRepeatingJumpHintOrPlayLesson() {
        var game = GameSession(seed: 11, plan: RoadPlan(kingdom: Kingdom(), simpleControls: true, learnControls: true))
        var hints = RunnerGuidance()
        for _ in 0..<500 where game.lesson != .jump {
            game.step(GameInput(attack: game.lesson == .hit))
        }
        XCTAssertEqual(game.lesson, .jump)
        var starts = 0
        let x = game.player.x
        for _ in 0..<665 {
            let input = GameInput(attack: true)
            hints.step(game.lesson, input: input)
            if hints.demo == .jump, hints.demoTick == 0 { starts += 1 }
            game.step(input)
        }
        XCTAssertEqual(starts, 3)
        XCTAssertEqual(game.player.x, x)
        XCTAssertFalse(game.lessonComplete)
        hints.step(game.lesson, input: GameInput(jump: true))
        XCTAssertNil(hints.demo)
        game.step(GameInput(jump: true, attack: true))
        for _ in 0..<45 { game.step(GameInput()) }
        XCTAssertTrue(game.lessonComplete)
    }
}
