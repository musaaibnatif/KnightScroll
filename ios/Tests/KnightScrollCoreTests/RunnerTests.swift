import Foundation
import XCTest
@testable import KnightScrollCore

final class RunnerTests: XCTestCase {
    private func game(learning: Bool = false, opening: Opening = .duel,
                      practice: EnemyRole? = nil, skill: Technique? = nil,
                      town: Kingdom = Kingdom()) throws -> GameSession {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        return GameSession(seed: 17, frames: try ActorFrames(data: Data(contentsOf: file)),
                           plan: RoadPlan(kingdom: town, opening: opening, reserved: skill,
                                          practice: practice != nil || skill != nil,
                                          opponent: practice, simpleControls: true, learnControls: learning))
    }

    func testLessonWaitsSafelyThenOneHitAndOneJumpRescueTheBuilders() throws {
        var run = try game(learning: true, opening: .spell)
        XCTAssertEqual(run.plan?.opening, .duel)
        for _ in 0..<600 { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .hit)
        XCTAssertEqual(run.player.health, 100)
        XCTAssertTrue((5..<10).contains(Int(run.distance / GameSession.pointsPerMeter)))
        run.step(GameInput(attack: true))
        for _ in 0..<600 { run.step(GameInput()) }
        XCTAssertEqual(run.kills, 1)
        XCTAssertEqual(run.player.health, 100)
        XCTAssertEqual(run.lesson, .jump)
        XCTAssertFalse(run.lessonComplete)
        XCTAssertFalse(run.journey.rescued)
        run.step(GameInput(jump: true))
        var town = Kingdom()
        town.beginMarch()
        for _ in 0..<110 {
            run.step(GameInput())
            for case .progress(let event) in run.events { town.apply(event) }
            if town.crewRescued { break }
        }
        XCTAssertTrue(run.lessonComplete)
        XCTAssertNil(run.lesson)
        XCTAssertEqual(town.supplies, 2)
        XCTAssertTrue(town.build(.bridge))
        XCTAssertTrue(run.crossingOptions.isEmpty)
        var next = try game(town: town)
        for _ in 0..<600 where next.crossingOptions.isEmpty { next.step(GameInput()) }
        XCTAssertEqual(next.crossingOptions, [.bridge, .street])
    }

    func testJumpCanBypassFirstDuel() throws {
        var run = try game(learning: true)
        for _ in 0..<100 where run.lesson == nil { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .hit)
        run.step(GameInput(jump: true))
        for _ in 0..<250 { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .jump)
        XCTAssertEqual(run.kills, 0)
        XCTAssertEqual(run.player.health, 100)
    }

    func testEveryFreshOpeningCanReachTheFirstFork() throws {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        XCTAssertTrue(town.build(.bridge))
        for opener in Opening.allCases {
            var run = try game(opening: opener, town: town)
            for _ in 0..<600 where run.crossingOptions.isEmpty {
                run.step(GameInput())
            }
            XCTAssertNil(run.endReason, opener.rawValue)
            XCTAssertEqual(run.crossingOptions, [.bridge, .street], "\(opener) at \(run.player.x)")
        }
    }

    func testGuardCanBeBrokenWithOneJump() throws {
        var run = try game()
        run.enemies = [Fighter(id: 24, x: 300, role: .sentry)]
        var brokeGuard = false
        for tick in 0..<35 {
            run.step(GameInput(jump: tick == 0))
            if run.events.contains(.battle(.guardBreak, targetID: 24)) { brokeGuard = true }
        }
        XCTAssertTrue(brokeGuard)
    }

