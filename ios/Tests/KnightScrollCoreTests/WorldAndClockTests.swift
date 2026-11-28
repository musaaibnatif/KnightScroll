import XCTest
@testable import KnightScrollCore

final class WorldAndClockTests: XCTestCase {
    func testWorldIsAContinuousRoadWithSupportedEnemiesAndGuardedChests() {
        var kinds: Set<SectionKind> = []
        var pickups: Set<PickupKind> = []
        var ordinaryChests = 0
        for seed in [UInt64(0), 7, .max] {
            let world = WorldGenerator(seed: seed)
            var ids: Set<Int> = []
            var previousEnd = 0.0
            for index in 0..<256 {
                let section = world.section(at: index)
                kinds.insert(section.kind)
                XCTAssertEqual(section.surfaces.count, 1)
                let floor = section.surfaces[0]
                XCTAssertFalse(floor.oneWay)
                XCTAssertEqual(floor.y, 0)
                XCTAssertEqual(floor.startX, previousEnd)
                XCTAssertEqual(floor.endX, Double(index + 1) * 1_500)
                for enemy in section.enemies {
                    XCTAssertTrue(ids.insert(enemy.id).inserted)
                    XCTAssertTrue((floor.startX..<floor.endX).contains(enemy.x))
                    XCTAssertEqual(enemy.y, floor.y)
                    XCTAssertEqual(enemy.tier, min(5, Int((enemy.x - 100) / 10_000)))
                }
                if let chest = section.chest {
                    XCTAssertTrue(ids.insert(chest.id).inserted)
                    if let guardID = chest.guardID {
                        XCTAssertEqual(section.kind, .guardedChest)
                        XCTAssertTrue(section.enemies.contains { $0.id == guardID && $0.isElite })
                    } else {
                        ordinaryChests += 1
                        XCTAssertGreaterThanOrEqual(index, 5)
                        XCTAssertNotEqual(section.kind, .guardedChest)
                        XCTAssertNil(section.pickup)
                    }
                    XCTAssertTrue((floor.startX..<floor.endX).contains(chest.x))
                }
                if let pickup = section.pickup {
                    XCTAssertTrue(ids.insert(pickup.id).inserted)
                    XCTAssertTrue(section.enemies.isEmpty)
                    XCTAssertTrue((floor.startX..<floor.endX).contains(pickup.x))
                    pickups.insert(pickup.kind)
                }
                previousEnd = floor.endX
            }
        }
        XCTAssertEqual(kinds, Set(SectionKind.allCases))
        XCTAssertEqual(pickups, Set(PickupKind.allCases))
        XCTAssertGreaterThan(ordinaryChests, 0)
    }

    func testTeachesEachFormationBeforeTheFirstCombinedPatrol() {
        let world = WorldGenerator(seed: 7)
        let intro = (0..<5).map(world.section)
        XCTAssertEqual(intro.map(\.kind), [.duel, .cleave, .elite, .guardedChest, .relief])
        XCTAssertEqual(intro[0].enemies.count, 1)
        XCTAssertEqual(intro[0].enemies[0].id, 0)
        XCTAssertFalse(intro[0].enemies[0].isElite)
        XCTAssertEqual(intro[1].enemies.count, 2)
        XCTAssertTrue(intro[1].enemies.allSatisfy { !$0.isElite })
        XCTAssertLessThan(intro[1].enemies[1].x - intro[1].enemies[0].x, 60)
        XCTAssertEqual(intro[2].enemies.filter(\.isElite).count, 1)
        XCTAssertNotNil(intro[3].chest)
        XCTAssertNotNil(intro[4].pickup)
        XCTAssertEqual(intro, (0..<5).map(WorldGenerator(seed: 7, order: .fixed).section))
    }

    func testSectionCanBeRegeneratedInAnyOrder() {
        let world = WorldGenerator(seed: 7)
        let same = WorldGenerator(seed: 7)
        let sections = (0..<100).map(world.section)
        XCTAssertEqual(Array(sections.reversed()), (0..<100).reversed().map(same.section))
        XCTAssertNotEqual(sections, (0..<100).map(WorldGenerator(seed: 9).section))
    }

    func testOrderArmsVarySequenceButMatchContentAndDifficultyWithinEachBlock() {
        struct EnemyProfile: Hashable {
            let offset: Double
            let tier: Int
            let elite: Bool
        }
        struct EncounterProfile: Hashable {
            let kind: SectionKind
            let enemies: [EnemyProfile]
            let pickup: PickupKind?
            let pickupOffset: Double?
            let chestOffset: Double?

            init(_ section: WorldSection) {
                let start = Double(section.index) * WorldGenerator.sectionWidth
                kind = section.kind
                enemies = section.enemies.map { EnemyProfile(offset: $0.x - start, tier: $0.tier, elite: $0.isElite) }
                pickup = section.pickup?.kind
                pickupOffset = section.pickup.map { $0.x - start }
                chestOffset = section.chest.map { $0.x - start }
            }
        }

        for seed: UInt64 in [0, 7, .max] {
            let fixed = WorldGenerator(seed: seed, order: .fixed)
            let varied = WorldGenerator(seed: seed, order: .varied)
            var changed = false
            for blockStart in stride(from: 5, to: 180, by: 7) {
                let block = blockStart..<(blockStart + 7)
                let fixedProfiles = block.map { EncounterProfile(fixed.section(at: $0)) }
                let variedProfiles = block.map { EncounterProfile(varied.section(at: $0)) }
                XCTAssertEqual(fixedProfiles.filter { $0.kind == .relief }.count, 2)
                XCTAssertEqual(fixedProfiles.map { $0.kind == .relief }, variedProfiles.map { $0.kind == .relief })
                func counts(_ profiles: [EncounterProfile]) -> [EncounterProfile: Int] {
                    Dictionary(grouping: profiles, by: { $0 }).mapValues(\.count)
                }
                XCTAssertEqual(counts(fixedProfiles), counts(variedProfiles))
                if fixedProfiles.map(\.kind) != variedProfiles.map(\.kind) { changed = true }
            }
            XCTAssertTrue(changed)
        }
    }

    func testClockRunsAtOneRateAcrossRefreshRates() {
        func replay(at rate: Int) -> GameSession {
            var clock = SimulationClock()
            var session = GameSession(seed: 7)
            for frame in 0...(rate * 4) {
                let steps = clock.steps(at: Double(frame) / Double(rate))
                for _ in 0..<steps {
                    session.step(GameInput(move: session.tick < 74 ? 1 : 0,
                                           jump: session.tick == 40,
                                           attack: session.tick >= 80 && session.tick % 18 == 0))
                }
            }
            return session
        }
        let normal = replay(at: 60)
        let fast = replay(at: 120)
        XCTAssertEqual(normal.tick, 240)
        XCTAssertEqual(normal.tick, fast.tick)
        XCTAssertEqual(normal.player, fast.player)
        XCTAssertEqual(normal.enemies, fast.enemies)
        XCTAssertEqual(normal.distance, fast.distance)
        XCTAssertEqual(normal.score, fast.score)
        XCTAssertEqual(normal.endReason, fast.endReason)
    }

    func testClockBoundsStallsAndDoesNotCatchUpAfterPause() {
        var clock = SimulationClock()
        XCTAssertEqual(clock.steps(at: 0), 0)
        XCTAssertEqual(clock.steps(at: 8), 5)
        clock.reset()
        XCTAssertEqual(clock.steps(at: 300), 0)
        XCTAssertEqual(clock.steps(at: 300 + 1.0 / 60.0), 1)
    }
}
