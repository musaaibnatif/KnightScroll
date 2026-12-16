import Foundation
import XCTest
@testable import KnightScrollCore

final class CreatureCombatTests: XCTestCase {
    private func session(_ plan: RoadPlan) throws -> GameSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json"))
        return GameSession(seed: 25, frames: try ActorFrames(data: data), plan: plan)
    }

    /// Enter the first tell by walking. No teleporting or injected attack states.
    private func approach(_ opening: Opening) throws -> GameSession {
        var game = try session(RoadPlan(opening: opening))
        for _ in 0..<90 {
            game.step(GameInput(move: 1))
            if game.enemies.first?.action == .windup { break }
        }
        let foe = try XCTUnwrap(game.enemies.first)
        XCTAssertTrue(game.firstEncounterStarted)
        XCTAssertEqual(foe.action, .windup)
        XCTAssertGreaterThan(foe.windupProgress, 0)
        XCTAssertEqual(game.player.health, 100)
        return game
    }

    private func incomingEmber(practice: Bool = false) throws -> GameSession {
        var game = try practice ? session(RoadPlan(practice: true, opponent: .mage)) : approach(.spell)
        var casts = 0
        for _ in 0..<150 {
            game.step(GameInput())
            if game.events.contains(.battle(.cast, targetID: 0)) { casts += 1 }
            if let ember = game.enemies.first?.ember, ember.x - game.player.x <= 140 { break }
        }
        XCTAssertEqual(casts, 1)
        let ember = try XCTUnwrap(game.enemies.first?.ember)
        XCTAssertFalse(ember.reflected)
        XCTAssertLessThan(ember.speed, 0)
        XCTAssertEqual(game.player.health, 100)
        return game
    }

    func testEachUnguardedFirstAttackHitsOnlyOnceAndReportsItsAttacker() throws {
        for (opening, role) in [(Opening.hunt, EnemyRole.hound), (.dive, .skull), (.spell, .mage)] {
            var game = try approach(opening)
            XCTAssertEqual(game.enemies.first?.role, role)
            var damage: [Int] = []
            for _ in 0..<180 {
                game.step(GameInput())
                for case .hit(game.player.id, _, _, let amount, _) in game.events { damage.append(amount) }
                if let enemy = game.enemies.first, enemy.action == .recover && enemy.ember == nil { break }
            }
            XCTAssertEqual(damage.count, 1, role.title)
            XCTAssertEqual(game.player.health, 100 - (damage.first ?? 0))
            game.player.health = 1
            for _ in 0..<300 {
                game.step(GameInput())
                if game.endReason != nil { break }
            }
            XCTAssertEqual(game.defeatedBy, role)
            XCTAssertTrue(game.revive())
            XCTAssertNil(game.defeatedBy)
            XCTAssertNil(game.enemies.first?.ember)
            XCTAssertEqual(game.player.health, 50)
        }
    }

    func testJumpingTheHoundLeavesTimeToTurnAndEarnOneCounter() throws {
        var game = try approach(.hunt)
        game.techniques = [.ironOath]
        var jumped = false
        for _ in 0..<100 {
            let foe = try XCTUnwrap(game.enemies.first)
            if foe.action == .recover { break }
            let jump = !jumped && foe.action == .strike
            if jump { jumped = true }
            game.step(GameInput(jump: jump))
        }
        XCTAssertTrue(jumped)
        XCTAssertEqual(game.player.health, 100)
        let foe = try XCTUnwrap(game.enemies.first)
        XCTAssertTrue(foe.vulnerable)
        XCTAssertLessThan(foe.x, game.player.x)
        var counters = 0
        for tick in 0..<25 {
            game.step(GameInput(move: tick == 0 ? -1 : 0, attack: tick == 0))
            if game.events.contains(.battle(.counter, targetID: foe.id)) { counters += 1 }
        }
        XCTAssertEqual(counters, 1)
        XCTAssertEqual(game.player.guardCharge, 1)
        XCTAssertLessThan(try XCTUnwrap(game.enemies.first?.health), foe.health)
    }

    func testRunningUnderTheSkullUsesItsLockedDiveAndAwardsNoKill() throws {
        var game = try approach(.dive)
        let high = try XCTUnwrap(game.enemies.first?.placement.y)
        XCTAssertGreaterThan(high, game.player.y + 90)
        // Allow a brief reaction after the cue instead of pre-holding Right.
        for _ in 0..<10 { game.step(GameInput()) }
        for _ in 0..<100 {
            game.step(GameInput(move: 1))
            if game.enemies.first?.action == .recover { break }
        }
        let low = try XCTUnwrap(game.enemies.first)
        XCTAssertLessThan(low.placement.y, high)
        XCTAssertLessThan(low.x, game.player.x)
        XCTAssertTrue(low.vulnerable)
        XCTAssertEqual(game.player.health, 100)
        XCTAssertEqual(game.score, 0)
        XCTAssertEqual(game.kills, 0)
    }

    func testReflectingAnEmberAwardsOneDuelVictoryOnlyWhenItReturns() throws {
        var game = try incomingEmber()
        var reflections = 0, victories = 0
        var rewards: [Int] = []
        for tick in 0..<130 {
            game.step(GameInput(attack: tick == 0))
            for event in game.events {
                switch event {
                case .battle(.reflect, targetID: 0):
                    reflections += 1
                    let ember = try XCTUnwrap(game.enemies.first?.ember)
                    XCTAssertTrue(ember.reflected)
                    XCTAssertGreaterThan(ember.speed, 0)
                    XCTAssertEqual(game.kills, 0)
                case .killed(0, _, _, let valor): rewards.append(valor)
                case .duelKilled: victories += 1
                default: break
                }
            }
        }
        XCTAssertEqual(reflections, 1)
        XCTAssertEqual(victories, 1)
        XCTAssertEqual(rewards.count, 1)
        XCTAssertGreaterThan(game.score, 0)
        XCTAssertEqual(game.score, rewards.first)
        XCTAssertEqual(game.kills, 1)
        XCTAssertEqual(game.player.health, 100)
        XCTAssertTrue(game.enemies.isEmpty)
    }

    func testJumpClearsEmberButBackwardsSwingDoesNotReflectIt() throws {
        let approach = try incomingEmber()
        var dodge = approach
        var backwards = approach
        for tick in 0..<55 {
            dodge.step(GameInput(jump: tick == 8))
            backwards.step(GameInput(move: tick == 0 ? -1 : 0, attack: tick == 0))
            XCTAssertFalse(dodge.events.contains(.battle(.reflect, targetID: 0)))
            XCTAssertFalse(backwards.events.contains(.battle(.reflect, targetID: 0)))
        }
        XCTAssertEqual(dodge.player.health, 100)
        XCTAssertEqual(dodge.kills, 0)
        XCTAssertLessThan(backwards.player.health, 100)
        XCTAssertNil(backwards.enemies.first?.ember)
    }

    func testMageDrillEndsOnReflectionAndDoesNotGrantProgress() throws {
        var game = try incomingEmber(practice: true)
        for tick in 0..<110 {
            game.step(GameInput(attack: tick == 0))
            for case .progress in game.events { XCTFail("Drills cannot pay out kingdom progress") }
            if game.journey.practiceComplete { break }
        }
        XCTAssertTrue(game.journey.practiceComplete)
        XCTAssertEqual(game.score, 0)
        XCTAssertEqual(game.kills, 1)
        XCTAssertTrue(game.pickups.isEmpty)
        XCTAssertNil(game.endReason)
        XCTAssertNil(game.fire)
        XCTAssertFalse(game.revive())
        let stoppedAt = game.tick
        game.step(GameInput(move: 1))
        XCTAssertEqual(game.tick, stoppedAt)
        XCTAssertTrue(game.events.isEmpty)
    }
}