    func testEveryPromptedTapCanBreakGuardDodgeOrReflect() throws {
        let starts = try [
            game(opening: .sentry), game(opening: .hunt), game(opening: .ramp), game(opening: .spell),
            game(practice: .hound), game(practice: .mage), game(skill: .falcon), game(skill: .ironOath)
        ]
        for start in starts {
            let role = try XCTUnwrap(start.enemies.first).role
            for speed in [false, true] {
                var run = start
                if speed { run.buffTicks[.speed] = GameSession.buffDuration }
                var prompts = 0
                // Replay a single button press from every tick of the first
                // prompt, using the actual approach, swing, and collision masks.
                for _ in 0..<180 {
                    if let cue = run.runnerCue {
                        prompts += 1
                        XCTAssertEqual(cue.targetID, 0)
                        XCTAssertEqual(cue.action, role == .mage ? .hit : .jump)
                        var trial = run
                        var success = false
                        for tick in 0..<40 {
                            trial.step(GameInput(jump: tick == 0 && cue.action == .jump,
                                                 attack: tick == 0 && cue.action == .hit))
                            switch role {
                            case .sentry: success = trial.events.contains(.battle(.guardBreak, targetID: 0))
                            case .mage: success = trial.events.contains(.battle(.reflect, targetID: 0))
                            default: success = trial.enemies.first?.vulnerable == true
                            }
                            if success { break }
                        }
                        XCTAssertTrue(success, "\(role), speed \(speed), tick \(run.tick)")
                        XCTAssertEqual(trial.player.health, 100)
                    } else if prompts > 0 { break }
                    run.step(GameInput())
                }
                XCTAssertGreaterThanOrEqual(prompts, 9, role.title)
            }
        }
    }

    func testBlockingElitePromptsForARealHitThenWaitsForRecovery() throws {
        var run = try game()
        for _ in 0..<900 where run.runnerCue == nil { run.step(GameInput()) }
        let cue = try XCTUnwrap(run.runnerCue)
        XCTAssertEqual(cue.action, .hit)
        let gate = try XCTUnwrap(run.enemies.first { $0.id == cue.targetID })
        XCTAssertTrue(gate.isElite)
        XCTAssertEqual(gate.role, .skeleton)
        for tick in 0..<26 {
            run.step(GameInput(attack: tick == 0))
            XCTAssertNil(run.runnerCue)
        }
        let after = try XCTUnwrap(run.enemies.first { $0.id == gate.id })
        XCTAssertLessThan(after.health, gate.health)
    }

    func testPromptsIgnoreLessonsOtherLanesAndUnavailableActions() throws {
        let guardEnemy = Fighter(id: 3, x: 270, role: .sentry)
        var lesson = try game(learning: true)
        lesson.enemies = [guardEnemy]
        XCTAssertNil(lesson.runnerCue)
        var manual = GameSession(seed: 17, plan: RoadPlan())
        manual.enemies = [guardEnemy]
        XCTAssertNil(manual.runnerCue)
        var run = try game()
        run.enemies = [guardEnemy]
        XCTAssertEqual(run.runnerCue?.action, .jump)
        run.buffTicks[.speed] = GameSession.buffDuration
        run.enemies.append(Fighter(id: 4, x: 375))
        XCTAssertNil(run.runnerCue, "A fast jump would overshoot and retarget the second foe")
        run.buffTicks.removeAll()
        XCTAssertEqual(run.runnerCue?.targetID, guardEnemy.id)
        run.enemies.removeLast()
        var ramp = try game(opening: .sentry)
        ramp.enemies = [guardEnemy]
        XCTAssertNil(ramp.runnerCue, "A higher step can land the knight before contact")
        run.enemies[0].y = 108
        XCTAssertNil(run.runnerCue)
        run.enemies = [Fighter(id: 14, x: 290, role: .sentry)]
        XCTAssertNil(run.runnerCue, "Deck foes cannot telegraph on dry land")
        var mage = Fighter(id: 4, x: 500, role: .mage)
        mage.ember = Ember(x: 265, y: 41, speed: -6)
        run.enemies = [mage]
        XCTAssertEqual(run.runnerCue?.action, .hit)
        run.player.cooldownTicks = 15
        XCTAssertNil(run.runnerCue)
        run.player.cooldownTicks = 0
        run.player.facing = -1
        XCTAssertNil(run.runnerCue)
        run.player.facing = 1
        run.enemies[0].ember?.reflected = true
        XCTAssertNil(run.runnerCue)
    }

    func testPracticeIsSeparateFromTheLessonAndFromPermanentRewards() throws {
        for foe in EnemyRole.bestiary {
            var run = try game(learning: true, practice: foe)
            XCTAssertFalse(try XCTUnwrap(run.plan).learnControls)
            for tick in 0..<1200 {
                run.step(GameInput(attack: tick.isMultiple(of: 12)))
                XCTAssertTrue(run.crossingOptions.isEmpty)
                XCTAssertNil(run.lesson)
                XCTAssertFalse(run.events.contains { if case .progress = $0 { return true }; return false })
                if run.journey.practiceComplete || run.endReason != nil { break }
            }
            XCTAssertTrue(run.journey.practiceComplete || run.endReason != nil, foe.rawValue)
        }
    }
}
