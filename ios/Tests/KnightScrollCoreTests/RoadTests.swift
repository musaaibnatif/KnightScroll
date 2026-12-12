import Foundation
import XCTest
@testable import KnightScrollCore

final class RoadTests: XCTestCase {
    private func town(_ projects: [Project] = Project.allCases, restored: Bool = false) -> Kingdom {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for i in 1...12 {
            if restored {
                town.apply(.fire(index: i, district: District.allCases[((i - 1) / 3) % 3]))
            } else {
                town.beginMarch()
                town.apply(.crossing)
            }
        }
        for project in projects { XCTAssertTrue(town.build(project)) }
        return town
    }

    private func session(_ plan: RoadPlan) throws -> GameSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json"))
        return GameSession(seed: 42, frames: try ActorFrames(data: data), plan: plan)
    }

    func testTenThousandSeededLayoutsHaveContinuousRoutesAndSupportedSpawns() {
        let realms = [Kingdom(), town([.bridge]), town([.ferry]), town(), town(restored: true)]
        for seed in UInt64(0)..<10_000 {
            let variant = Int(seed % 7)
            let plan = RoadPlan(kingdom: realms[min(variant, 4)],
                                district: District.allCases[Int(seed % 3)],
                                charter: variant == 5 ? .highRoad : (variant == 6 ? .riverGuard : nil),
                                opening: Opening.next(seed: seed, excluding: nil))
            let world = WorldGenerator(seed: seed, plan: plan)
            var ids = Set<Int>()
            var rooms = Set<String>()
            for index in 0..<RoadState.sectionsPerDistrict {
                let section = world.section(at: index)
                // A complete ground lane and sufficient headroom guarantee an exit
                // independent of jumps, optional projects, buffs and branch rolls.
                let start = Double(index) * WorldGenerator.sectionWidth
                let end = start + WorldGenerator.sectionWidth
                guard section.surfaces.contains(Surface(startX: start, endX: end, y: 0, oneWay: false)),
                      section.ceiling.map({ $0.y >= 100 }) ?? true,
                      section.surfaces.allSatisfy({ $0.startX < $0.endX && $0.startX >= start && $0.endX <= end })
                else { return XCTFail("Road blocked at seed \(seed), section \(index)") }
                func supported(_ x: Double, _ y: Double) -> Bool {
                    section.surfaces.contains { $0.startX <= x && $0.endX >= x && $0.y == y }
                }
                for enemy in section.enemies {
                    guard ids.insert(enemy.id).inserted, !RoadState().isDeckEnemy(enemy.id),
                          supported(enemy.x, enemy.y) else { return XCTFail("Invalid spawn \(enemy)") }
                }
                if let chest = section.chest {
                    guard ids.insert(chest.id).inserted, supported(chest.x, chest.y),
                          chest.guardID.map({ id in section.enemies.contains { $0.id == id && $0.isElite } }) ?? true
                    else { return XCTFail("Unreachable chest \(chest)") }
                }
                if let pickup = section.pickup {
                    guard ids.insert(pickup.id).inserted, supported(pickup.x, pickup.y)
                    else { return XCTFail("Unsupported pickup \(pickup)") }
                }
                if (11...14).contains(index), let title = section.room?.title { rooms.insert(title) }
            }
            guard rooms.count == 4 else { return XCTFail("Missing room family at \(seed)") }
        }
    }

    func testRetryRegeneratesTheIdenticalRoadAndNewMarchChangesOpening() throws {
        let old = RoadPlan(kingdom: town([.bridge]), opening: .ramp)
        let copy = try JSONDecoder().decode(RoadPlan.self, from: JSONEncoder().encode(old))
        let first = WorldGenerator(seed: .max, plan: old)
        let retry = WorldGenerator(seed: .max, plan: copy)
        for index in (0..<128).reversed() {
            XCTAssertEqual(first.section(at: index), retry.section(at: index))
        }
        for seed in UInt64(0)..<100 {
            for previous in Opening.allCases {
                XCTAssertNotEqual(Opening.next(seed: seed, excluding: previous), previous)
            }
        }
        XCTAssertEqual([0, 1, 2, 3].map(old.district(at:)), [.wall, .gatehouse, .crypt, .wall])
        XCTAssertTrue(old.isRestored(at: 3))
    }

    func testUpgradedBridgeAndMissedSpanTakeDifferentExitsWithoutBuffs() throws {
        let plan = RoadPlan(kingdom: town([.bridge]))
        for jumps in [[1_760, 2_100, 2_620], [1_760, 2_100], []] {
            var game = try session(plan)
            var awards: [KingdomEvent] = []
            for _ in 0..<450 {
                game.step(GameInput(move: 1, jump: jumps.contains(Int(game.player.x))))
                for case .progress(let grant) in game.events { awards.append(grant) }
                if game.journey.crossed { break }
            }
            XCTAssertTrue(game.journey.crossed)
            XCTAssertEqual(awards.filter { $0 == .crossing }.count, 1)
            if jumps.count == 3 {
                XCTAssertEqual(game.road.crossing, .bridge)
                XCTAssertEqual(game.player.y, 108)
                XCTAssertEqual(game.buffTicks[.speed], 600)
                XCTAssertTrue(awards.contains(.job(.bridge)))
            } else {
                XCTAssertEqual(game.road.crossing, .street)
                XCTAssertEqual(game.player.y, 0)
                XCTAssertNil(game.buffTicks[.speed])
                XCTAssertFalse(awards.contains(.job(.bridge)))
            }
            // Retreat and recross. The original lane's reward must remain final.
            for i in 0..<40 {
                game.step(GameInput(move: i < 20 ? -1 : 1))
                XCTAssertFalse(game.events.contains(.progress(.crossing)))
                XCTAssertFalse(game.events.contains(.progress(.job(.bridge))))
            }
        }
    }

    func testFerryCarriesPlayerAndDeckEnemiesAcrossBothTrips() throws {
        let plan = RoadPlan(kingdom: town(), charter: .riverGuard)
        var game = try session(plan)
        for (number, post) in [RoadState.firstPost, RoadState.secondPost].enumerated() {
            while game.player.x < post && game.tick < 3_000 && game.endReason == nil {
                if game.fire != nil { XCTAssertTrue(game.chooseFire(nil)) }
                let elite = game.enemies.contains { $0.isElite && $0.health > 0 && abs($0.x - game.player.x) < 100 }
                game.step(GameInput(move: 1, attack: elite))
            }
            XCTAssertEqual(game.player.x, post, accuracy: 16)
            // Reversing alone is still a normal retreat.
            game.step(GameInput(move: -1))
            XCTAssertFalse(game.road.onFerry)
            game.step(GameInput(move: -1, jump: true))
            XCTAssertTrue(game.road.onFerry)
            var observed = Set<Int>()
            var landed = false
            var missedCargo = false
            for _ in 0..<750 {
                let deckFoes = game.enemies.filter { game.road.isDeckEnemy($0.id) && $0.health > 0 }
                observed.formUnion(deckFoes.map(\.id))
                var axis = 0.0
                if let enemy = deckFoes.first {
                    let delta = enemy.x - game.player.x
                    if abs(delta) > 86 || Double(game.player.facing) * delta < 0 { axis = delta < 0 ? -1 : 1 }
                }
                game.step(GameInput(move: axis, attack: !deckFoes.isEmpty))
                if game.events.contains(.progress(.ferryMissed)) { missedCargo = true }
                if game.road.lastDeck != nil {
                    XCTAssertEqual(game.road.lastDeck, number + 1)
                    landed = true
                    break
                }
                guard let deck = game.road.deck else { return XCTFail("Missing ferry") }
                XCTAssertTrue((deck.startX...deck.endX).contains(game.player.x))
                XCTAssertFalse(game.road.canInteract(with: 8))
                for enemy in game.enemies where game.road.isDeckEnemy(enemy.id) {
                    XCTAssertTrue((deck.startX...deck.endX).contains(enemy.x))
                    XCTAssertEqual(enemy.y, deck.y)
                }
            }
            XCTAssertEqual(observed, number == 0 ? [14] : [62, 63])
            XCTAssertTrue(landed)
            XCTAssertFalse(missedCargo)
            XCTAssertFalse(game.road.onFerry)
            XCTAssertTrue(game.road.canInteract(with: 8))
            XCTAssertFalse(game.enemies.contains { game.road.isDeckEnemy($0.id) })
            if number == 0 {
                XCTAssertEqual(game.road.crossing, .ferry)
                XCTAssertEqual(game.buffTicks[.shield], 600)
                XCTAssertTrue(game.journey.firstDeck)
                XCTAssertTrue(game.journey.parcel)
            } else {
                XCTAssertTrue(game.journey.secondDeck)
            }
            game.step(GameInput())
            XCTAssertNil(game.road.lastDeck)
        }
        var recorded: [KingdomEvent] = []
        for _ in 0..<3_000 {
            if game.endReason != nil || game.journey.fires == 3 { break }
            if game.fire != nil {
                XCTAssertTrue(game.chooseFire(nil, heal: game.player.health < 100))
            }
            let elite = game.enemies.contains { $0.isElite && $0.health > 0 && abs($0.x - game.player.x) < 100 }
            game.step(GameInput(move: 1, attack: elite))
            for case .progress(let event) in game.events { recorded.append(event) }
        }
        XCTAssertTrue(game.journey.charterWon)
        XCTAssertTrue(recorded.contains(.banner(Banner(district: .wall, charter: .riverGuard))))
        XCTAssertTrue(recorded.contains(.delivery))
    }

    func testFerryRetreatCannotRespawnOrAwardCargo() throws {
        var game = try session(RoadPlan(kingdom: town([.ferry])))
        game.player.x = RoadState.firstPost + 100
        game.step(GameInput(move: -1, jump: true))
        for _ in 0..<110 { game.step(GameInput(move: 1)) }
        XCTAssertTrue(game.road.onFerry)
        game.step(GameInput(move: 1, jump: true))
        XCTAssertFalse(game.road.onFerry)
        XCTAssertNil(game.road.lastDeck)
        XCTAssertTrue(game.player.y >= 0)
        for _ in 0..<55 { game.step(GameInput(move: -1)) }
        game.step(GameInput(move: -1, jump: true))
        XCTAssertFalse(game.road.onFerry)
        XCTAssertNil(game.buffTicks[.shield])
    }

    func testReviveKeepsSupportedFootingOnTheBridgeAndFerry() throws {
        let plan = RoadPlan(kingdom: town())
        var game = try session(plan)
        game.player.x = RoadState.firstPost
        game.step(GameInput(move: 1, jump: true))
        for _ in 0..<30 { game.step(GameInput(move: 1)) }
        let landing = game.player.x
        game.step(GameInput(move: 1, jump: true))
        game.road.revive(&game.player)
        XCTAssertEqual(game.player.y, 54)
        XCTAssertEqual(game.player.x, landing)
        XCTAssertTrue(game.player.grounded)
        var ferry = try session(plan)
        ferry.player.x = RoadState.firstPost
        ferry.step(GameInput(move: -1, jump: true))
        for _ in 0..<65 { ferry.step(GameInput()) }
        ferry.step(GameInput(jump: true))
        let current = try XCTUnwrap(ferry.road.deck)
        ferry.road.revive(&ferry.player)
        XCTAssertEqual(ferry.player.y, current.y)
        XCTAssertTrue((current.startX...current.endX).contains(ferry.player.x))
    }

    func testCryptCeilingsAndDynamicGateExit() throws {
        let plan = RoadPlan(kingdom: town(restored: true), district: .crypt)
        let world = WorldGenerator(seed: 42, plan: plan)
        let roof = try XCTUnwrap((11...14).compactMap { world.section(at: $0).ceiling }.first)
        var game = try session(plan)
        game.player.x = roof.startX + 80
        var peak = 0.0
        for i in 0..<32 {
            if game.fire != nil { XCTAssertTrue(game.chooseFire(nil)) }
            game.step(GameInput(jump: i == 0))
            peak = max(peak, game.player.y)
        }
        XCTAssertGreaterThan(peak, 0)
        XCTAssertLessThanOrEqual(peak, roof.y - 92)
        var gate = try session(RoadPlan(kingdom: town(restored: true), district: .gatehouse))
        gate.player.x = 8_000
        XCTAssertNil(gate.road.exit)
        gate.road.unlockExit(districtIndex: 0)
        for _ in 0..<60 {
            if gate.fire != nil { XCTAssertTrue(gate.chooseFire(nil)) }
            gate.step(GameInput(move: 1, jump: [8_000, 8_270].contains(Int(gate.player.x))))
        }
        XCTAssertEqual(gate.player.y, 108)
        XCTAssertNotNil(gate.buffTicks[.shield])
    }

    func testHighRoadCharterCanBeFinishedWithNormalInputs() throws {
        let plan = RoadPlan(kingdom: town(), charter: .highRoad)
        var game = try session(plan)
        var triggers = [1_760.0, 2_100, 2_630, 22_655, 22_920]
        var recorded: [KingdomEvent] = []
        for _ in 0..<6_000 {
            if game.endReason != nil || game.journey.fires >= 3 { break }
            if game.fire != nil {
                XCTAssertTrue(game.chooseFire(nil, heal: game.player.health < 100))
            }
            let x = game.player.x
            let jump = triggers.first.map { x >= $0 } ?? false
            if jump { triggers.removeFirst() }
            let target = game.enemies.first {
                $0.health > 0 && ($0.id == 10 || $0.isElite) &&
                    abs($0.y - game.player.y) < 66 && abs($0.x - x) < 85
            }
            let axis: Double
            if let target, game.player.grounded {
                axis = Double(game.player.facing) * (target.x - x) < 0 ? -Double(game.player.facing) : 0
            } else {
                axis = 1
            }
            game.step(GameInput(move: axis, jump: jump, attack: target != nil))
            for case .progress(let event) in game.events { recorded.append(event) }
        }
        let banner = Banner(district: .wall, charter: .highRoad)
        XCTAssertTrue(game.journey.charterWon, "player = \(game.player.x), hp = \(game.player.health), events = \(recorded)")
        XCTAssertTrue(recorded.contains(.banner(banner)))
        XCTAssertTrue(recorded.contains(.delivery))
    }
}
