import Foundation
import XCTest
@testable import KnightScrollCore

final class CrossingTests: XCTestCase {
    private func town(_ projects: [Project]) -> Kingdom {
        var kingdom = Kingdom()
        kingdom.beginMarch()
        kingdom.apply(.rescue)
        for number in 1...Kingdom.supplyCap {
            kingdom.apply(.fire(index: number, district: .wall))
        }
        for project in projects { XCTAssertTrue(kingdom.build(project)) }
        return kingdom
    }

    private func march(_ projects: [Project], charter: Charter? = nil) throws -> GameSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json"))
        let plan = RoadPlan(kingdom: town(projects), charter: charter, simpleControls: true)
        var game = GameSession(seed: 42, frames: try ActorFrames(data: data), plan: plan)
        game.player.x = RoadState.firstPost - 5
        return game
    }

    func testOnlyRealChoicesPauseAndOnlyOneTapCounts() throws {
        for plan in [RoadPlan(simpleControls: true), RoadPlan(kingdom: town([.bridge, .ferry])),
                     RoadPlan(kingdom: town([.ferry]), practice: true, simpleControls: true)] {
            var game = GameSession(seed: 18, plan: plan)
            game.player.x = RoadState.firstPost
            XCTAssertTrue(game.crossingOptions.isEmpty)
            XCTAssertFalse(game.selectCrossing(.street))
        }

        var game = try march([.bridge])
        XCTAssertFalse(game.selectCrossing(.bridge))
        game.buffTicks[.speed] = 100
        game.step(GameInput(jump: true, attack: true))
        XCTAssertEqual(game.crossingOptions, [.bridge, .street])
        let knight = game.player
        let foes = game.enemies
        for _ in 0..<600 { game.step(GameInput(move: -1, jump: true, attack: true)) }
        XCTAssertEqual(game.tick, 1)
        XCTAssertEqual(game.buffTicks[.speed], 99)
        XCTAssertEqual(game.player, knight)
        XCTAssertEqual(game.enemies, foes)
        XCTAssertFalse(game.selectCrossing(.ferry))
        XCTAssertTrue(game.selectCrossing(.street))
        XCTAssertFalse(game.selectCrossing(.bridge))
        XCTAssertFalse(game.road.canInteract(with: 10))
        for _ in 0..<360 {
            game.step(GameInput(jump: game.player.grounded))
            XCTAssertTrue(game.crossingOptions.isEmpty)
            if game.journey.crossed { break }
        }
        XCTAssertEqual(game.road.crossing, .street)
        XCTAssertFalse(game.road.cleanBridge)
    }

    func testBridgeAssistWithAndWithoutSpeedAndAfterEarlyTap() throws {
        let start = try march([.bridge, .ferry])
        for ticks in [0, 1, 8, 35, 64, 90, 600] {
            var game = start
            if ticks > 0 { game.buffTicks[.speed] = ticks }
            game.step(GameInput(jump: ticks > 0))
            XCTAssertEqual(game.crossingOptions, [.bridge, .street, .ferry])
            XCTAssertTrue(game.selectCrossing(.bridge))
            XCTAssertFalse(game.road.canInteract(with: 8))
            XCTAssertFalse(game.road.canInteract(with: 9))
            var grants: [KingdomEvent] = []
            for _ in 0..<350 {
                game.step(GameInput())
                for case .progress(let event) in game.events { grants.append(event) }
                if game.journey.crossed { break }
            }
            XCTAssertEqual(game.road.crossing, .bridge, "Speed ticks = \(ticks)")
            XCTAssertEqual(grants.filter { $0 == .job(.bridge) }, [.job(.bridge)])
            XCTAssertEqual(game.buffTicks[.speed], GameSession.buffDuration)
        }
    }

    func testMistimedJumpCanDropToStreetWithoutBridgeGrant() throws {
        var game = try march([.bridge])
        game.step(GameInput())
        XCTAssertTrue(game.selectCrossing(.bridge))
        var jumped = false
        for _ in 0..<350 {
            let tooEarly = !jumped && game.player.x >= 2_510
            jumped = jumped || tooEarly
            game.step(GameInput(jump: tooEarly))
            XCTAssertFalse(game.events.contains(.progress(.job(.bridge))))
            if game.journey.crossed { break }
        }
        XCTAssertTrue(jumped)
        XCTAssertEqual(game.road.crossing, .street)
        XCTAssertEqual(game.player.y, 0)
        XCTAssertNil(game.buffTicks[.speed])
    }

    func testMissedFerryDoesNotClearDeckOrGrantMarketCargo() throws {
        var game = try march([.ferry, .market])
        game.step(GameInput())
        XCTAssertEqual(game.crossingOptions, [.street, .ferry])
        XCTAssertTrue(game.selectCrossing(.ferry))
        for _ in 0..<650 {
            game.step(GameInput())
            if game.journey.crossed { break }
        }
        XCTAssertEqual(game.road.crossing, .ferry)
        XCTAssertFalse(game.journey.firstDeck)
        XCTAssertFalse(game.journey.parcel)
        XCTAssertTrue(game.events.contains(.progress(.ferryMissed)))
        XCTAssertFalse(game.events.contains(.progress(.job(.ferry))))
        XCTAssertNil(game.buffTicks[.shield])
    }

    func testRiverGuardFerriesRequireDeckFightsAndResetNextDistrict() throws {
        var game = try march(Project.allCases, charter: .riverGuard)
        game.step(GameInput())
        for trip in 1...2 {
            if trip == 2 {
                game.player.x = RoadState.secondPost - 5
                game.step(GameInput())
                XCTAssertTrue(game.chooseFire(nil))
                XCTAssertEqual(game.crossingOptions, [.street, .ferry])
            }
            XCTAssertEqual(game.bannerRoute, .ferry)
            XCTAssertTrue(game.selectCrossing(.ferry))
            XCTAssertNil(game.bannerRoute)
            XCTAssertFalse(game.selectCrossing(.street))
            XCTAssertTrue(game.road.onFerry)
            var observed = Set<Int>()
            for _ in 0..<650 {
                for foe in game.enemies where game.road.isDeckEnemy(foe.id) { observed.insert(foe.id) }
                game.step(GameInput(attack: true))
                if !game.road.onFerry { break }
            }
            XCTAssertEqual(game.road.completedTrips, trip)
            XCTAssertEqual(observed, trip == 1 ? [14] : [62, 63])
            XCTAssertTrue(game.enemies.allSatisfy { !game.road.isDeckEnemy($0.id) })
            if trip == 1 {
                XCTAssertTrue(game.journey.firstDeck)
                XCTAssertTrue(game.journey.parcel)
                XCTAssertEqual(game.buffTicks[.shield], GameSession.buffDuration)
            } else {
                XCTAssertTrue(game.journey.secondDeck)
            }
        }
        for fire in [2, 3] {
            game.player.x = Double(Journey.fireMeters(fire)) * GameSession.pointsPerMeter + GameSession.startX
            game.step(GameInput())
            XCTAssertTrue(game.chooseFire(nil))
        }
        XCTAssertTrue(game.journey.charterWon)
        // The last deck swing may still be recovering after the fixture skips
        // the intervening district. Advance to the next actual decision.
        game.player.x = RoadState.districtWidth + RoadState.firstPost - 5
        for _ in 0..<60 where game.crossingOptions.isEmpty { game.step(GameInput()) }
        XCTAssertEqual(game.crossingOptions, [.bridge, .street, .ferry])
        XCTAssertNil(game.bannerRoute, "A completed charter must never steer the next district")
    }

    func testAutomaticFirePrioritizesReservationThenHealingThenFreeSlotsThenCaptainShield() throws {
        for (number, hp, held, captain, reserved, expectedSkill, heal, shield)
            in [(1, 63, [Technique](), false, Technique.falcon, Technique?.some(.falcon), false, false),
                (2, 60, [.ironOath], false, .reaper, nil, true, false),
                (2, 100, [.reaper], false, .reaper, nil, false, false),
                (3, 100, [.falcon, .reaper], true, .reaper, nil, false, true),
                (3, 100, [.falcon, .reaper], false, .reaper, nil, false, false)] {
            var game = GameSession(seed: 7, plan: RoadPlan(simpleControls: true))
            game.techniques = held
            game.player.health = hp
            let fire = FireOffer(index: number, district: .wall, held: held, health: hp, seed: 7,
                                 reserved: reserved, defeatedCaptain: captain)
            game.fire = fire
            let selection = fire.automaticChoice(reserved: reserved)
            let skill = number == 2 && hp == 100 ? fire.techniques.first : expectedSkill
            XCTAssertEqual(selection.technique, skill)
            XCTAssertEqual(selection.heal, heal)
            XCTAssertEqual(selection.shield, shield)
            XCTAssertTrue(game.chooseFire(selection.technique, heal: selection.heal, shield: selection.shield))
            XCTAssertFalse(game.chooseFire(nil))
            XCTAssertEqual(game.techniques, held + [skill].compactMap { $0 })
            XCTAssertEqual(game.player.health, heal ? hp + 25 : hp)
            XCTAssertEqual(game.buffTicks[.shield] != nil, shield)
        }
    }
}
