import XCTest
@testable import KnightScrollCore

final class WorldAndClockTests: XCTestCase {
    func testGeneratedSectionsHaveTraversableSeamsAndSupportedSpawns() {
        var kinds: Set<SectionKind> = []
        for seed in [UInt64(0), 7, .max] {
            let world = WorldGenerator(seed: seed)
            var previousEnd = 0.0
            var enemyIDs: Set<Int> = []
            for index in 0..<256 {
                let section = world.section(at: index)
                kinds.insert(section.kind)
                let floor = section.surfaces.filter { !$0.oneWay }
                XCTAssertEqual(floor.first?.startX, previousEnd)
                XCTAssertEqual(floor.last?.endX, Double(index + 1) * WorldGenerator.sectionWidth)
                for (left, right) in zip(floor, floor.dropFirst()) {
                    XCTAssertGreaterThan(right.startX, left.endX)
                    XCTAssertLessThanOrEqual(right.startX - left.endX, 76)
                }
                for spawn in section.enemies {
                    XCTAssertTrue(enemyIDs.insert(spawn.id).inserted)
                    XCTAssertTrue(floor.contains { ($0.startX...$0.endX).contains(spawn.x) && $0.y == spawn.y })
                }
                previousEnd = floor.last!.endX
            }
        }
        XCTAssertEqual(kinds, Set(SectionKind.allCases))
    }

    func testSeedAndSectionIndexAreSufficientToRepeatTerrain() {
        let standard = WorldGenerator(seed: 7)
        let gentle = WorldGenerator(seed: 7, opening: .gentle)
        let newRoute = WorldGenerator(seed: 12)
        let indices = Array((0..<100).reversed())
        XCTAssertEqual(indices.map(standard.section), indices.map(gentle.section))
        XCTAssertEqual(standard.section(at: 0), newRoute.section(at: 0))
        XCTAssertNotEqual(indices.map(standard.section), indices.map(newRoute.section))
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
