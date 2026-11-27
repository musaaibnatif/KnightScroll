import XCTest
@testable import KnightScrollCore

final class GameSessionTests: XCTestCase {
    private func walk(_ game: inout GameSession, to x: Double, avoidGaps: Bool = false) {
        for _ in 0..<30_000 {
            if game.endReason != nil || game.player.x >= x { return }
            var jump = false
            if avoidGaps && game.player.grounded && game.player.y == 0 {
                let floor = game.sections.flatMap(\.surfaces).filter { !$0.oneWay }
                if let support = floor.first(where: { $0.startX <= game.player.x && $0.endX >= game.player.x }) {
                    let nearEdge = (support.endX - game.player.x) < 28
                    jump = nearEdge && !floor.contains { $0.startX == support.endX }
                }
            }
            game.step(GameInput(move: 1, jump: jump))
        }
        XCTFail("Target was not reached within the tick budget")
    }

    func testGroundMovementJumpAndWorldOrigin() {
        var game = GameSession(seed: 99)
        for _ in 0..<100 { game.step(GameInput(move: -1)) }
        XCTAssertEqual(game.player.x, 0)
        XCTAssertEqual(game.player.health, 100)
        game.step(GameInput(move: 1, jump: true))
        var highest = game.player.y
        for _ in 0..<60 {
            // Holding a pressed edge repeatedly cannot grant an extra jump while airborne.
            game.step(GameInput(move: 1, jump: !game.player.grounded))
            highest = max(highest, game.player.y)
        }
        XCTAssertGreaterThanOrEqual(highest, 115)
        XCTAssertLessThan(highest, 130)
        XCTAssertEqual(game.player.y, 0)
        XCTAssertTrue(game.player.grounded)
        XCTAssertEqual(game.player.action, .run)
    }

    func testOneWayHighAndLowRoutesArePlayable() {
        var high = GameSession(seed: 51)
        walk(&high, to: 295)
        high.step(GameInput(move: 1, jump: true))
        walk(&high, to: 375)
        for _ in 0..<65 { high.step(GameInput()) }
        XCTAssertEqual(high.player.y, 56)
        XCTAssertTrue(high.player.grounded)
        high.step(GameInput(move: 1, jump: true))
        walk(&high, to: 510)
        for _ in 0..<65 { high.step(GameInput()) }
        XCTAssertEqual(high.player.y, 104)
        XCTAssertTrue(high.player.grounded)

        var low = GameSession(seed: 51)
        walk(&low, to: 510)
        XCTAssertEqual(low.player.y, 0)
        XCTAssertTrue(low.player.grounded)
    }

    func testFirstGapRequiresAJumpAndEndsOnlyOnce() {
        let generator = WorldGenerator(seed: 9)
        let bridge = generator.section(at: 1).surfaces.filter { !$0.oneWay }
        XCTAssertEqual(bridge.count, 2)
        let farEdge = bridge[1].startX
        var failed = GameSession(seed: 9)
        walk(&failed, to: farEdge + 128)
        XCTAssertEqual(failed.endReason, .fell)
        let finalTick = failed.tick
        failed.step(GameInput(move: 1, jump: true))
        XCTAssertEqual(failed.tick, finalTick)
        XCTAssertEqual(failed.player.action, .dead)

        var cleared = GameSession(seed: 9)
        walk(&cleared, to: farEdge + 180, avoidGaps: true)
        XCTAssertNil(cleared.endReason)
        XCTAssertTrue(cleared.player.grounded)
        XCTAssertEqual(cleared.player.y, 0)
    }

    func testOpeningVariantAddsTwelveTicksToFirstTelegraphOnly() {
        func firstDamage(_ opening: OpeningDifficulty) -> (warning: Int, strike: Int, damage: Int) {
            var game = GameSession(seed: 222, opening: opening)
            walk(&game, to: 300)
            var warning = -1
            for _ in 0..<350 {
                game.step(GameInput())
                if game.enemies.first?.action == .windup && warning < 0 { warning = game.tick }
                if game.player.health < 100 { return (warning, game.tick, 100 - game.player.health) }
            }
            XCTFail("First skeleton should telegraph and strike the stationary knight")
            return (-1, -1, 0)
        }
        let standard = firstDamage(.standard)
        let gentle = firstDamage(.gentle)
        XCTAssertGreaterThan(standard.warning, 0)
        XCTAssertEqual(standard.warning, gentle.warning)
        XCTAssertEqual(standard.strike - standard.warning, 24)
        XCTAssertEqual(gentle.strike - standard.strike, 12)
        XCTAssertEqual(standard.damage, gentle.damage)
        XCTAssertTrue((8...18).contains(standard.damage))
    }

    func testSidesteppingAVisibleWindupEvadesTheStrike() {
        var game = GameSession(seed: 84)
        walk(&game, to: 300)
        for _ in 0..<250 where game.enemies.first?.action != .windup {
            game.step(GameInput())
        }
        XCTAssertEqual(game.enemies.first?.action, .windup)
        for _ in 0..<31 { game.step(GameInput(move: -1)) }
        XCTAssertEqual(game.player.health, 100)
        XCTAssertEqual(game.enemies.first?.action, .recover)
    }

