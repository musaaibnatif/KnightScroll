import Foundation
import XCTest
@testable import KnightScrollCore

/// Exercise the shipped sprite masks and normal simulation clock, including
/// the full windup, contact, recovery and cooldown windows.
final class BattleTests: XCTestCase {
    private func battle(_ opponents: [Fighter], _ techniques: [Technique] = [],
                        plan: RoadPlan? = nil) throws -> GameSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let manifest = root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        let frames = try ActorFrames(data: Data(contentsOf: manifest))
        var game = GameSession(seed: 19, frames: frames, plan: plan)
        game.enemies = opponents
        game.techniques = techniques
        return game
    }

    private func ready(_ id: Int, _ x: Double, role: EnemyRole) -> Fighter {
        var foe = Fighter(id: id, x: x, role: role)
        foe.noticed = true
        return foe
    }

    func testSentryBlocksFrontButDescendingStrikeBreaksGuardAndCountsMasteryOnce() throws {
        let sentry = Fighter(id: 24, x: 160, role: .sentry)
        var front = try battle([sentry], plan: RoadPlan())
        var falling = front
        var frontEvents: [GameEvent] = []
        var airEvents: [GameEvent] = []
        for tick in 0..<27 {
            front.step(GameInput(attack: tick == 0))
            falling.step(GameInput(jump: tick == 0, attack: tick == 15))
            frontEvents += front.events
            airEvents += falling.events
        }
        XCTAssertEqual(frontEvents.filter { $0 == .battle(.braced, targetID: 24) }.count, 1)
        XCTAssertEqual(front.enemies[0].health, sentry.health)
        XCTAssertEqual(falling.enemies[0].action, .hit)
        XCTAssertLessThan(falling.enemies[0].health, sentry.health)
        XCTAssertEqual(airEvents.filter { $0 == .battle(.guardBreak, targetID: 24) }.count, 1)
        XCTAssertTrue(airEvents.contains(.progress(.guardBreak(enemyID: 24, tick: 22))))
        XCTAssertFalse(airEvents.contains(.battle(.rebound, targetID: 24)))
    }

    func testRusherCommitsToTheTelegraphAndAnEvadedSwingCanBeCountered() throws {
        var dodge = try battle([ready(24, 280, role: .rusher)], [.ironOath, .falcon])
        var stationary = dodge
        var events: [GameEvent] = []
        for tick in 0...56 {
            // Jump just before the active frames. Turn left after the rusher
            // passes and strike back into its recovery.
            dodge.step(GameInput(move: tick == 49 ? -1 : 0, jump: tick == 33, attack: tick == 49))
            stationary.step(GameInput())
            events += dodge.events
            if tick == 0 {
                XCTAssertTrue(dodge.enemies[0].rushing)
                XCTAssertEqual(dodge.enemies[0].action, .windup)
            }
        }
        XCTAssertEqual(dodge.enemies[0].x, stationary.enemies[0].x, accuracy: 0.01)
        XCTAssertEqual(dodge.enemies[0].x, 55, accuracy: 0.01)
        XCTAssertLessThan(stationary.player.health, 100)
        XCTAssertFalse(stationary.enemies[0].vulnerable)
        XCTAssertEqual(dodge.player.health, 100)
        XCTAssertEqual(events.filter { $0 == .battle(.counter, targetID: 24) }.count, 1)
        XCTAssertEqual(dodge.player.guardCharge, 1)
        XCTAssertTrue(dodge.player.falconPrimed)
        XCTAssertFalse(events.contains(.battle(.rebound, targetID: 24)))
        for tick in 57...105 {
            dodge.step(GameInput(jump: tick == 82, attack: tick == 97))
            events += dodge.events
        }
        XCTAssertEqual(events.filter { $0 == .battle(.rebound, targetID: 24) }.count, 1)
        XCTAssertFalse(dodge.player.falconPrimed)
        XCTAssertGreaterThan(dodge.player.velocityY, 0)
    }

    func testCaptainAlternatesAndMayOpenWithItsRush() throws {
        var game = try battle([ready(24, 140, role: .captain)])
        var rushFirst = Fighter(id: 24, x: 140, role: .captain, captainRushFirst: true)
        rushFirst.noticed = true
        var rematch = try battle([rushFirst])
        for tick in 0...138 {
            game.step(GameInput())
            rematch.step(GameInput())
            if tick == 0 {
                XCTAssertTrue(game.enemies[0].braced)
                XCTAssertTrue(rematch.enemies[0].rushing)
            }
        }
        XCTAssertTrue(game.enemies[0].rushing)
        XCTAssertTrue(rematch.enemies[0].braced)
    }

    func testRepeatedCleaveHealsOnceForTheGroupEvenAtTheHealthCap() throws {
        let pair = [Fighter(id: 24, x: 160, tier: 5), Fighter(id: 25, x: 170, tier: 5)]
        var game = try battle(pair, [.reaper])
        game.player.health = 98
        var cleaves = 0
        var healing: [Int] = []
        for tick in 0...57 {
            game.step(GameInput(attack: true))
            if game.events.contains(.cleave) { cleaves += 1 }
            for case .healed(let amount, _) in game.events { healing.append(amount) }
            if tick == 12 {
                XCTAssertEqual(game.player.health, 100)
                game.player.health = 70
            }
        }
        XCTAssertEqual(cleaves, 2)
        XCTAssertEqual(healing, [2])
        XCTAssertEqual(game.player.health, 70)
    }

    func testCounterCleaveHealsAndGrantsOneFullBlock() throws {
        let sentries = [ready(24, 140, role: .sentry), ready(25, 150, role: .sentry)]
        var game = try battle(sentries, [.ironOath, .reaper])
        game.player.health = 60
        var counters = 0
        for tick in 0..<82 {
            // Bait both sentries, then turn back as their active frames end.
            let move: Double = (6...15).contains(tick) ? -1 : ((51...56).contains(tick) ? 1 : 0)
            game.step(GameInput(move: move, attack: tick == 58))
            for case .battle(.counter, _) in game.events { counters += 1 }
        }
        XCTAssertEqual(counters, 1)
        XCTAssertEqual(game.player.guardCharge, 2)
        XCTAssertEqual(game.player.health, 65)

        game.enemies = [ready(32, game.player.x + 30, role: .skeleton)]
        var blocks = 0
        for _ in 0..<53 {
            game.step(GameInput())
            if game.events.contains(.battle(.block, targetID: 32)) { blocks += 1 }
        }
        XCTAssertEqual(blocks, 1)
        XCTAssertEqual(game.player.health, 65)
        XCTAssertEqual(game.player.guardCharge, 0)
    }

    func testShieldTakesPriorityWithoutSpendingTheOath() throws {
        var control = try battle([ready(24, 130, role: .skeleton)], [.ironOath])
        var oath = control
        oath.player.guardCharge = 1
        var shield = oath
        XCTAssertTrue(shield.equipStartingShield())
        for _ in 0..<53 {
            control.step(GameInput())
            oath.step(GameInput())
            shield.step(GameInput())
        }
        XCTAssertLessThan(control.player.health, 100)
        XCTAssertEqual(100 - oath.player.health, (100 - control.player.health) / 2)
        XCTAssertEqual(shield.player.health, oath.player.health)
        XCTAssertEqual(oath.player.guardCharge, 0)
        XCTAssertEqual(shield.player.guardCharge, 1)
    }

    func testFalconReaperCanSpendOnlyOneAirJumpBeforeLanding() throws {
        let pair = [Fighter(id: 24, x: 160, tier: 5, role: .sentry),
                    Fighter(id: 25, x: 170, tier: 5, role: .sentry)]
        var game = try battle(pair, [.falcon, .reaper])
        var cleaves = 0
        var jumps = 0
        var bounces = 0
        for tick in 0...70 {
            game.step(GameInput(jump: tick == 0 || tick == 32, attack: tick == 15 || tick == 62))
            for event in game.events {
                switch event {
                case .cleave: cleaves += 1
                case .battle(.airJump, let target) where target != game.player.id: jumps += 1
                case .battle(.rebound, _): bounces += 1
                default: break
                }
            }
            XCTAssertFalse(game.player.grounded)
            if tick == 21 { XCTAssertTrue(game.player.airJumpReady) }
            if tick == 32 {
                XCTAssertTrue(game.events.contains(.battle(.airJump, targetID: game.player.id)))
                XCTAssertFalse(game.player.airJumpReady)
            }
        }
        XCTAssertEqual(cleaves, 2)
        XCTAssertEqual(bounces, 2)
        XCTAssertEqual(jumps, 1)
        XCTAssertFalse(game.player.airJumpReady)

        game.enemies = []
        for _ in 0..<50 { game.step(GameInput()) }
        XCTAssertTrue(game.player.grounded)
        game.enemies = pair
        for tick in 0...22 { game.step(GameInput(jump: tick == 0, attack: tick == 15)) }
        XCTAssertTrue(game.player.airJumpReady)
    }

    func testRemovingARequiredTechniqueClearsItsLatentBenefits() {
        var fighter = Fighter(id: -1, x: 100)
        fighter.guardCharge = 2
        fighter.retainBenefits(for: [.ironOath, .falcon])
        XCTAssertEqual(fighter.guardCharge, 1)
        fighter.falconPrimed = true
        fighter.retainBenefits(for: [.reaper, .falcon])
        XCTAssertEqual(fighter.guardCharge, 0)
        XCTAssertFalse(fighter.falconPrimed)
        fighter.airJumpReady = true
        fighter.retainBenefits(for: [.reaper, .ironOath])
        XCTAssertFalse(fighter.airJumpReady)
    }
}
