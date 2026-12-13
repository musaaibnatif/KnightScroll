import Foundation
import XCTest
@testable import KnightScrollCore

final class JourneyTests: XCTestCase {
    func testCaptainOffersAnAlternativeWhenOnlyOneTechniqueRemains() {
        var game = GameSession(seed: 31, plan: RoadPlan())
        game.techniques = [.falcon, .ironOath]
        game.fire = FireOffer(index: 3, district: .wall, held: game.techniques, health: 100,
                              seed: 31, reserved: nil, defeatedCaptain: true)
        XCTAssertEqual(game.fire?.techniques, [.reaper])
        XCTAssertFalse(game.chooseFire(.reaper, replacing: .falcon, shield: true))
        XCTAssertTrue(game.chooseFire(nil, shield: true))
        XCTAssertEqual(game.buffTicks[.shield], 600)
        XCTAssertFalse(game.chooseFire(nil, shield: true))
        XCTAssertEqual(game.techniques, [.falcon, .ironOath])
    }

    func testWatchfireFreezesActionAndKeepsChoicesIndependentOfDrops() throws {
        let plan = RoadPlan(reserved: .falcon)
        var game = GameSession(seed: 9, plan: plan)
        XCTAssertTrue(game.equipStartingShield())
        game.player.health = 78
        game.player.x = 6_100
        game.step(GameInput())
        let offer = try XCTUnwrap(game.fire)
        XCTAssertEqual(offer.techniques, [.falcon])
        XCTAssertTrue(offer.recover)
        let shield = game.buffTicks[.shield]
        for _ in 0..<600 { game.step(GameInput(move: 1, jump: true, attack: true)) }
        XCTAssertEqual(game.tick, 1)
        XCTAssertEqual(game.fire, offer)
        XCTAssertEqual(game.buffTicks[.shield], shield)
        XCTAssertFalse(game.chooseFire(.reaper))
        XCTAssertFalse(game.chooseFire(.falcon, heal: true))
        XCTAssertTrue(game.chooseFire(nil, heal: true))
        XCTAssertEqual(game.player.health, 100)
        XCTAssertFalse(game.chooseFire(.falcon))
        game.step(GameInput())
        XCTAssertNil(game.fire)
        XCTAssertEqual(game.journey.fires, 1)
        XCTAssertFalse(game.events.contains(.progress(.fire(index: 1, district: .wall))))
    }

    func testOnlyAValidSwapLeavesTheFireAndReviveKeepsSkills() throws {
        var game = GameSession(seed: 33, plan: RoadPlan())
        game.player.x = 6_100
        game.step(GameInput())
        let a = try XCTUnwrap(game.fire?.techniques.first)
        XCTAssertTrue(game.chooseFire(a))
        game.player.x = 15_100
        game.step(GameInput())
        let b = try XCTUnwrap(game.fire?.techniques.first)
        XCTAssertTrue(game.chooseFire(b))
        XCTAssertNotEqual(a, b)
        game.player.x = 24_100
        game.step(GameInput())
        let c = try XCTUnwrap(game.fire?.techniques.first)
        XCTAssertEqual(game.fire?.index, 3)
        XCTAssertFalse(game.chooseFire(c))
        XCTAssertFalse(game.chooseFire(c, replacing: c))
        XCTAssertTrue(game.chooseFire(c, replacing: a))
        XCTAssertEqual(game.techniques, [c, b])
        game.player.health = 1
        game.enemies = [Fighter(id: 128, x: game.player.x + 36)]
        for _ in 0..<500 where game.endReason == nil { game.step(GameInput()) }
        XCTAssertTrue(game.revive())
        XCTAssertEqual(game.techniques, [c, b])
        XCTAssertEqual(game.journey.nextFireMeters, 600)
        XCTAssertFalse(game.revive())
    }

    func testTrainingYardCannotGrantProgressEvenAtVictory() {
        for technique in [Technique?.none, .falcon, .reaper, .ironOath] {
            var game = GameSession(seed: 0, plan: RoadPlan(reserved: technique, practice: true))
            for _ in 0..<1_000 where !game.journey.practiceComplete && game.endReason == nil {
                game.step(GameInput(move: 1, attack: true))
                XCTAssertFalse(game.events.contains { if case .progress = $0 { return true }; return false })
            }
            XCTAssertFalse(game.revive())
            XCTAssertNil(game.fire)
            XCTAssertEqual(game.journey.fires, 0)
        }
    }

    func testRepeatedDistrictCyclingIsBoundedAndAllThreeRestore() throws {
        var game = GameSession(seed: .max, plan: RoadPlan())
        var kingdom = Kingdom()
        kingdom.beginMarch()
        for number in 1...300 {
            game.player.x = Double(Journey.fireMeters(number)) * GameSession.pointsPerMeter + GameSession.startX
            game.step(GameInput())
            for case .progress(let event) in game.events { kingdom.apply(event) }
            XCTAssertEqual(game.fire?.index, number)
            XCTAssertTrue(game.chooseFire(nil))
            XCTAssertLessThanOrEqual(game.sections.count, 3)
            XCTAssertLessThanOrEqual(game.enemies.count, 12)
        }
        XCTAssertEqual(kingdom.fires, 300)
        XCTAssertEqual(kingdom.seals, Cosmetic.collection.count)
        XCTAssertEqual(kingdom.lifetimeSupplies, 14)
        XCTAssertEqual(kingdom.restored, Set(District.allCases))
    }

    func testJumpDuringHeldSwingCanBoardAtPier() {
        var kingdom = Kingdom()
        kingdom.beginMarch()
        kingdom.apply(.rescue)
        XCTAssertTrue(kingdom.build(.ferry))
        var game = GameSession(seed: 9, plan: RoadPlan(kingdom: kingdom))
        game.player.x = RoadState.firstPost
        game.step(GameInput(attack: true))
        game.step(GameInput(move: -1, jump: true, attack: true))
        XCTAssertTrue(game.road.onFerry)
    }
}