    func testDefeatAndKillAwards() {
        var defeated = GameSession(seed: 7)
        walk(&defeated, to: 300)
        for _ in 0..<1_300 { defeated.step(GameInput()) }
        XCTAssertEqual(defeated.endReason, .defeated)
        XCTAssertEqual(defeated.player.health, 0)
        XCTAssertEqual(defeated.score, 0)

        let generator = WorldGenerator(seed: 7)
        for sectionIndex in [0, 4] {
            guard let spawn = generator.section(at: sectionIndex).enemies.first else {
                XCTFail("Expected a generated enemy")
                return
            }
            var game = GameSession(seed: 7)
            walk(&game, to: spawn.x - 180, avoidGaps: true)
            guard let target = game.enemies.first(where: { $0.id == spawn.id }) else {
                XCTFail("Expected active target")
                return
            }
            XCTAssertEqual(target.maxHealth, spawn.isBoss ? 80 : 40)
            for _ in 0..<650 {
                let inRange = game.enemies.contains { $0.id == spawn.id && abs($0.x - game.player.x) <= 66 }
                game.step(GameInput(attack: inRange))
                if game.score > 0 { break }
            }
            let award = game.score
            XCTAssertTrue((spawn.isBoss ? 25...50 : 10...16).contains(award))
            if sectionIndex == 0 { XCTAssertTrue(game.firstEncounterCompleted) }
            XCTAssertNil(game.endReason)
            for _ in 0..<90 { game.step(GameInput(attack: true)) }
            XCTAssertEqual(game.score, award)
            XCTAssertFalse(game.enemies.contains { $0.id == spawn.id })
        }
    }

    func testEncounterCanBeBypassedAndRetreatPreservesBestDistance() {
        var game = GameSession(seed: 17)
        XCTAssertFalse(game.firstEncounterStarted)
        XCTAssertFalse(game.firstEncounterCompleted)
        walk(&game, to: 232)
        for _ in 0..<400 { game.step(GameInput()) }
        XCTAssertEqual(game.player.health, 100)
        XCTAssertFalse(game.firstEncounterStarted)
        walk(&game, to: 300)
        XCTAssertTrue(game.firstEncounterStarted)
        XCTAssertFalse(game.firstEncounterCompleted)
        walk(&game, to: 820)
        XCTAssertTrue(game.firstEncounterCompleted)
        XCTAssertEqual(game.score, 0)
        let furthest = game.distance
        for _ in 0..<70 { game.step(GameInput(move: -1)) }
        XCTAssertEqual(game.distance, furthest)
        XCTAssertTrue(game.firstEncounterCompleted)
        XCTAssertEqual(game.enemies.filter { $0.id == 0 }.count, 1)
    }

    func testLongRunStreamsBoundedSectionsAndRetiresEnemies() {
        var game = GameSession(seed: 407)
        for section in 1...30 {
            walk(&game, to: WorldGenerator.sectionWidth * Double(section) + 80, avoidGaps: true)
            XCTAssertNil(game.endReason)
            XCTAssertLessThanOrEqual(game.sections.count, 3)
            XCTAssertLessThanOrEqual(game.enemies.count, 6)
            XCTAssertEqual(Set(game.enemies.map(\.id)).count, game.enemies.count)
            XCTAssertFalse(game.enemies.contains { $0.id == 0 })
        }
        XCTAssertGreaterThan(game.distance, 45_000)
    }

    func testLongRetreatPreservesUpcomingEncounterWithoutRespawningKills() {
        var game = GameSession(seed: 42)
        let nextSpawn = WorldGenerator(seed: 42).section(at: 1).enemies[0]
        walk(&game, to: nextSpawn.x - 900)
        XCTAssertTrue(game.enemies.contains { $0.id == nextSpawn.id })
        for _ in 0..<450 { game.step(GameInput(move: -1)) }
        XCTAssertEqual(game.player.x, 0)
        walk(&game, to: nextSpawn.x - 400)
        XCTAssertEqual(game.enemies.filter { $0.id == nextSpawn.id && $0.grounded }.count, 1)
        XCTAssertFalse(game.enemies.contains { $0.id == 0 })
    }

    func testSeedAndCommandsReproduceEveryTick() {
        var first = GameSession(seed: 4_294_967_333)
        var replay = GameSession(seed: 4_294_967_333)
        for tick in 0..<1_150 {
            let input = GameInput(move: tick % 247 < 170 ? 1 : -1,
                                  jump: tick % 110 == 0, attack: tick % 61 == 0)
            first.step(input)
            replay.step(input)
            XCTAssertEqual(first.player, replay.player)
            XCTAssertEqual(first.enemies, replay.enemies)
            XCTAssertEqual(first.score, replay.score)
            XCTAssertEqual(first.distance, replay.distance)
            XCTAssertEqual(first.endReason, replay.endReason)
        }
    }
}
