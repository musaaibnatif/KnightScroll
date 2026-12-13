import Foundation
import XCTest
@testable import KnightScrollCore

final class KnightEffectEventsTests: XCTestCase {
    private struct Run {
        var game: GameSession
        var marks = KnightEffectEvents()

        init(_ enemies: [Fighter] = [], plan: RoadPlan = RoadPlan()) throws {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            let data = try Data(contentsOf: root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json"))
            game = GameSession(seed: 19, frames: try ActorFrames(data: data), plan: plan)
            game.enemies = enemies
        }

        mutating func step(move: Double = 0, jump: Bool = false, attack: Bool = false) {
            let grounded = game.player.grounded
            game.step(GameInput(move: move, jump: jump, attack: attack))
            marks.record(game, wasGrounded: grounded)
        }
    }

    func testQueuedJumpPreservesLandingBetweenDraws() throws {
        var run = try Run()
        for tick in 1...46 {
            run.step(move: 1, jump: tick == 1 || tick == 27)
            if tick < 29 { XCTAssertNil(run.marks.landing) }
            if tick == 30 { XCTAssertFalse(run.game.player.grounded) }
        }
        XCTAssertEqual(run.marks.landing, .init(tick: 29, x: 390, y: 0, facing: 1))
        XCTAssertEqual(run.game.player.x, 560)
        XCTAssertGreaterThan(run.game.player.y, 70)
    }

    func testFerryLandingStaysOnDeckAsKnightRunsAndJumps() throws {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for fire in 1...Kingdom.supplyCap { town.apply(.fire(index: fire, district: .wall)) }
        XCTAssertTrue(town.build(.ferry))
        var run = try Run(plan: RoadPlan(kingdom: town))
        run.game.player.x = RoadState.firstPost
        run.step(move: -1, jump: true)
        for _ in 0..<55 where run.marks.landing == nil { run.step() }
        let first = try XCTUnwrap(run.marks.landing)
        let deck = try XCTUnwrap(run.game.road.deck)
        XCTAssertTrue(run.game.road.onFerry)
        XCTAssertEqual(first.y, deck.y)
        for i in 0..<10 { run.step(move: 1, jump: i == 4) }
        let mark = try XCTUnwrap(run.marks.landing)
        let moved = try XCTUnwrap(run.game.road.deck)
        XCTAssertGreaterThan(moved.startX, deck.startX)
        XCTAssertEqual(first.tick, mark.tick)
        XCTAssertEqual(first.x - deck.startX, mark.x - moved.startX)
        XCTAssertNotEqual(mark.x, run.game.player.x)
        XCTAssertEqual(mark.y, moved.y)
    }

    func testGuardSparkUsesStruckEnemyAndIgnoresFrontalBlock() throws {
        let sentry = Fighter(id: 24, x: 160, role: .sentry)
        var front = try Run([sentry])
        var falling = front
        for tick in 1...38 {
            front.step(attack: tick == 1)
            falling.step(jump: tick == 1, attack: tick == 16)
        }
        XCTAssertNil(front.marks.guardBreak)
        XCTAssertNil(front.marks.impact)
        XCTAssertEqual(falling.marks.guardBreak, .init(tick: 22, x: 160, y: 16 * sentry.visualScale, facing: 1))
        XCTAssertNil(falling.marks.meleeKill)
        XCTAssertNil(falling.marks.impact)
    }

    func testMeleeAfterimageRetainsStrikePoseAndHeadingThroughReversal() throws {
        for tick in [7, 12] {
            var run = try Run()
            for i in 1...24 {
                if i == tick { run.game.enemies = [Fighter(id: 24, x: 160, training: true)] }
                run.step(move: i >= 23 ? -1 : 0, attack: i == 1)
            }
            XCTAssertEqual(run.marks.meleeKill, .init(tick: tick, x: 100, y: 0, facing: 1, frame: tick == 7 ? 1 : 2))
            XCTAssertEqual(run.game.player.facing, -1)
            XCTAssertNil(run.marks.impact)
        }
    }

    func testReturningEmberCanFinishMageAlreadyHitDuringSameSwing() throws {
        for delay in 0...1 {
            var run = try Run([Fighter(id: 24, x: 160, role: .mage)])
            for i in 1...6 { run.step(attack: i == 1) }
            run.game.enemies[0].ember = Ember(x: 130 - 10 * Double(delay), y: 41, speed: 10, reflected: true)
            for _ in 0...delay { run.step() }
            XCTAssertEqual(run.game.kills, 1)
            XCTAssertEqual(run.game.player.action, .strike)
            XCTAssertNil(run.marks.meleeKill)
            XCTAssertEqual(run.marks.impact, .init(tick: 7 + delay, x: 160, y: 41, facing: 1))
        }
    }

    func testTradeMarksOnlyOutgoingDamageWhenHitPoseReplacesSwing() throws {
        var enemy = Fighter(id: 24, x: 140, tier: 4)
        enemy.noticed = true
        var trade = try Run([enemy])
        var incoming = trade
        for tick in 1...39 {
            trade.step(attack: tick == 33)
            incoming.step()
        }
        XCTAssertEqual(trade.game.player.action, .hit)
        XCTAssertEqual(incoming.game.player.action, .hit)
        XCTAssertEqual(trade.marks.impact, .init(tick: 39, x: 140, y: 16 * enemy.visualScale, facing: 1))
        XCTAssertNil(trade.marks.meleeKill)
        XCTAssertNil(incoming.marks.impact)
    }

    func testDeathClearsPendingMarksBeforeRevival() throws {
        var run = try Run([Fighter(id: 24, x: 160, training: true)])
        for i in 1...32 { run.step(jump: i == 1, attack: i == 16) }
        XCTAssertNotNil(run.marks.landing)
        XCTAssertNotNil(run.marks.meleeKill)
        run.game.player.health = 1
        var enemy = Fighter(id: 25, x: 140)
        enemy.noticed = true
        run.game.enemies = [enemy]
        for _ in 0..<45 { run.step() }
        XCTAssertEqual(run.game.endReason, .defeated)
        XCTAssertNil(run.marks.landing)
        XCTAssertNil(run.marks.meleeKill)
        XCTAssertNil(run.marks.guardBreak)
        XCTAssertNil(run.marks.impact)
        XCTAssertTrue(run.game.revive())
        run.step()
        XCTAssertNil(run.marks.landing)
        XCTAssertNil(run.marks.meleeKill)
    }
}
