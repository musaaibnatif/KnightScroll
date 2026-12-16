import Foundation
import XCTest
@testable import KnightScrollCore

final class RunnerTests: XCTestCase {
    private func actorFrames() throws -> ActorFrames {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        return try ActorFrames(data: Data(contentsOf: file))
    }

    private func game(learning: Bool = false, opening: Opening = .duel,
                      practice: EnemyRole? = nil, skill: Technique? = nil,
                      town: Kingdom = Kingdom()) throws -> GameSession {
        return GameSession(seed: 17, frames: try actorFrames(),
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

    func testPracticeFocusEndsOnInputOrTimeoutAndRearmsAfterDamage() {
        var focus = PracticeFocus()
        XCTAssertFalse(focus.slowMotion(at: 0, cue: nil, acting: false, hurt: false))
        XCTAssertTrue(focus.slowMotion(at: 1, cue: .jump, acting: false, hurt: false))
        XCTAssertFalse(focus.slowMotion(at: 1.1, cue: .jump, acting: true, hurt: false))
        XCTAssertFalse(focus.slowMotion(at: 2, cue: .hit, acting: false, hurt: false))
        XCTAssertFalse(focus.slowMotion(at: 3, cue: nil, acting: false, hurt: true))
        XCTAssertTrue(focus.slowMotion(at: 4, cue: .hit, acting: false, hurt: false))
        XCTAssertFalse(focus.slowMotion(at: 4.61, cue: .hit, acting: false, hurt: false))
        XCTAssertFalse(focus.slowMotion(at: 5, cue: .hit, acting: false, hurt: false))
    }

    func testAllSevenDrillsCanBeWonByFollowingTheHighlightedButtons() throws {
        let frames = try actorFrames()
        let plans = [RoadPlan(practice: true, simpleControls: true)]
            + Technique.allCases.map { RoadPlan(reserved: $0, practice: true, simpleControls: true) }
            + EnemyRole.bestiary.map { RoadPlan(practice: true, opponent: $0, simpleControls: true) }
        let extended = ProcessInfo.processInfo.environment["CHECK_PRACTICE_MATRIX"] == "1"
        let seeds: ClosedRange<UInt64> = extended ? 0...23 : 17...17
        let delays = extended ? [0, 6, 9, 12, 15, 18, 21, 24, 30, 36] : [9, 21, 36]
        for plan in plans {
            for seed in seeds {
                let start = GameSession(seed: seed, order: .fixed, frames: frames, plan: plan)
                for hz in [30, 60, 120] {
                    for ticks in delays {
                        let finish = followCues(start, hz: hz, delay: Double(ticks) / 60)
                        XCTAssertTrue(finish.journey.practiceComplete,
                                      "\(start.routeTitle), seed \(seed), \(hz) Hz, delay \(ticks)/60 s")
                        XCTAssertGreaterThan(finish.player.health, 0)
                        XCTAssertEqual(finish.score, 0)
                        XCTAssertEqual(finish.journey.fires, 0)
                        XCTAssertTrue(finish.pickups.isEmpty)
                        XCTAssertTrue(finish.buffTicks.isEmpty)
                    }
                }
            }
        }
        if extended { print("Practice replays: \(plans.count * seeds.count * 3 * delays.count)") }
    }

    /// Schedule a single tap in display time, never in slowed simulation time.
    /// Include the scene's short hit stops and input buffer in the replay.
    private func followCues(_ start: GameSession, hz: Int, delay: Double) -> GameSession {
        var run = start
        var clock = SimulationClock()
        var focus = PracticeFocus()
        var queued: RunnerLesson?
        var deadline = 0
        var jump = false
        var hitBuffer = 0
        var hitStop = 0
        for frame in 0..<(hz * 40) {
            let time = Double(frame) / Double(hz)
            let cue = run.runnerCue?.action
            if queued == nil, !jump, hitBuffer == 0, let cue {
                queued = cue
                deadline = frame + Int((Double(hz) * delay).rounded())
            }
            if let action = queued, frame == deadline {
                jump = action == .jump
                hitBuffer = action == .hit ? 6 : 0
                queued = nil
            }
            let slow = focus.slowMotion(at: time, cue: cue, acting: jump || hitBuffer > 0,
                                        hurt: run.player.action == .hit)
            for _ in 0..<clock.steps(at: time, slowMotion: slow) {
                if hitStop > 0 { hitStop -= 1; continue }
                run.step(GameInput(jump: jump, attack: hitBuffer > 0))
                jump = false
                hitBuffer = run.player.action == .windup ? 0 : max(0, hitBuffer - 1)
                for case .hit(let id, _, _, _, let critical) in run.events {
                    hitStop = max(hitStop, id == run.player.id || critical ? 4 : 2)
                }
            }
            if run.journey.practiceComplete || run.endReason != nil { break }
        }
        return run
    }
}
