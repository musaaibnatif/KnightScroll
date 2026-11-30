import Foundation
import XCTest
@testable import KnightScrollCore

final class GameSessionTests: XCTestCase {
    private func game(seed: UInt64 = 19) throws -> GameSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let manifest = root.appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        let frames = try ActorFrames(data: Data(contentsOf: manifest))
        return GameSession(seed: seed, frames: frames)
    }

    private func hits(_ events: [GameEvent], target: Int) -> [Int] {
        events.compactMap {
            if case let .hit(id, _, _, damage, _) = $0, id == target { return damage }
            return nil
        }
    }

    func testKnightUsesOriginalActiveFramesCleaveAndHeldStrikeCooldown() throws {
        var session = try game()
        session.enemies = [Fighter(id: 20, x: 200), Fighter(id: 21, x: 215)]
        var firstHits: [Int: Int] = [:]
        var secondHits: [Int: Int] = [:]
        var previousHitCount = 0
        var cleaveCount = 0
        var sawFullCooldown = false
        for t in 0..<60 {
            session.step(GameInput(attack: true))
            for id in [20, 21] where !hits(session.events, target: id).isEmpty {
                XCTAssertEqual(session.player.action, .strike)
                XCTAssertTrue([1, 2].contains(session.player.visualFrame))
                if firstHits[id] == nil { firstHits[id] = t } else { secondHits[id] = t }
                previousHitCount += 1
            }
            if session.events.contains(.cleave) { cleaveCount += 1 }
            if session.player.cooldownTicks == 25 { sawFullCooldown = true }
        }
        XCTAssertEqual(firstHits, [20: 6, 21: 6])
        XCTAssertEqual(secondHits, [20: 53, 21: 53])
        XCTAssertEqual(previousHitCount, 4)
        XCTAssertEqual(cleaveCount, 2)
        XCTAssertTrue(sawFullCooldown)
    }

    func testTransparentAndBackwardRegionsMiss() throws {
        var session = try game()
        session.enemies = [Fighter(id: 20, x: 15), Fighter(id: 21, x: 280)]
        let initialHealth = session.enemies.map(\.health)
        for _ in 0..<17 { session.step(GameInput(attack: true)) }
        XCTAssertEqual(session.enemies.map(\.health), initialHealth)
        XCTAssertEqual(session.score, 0)
    }

    func testEnemyReactsTelegraphsAndCanBeEvaded() throws {
        var stationary = try game()
        stationary.player.x = 480
        var evading: GameSession?
        var struckOn: Int?
        var seenReaction = false
        for _ in 0..<140 {
            stationary.step(GameInput())
            if stationary.enemies.first?.action == .react { seenReaction = true }
            if stationary.enemies.first?.action == .windup && evading == nil { evading = stationary }
            if !hits(stationary.events, target: -1).isEmpty {
                struckOn = stationary.enemies.first?.visualFrame
                break
            }
        }
        XCTAssertTrue(seenReaction)
        XCTAssertEqual(struckOn, 7)
        var escaped = try XCTUnwrap(evading)
        for _ in 0..<60 { escaped.step(GameInput(move: -1)) }
        XCTAssertEqual(escaped.player.health, 100)
    }

    func testTemporaryBuffsRefreshExpireAndModifyCombat() throws {
        var unbuffed = try game(seed: 91)
        unbuffed.enemies = [Fighter(id: 20, x: 150)]
        var buffed = unbuffed
        for kind in PickupKind.allCases {
            buffed.pickups.append(PickupSpawn(id: buffed.pickups.count, x: 100, kind: kind))
        }
        buffed.step(GameInput())
        unbuffed.step(GameInput())
        XCTAssertEqual(buffed.buffTicks.count, 3)
        var boostedDamage: Int?
        var regularDamage: Int?
        for _ in 0..<20 {
            unbuffed.step(GameInput(attack: true))
            buffed.step(GameInput(attack: true))
            if let amount = hits(unbuffed.events, target: 20).first { regularDamage = amount }
            if let amount = hits(buffed.events, target: 20).first { boostedDamage = amount }
        }
        let base = try XCTUnwrap(regularDamage)
        let boosted = try XCTUnwrap(boostedDamage)
        XCTAssertTrue((base * 2...base * 2 + 1).contains(boosted))
        buffed.enemies = []
        for _ in 0..<100 { buffed.step(GameInput()) }
        buffed.pickups.append(PickupSpawn(id: 990, x: buffed.player.x, kind: .speed))
        buffed.step(GameInput())
        XCTAssertEqual(buffed.buffTicks[.speed], 600)
        XCTAssertEqual(buffed.buffTicks.count, 3)
        let x = buffed.player.x
        buffed.step(GameInput(move: 1))
        XCTAssertEqual(buffed.player.x - x, 16)
        for _ in 0..<599 { buffed.step(GameInput()) }
        XCTAssertTrue(buffed.buffTicks.isEmpty)
        let after = buffed.player.x
        buffed.step(GameInput(move: 1))
        XCTAssertEqual(buffed.player.x - after, 10)
    }

    func testShieldReducesIncomingDamage() throws {
        var standard = try game(seed: 606)
        standard.player.x = 480
        var shield = standard
        var startingShield = standard
        XCTAssertTrue(startingShield.equipStartingShield())
        shield.pickups.append(PickupSpawn(id: -10, x: 480, kind: .shield))
        for _ in 0..<180 {
            standard.step(GameInput())
            shield.step(GameInput())
            startingShield.step(GameInput())
            if let damage = hits(standard.events, target: -1).first {
                XCTAssertEqual(hits(shield.events, target: -1), [damage / 2])
                XCTAssertEqual(hits(startingShield.events, target: -1), [damage / 2])
                return
            }
        }
        XCTFail("The first skeleton never struck the stationary knight")
    }

    func testStartingShieldRequiresANewRunAndExpiresAfter600ActiveTicks() throws {
        var session = try game()
        XCTAssertNil(session.buffTicks[.shield])
        XCTAssertTrue(session.equipStartingShield())
        XCTAssertFalse(session.equipStartingShield())
        XCTAssertEqual(session.buffTicks[.shield], 600)
        XCTAssertEqual(session.tick, 0)
        for _ in 0..<599 { session.step(GameInput()) }
        XCTAssertEqual(session.buffTicks[.shield], 1)
        session.step(GameInput())
        XCTAssertNil(session.buffTicks[.shield])
        XCTAssertFalse(session.equipStartingShield())
        XCTAssertNil(session.buffTicks[.shield])

        var ordinaryRun = try game()
        ordinaryRun.step(GameInput())
        XCTAssertFalse(ordinaryRun.equipStartingShield())
        XCTAssertTrue(ordinaryRun.buffTicks.isEmpty)
    }

    func testEliteBlocksOnBothSidesAndSpeedPassRegistersOnce() throws {
        var blocked = try game()
        blocked.enemies = [Fighter(id: 55, x: 180, isElite: true)]
        for _ in 0..<18 { blocked.step(GameInput(move: 1)) }
        XCTAssertLessThanOrEqual(blocked.player.x, blocked.enemies[0].x - 45)
        let contact = blocked.player.x
        blocked.step(GameInput(move: -1))
        XCTAssertLessThan(blocked.player.x, contact)
        blocked.player.x = 270
        for _ in 0..<16 { blocked.step(GameInput(move: -1)) }
        XCTAssertGreaterThan(blocked.player.x, blocked.enemies[0].x)
        blocked.pickups.append(PickupSpawn(id: -1, x: blocked.player.x, kind: .speed))
        blocked.step(GameInput())
        var passCount = 0
        for tick in 0..<24 {
            blocked.step(GameInput(move: tick < 14 ? -1 : 1))
            if blocked.events.contains(.speedPass) { passCount += 1 }
        }
        XCTAssertEqual(passCount, 1)
        var normal = try game()
        normal.enemies = [Fighter(id: 56, x: 180)]
        for _ in 0..<18 { normal.step(GameInput(move: 1)) }
        XCTAssertGreaterThan(normal.player.x, normal.enemies[0].x)
        XCTAssertFalse(normal.events.contains(.speedPass))
    }

    func testChestRequiresItsGuardAndPaysOnce() throws {
        var session = try game(seed: 100)
        session.enemies = [Fighter(id: 41, x: 185, isElite: true)]
        session.enemies[0].health = 1
        session.chests = [MarchChest(ChestSpawn(id: 77, x: 101, guardID: 41))]
        session.step(GameInput())
        XCTAssertTrue(session.chests[0].isLocked)
        XCTAssertFalse(session.chests[0].isOpen)
        var opened = 0
        var collected = 0
        for _ in 0..<120 {
            session.step(GameInput(attack: true))
            for event in session.events {
                if case .chestOpened = event { opened += 1 }
                if case .pickup = event { collected += 1 }
            }
        }
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(collected, 1)
        XCTAssertTrue(session.chests[0].isOpen)
        XCTAssertFalse(session.chests[0].isLocked)
        XCTAssertEqual(session.kills, 1)
        XCTAssertTrue((40...70).contains(session.score))
    }

    func testDuelOutcomeKillOrBypassAndTerminalDamage() throws {
        var kill = try game()
        kill.player.x = 420
        kill.enemies[0].health = 1
        var events: [GameEvent] = []
        for _ in 0..<150 {
            kill.step(GameInput(attack: true))
            events += kill.events
        }
        XCTAssertEqual(events.filter { $0 == .duelStarted }.count, 1)
        XCTAssertEqual(events.filter { $0 == .duelKilled }.count, 1)
        XCTAssertFalse(events.contains(.duelBypassed))
        XCTAssertTrue((15...24).contains(kill.score))

        var pass = try game()
        events = []
        for _ in 0..<105 {
            pass.step(GameInput(move: 1))
            events += pass.events
        }
        XCTAssertTrue(pass.firstEncounterCompleted)
        XCTAssertEqual(events.filter { $0 == .duelBypassed }.count, 1)
        XCTAssertEqual(pass.score, 0)
        let highWater = pass.distance
        for _ in 0..<40 { pass.step(GameInput(move: -1)) }
        XCTAssertEqual(pass.distance, highWater)

        var defeated = try game()
        defeated.player.x = 480
        defeated.player.health = 1
        for _ in 0..<120 { defeated.step(GameInput()) }
        XCTAssertEqual(defeated.endReason, .defeated)
        XCTAssertEqual(defeated.player.action, .dead)
        let tick = defeated.tick
        defeated.step(GameInput(move: 1, attack: true))
        XCTAssertEqual(tick, defeated.tick)
        XCTAssertTrue(defeated.events.isEmpty)
    }

    func testRevivePreservesMarchLootAndCompletedFeatsAfterALethalStrike() throws {
        var session = try game()
        let startingPlayer = session.player
        XCTAssertFalse(session.revive())
        XCTAssertEqual(session.player, startingPlayer)
        XCTAssertFalse(session.hasRevived)

        session.player.x = 450
        session.enemies[0].health = 1
        var second = Fighter(id: 91, x: 525)
        second.health = 1
        session.enemies.append(second)
        session.chests.append(MarchChest(ChestSpawn(id: 78, x: 455, guardID: 0)))
        session.pickups.append(PickupSpawn(id: 80, x: 450, kind: .speed))
        var earnedCleave = false
        for _ in 0..<12 {
            session.step(GameInput(attack: true))
            if session.events.contains(.cleave) { earnedCleave = true }
        }
        XCTAssertTrue(earnedCleave)
        XCTAssertTrue(session.firstEncounterCompleted)
        XCTAssertEqual(session.kills, 2)
        XCTAssertTrue(session.chests[0].isOpen)

        session.enemies.append(Fighter(id: 92, x: 490, isElite: true))
        session.player.health = 1
        for _ in 0..<180 {
            let enemy = session.enemies.last!
            session.step(GameInput(jump: enemy.action == .windup && enemy.visualFrame == 6))
            if session.endReason != nil { break }
        }
        XCTAssertEqual(session.endReason, .defeated)
        XCTAssertTrue(session.defeatedByElite)
        XCTAssertGreaterThan(session.player.y, 0)
        XCTAssertFalse(hits(session.events, target: -1).isEmpty)
        let x = session.player.x, distance = session.distance, tick = session.tick
        let score = session.score, kills = session.kills
        let chests = session.chests, buffs = session.buffTicks, pickups = session.pickups
        let enemyIDs = session.enemies.map(\.id)
        let health = session.enemies.map(\.health)
        XCTAssertTrue(session.revive())
        XCTAssertTrue(session.hasRevived)
        XCTAssertNil(session.endReason)
        XCTAssertFalse(session.defeatedByElite)
        XCTAssertTrue(session.events.isEmpty)
        XCTAssertTrue(session.firstEncounterCompleted)
        XCTAssertEqual(session.tick, tick)
        XCTAssertEqual(session.player.x, x)
        XCTAssertEqual(session.player.y, 0)
        XCTAssertTrue(session.player.grounded)
        XCTAssertEqual(session.player.health, 50)
        XCTAssertEqual(session.player.action, .idle)
        XCTAssertEqual(session.player.visualFrame, 0)
        XCTAssertEqual(session.distance, distance)
        XCTAssertEqual(session.kills, kills)
        XCTAssertEqual(session.score, score)
        XCTAssertEqual(session.chests, chests)
        XCTAssertEqual(session.buffTicks, buffs)
        XCTAssertEqual(session.pickups, pickups)
        XCTAssertEqual(session.enemies.map(\.id), enemyIDs)
        XCTAssertEqual(session.enemies.map(\.health), health)
        XCTAssertEqual(session.enemies.last?.action, .idle)
        XCTAssertEqual(session.enemies.last?.cooldownTicks, session.enemies.last?.cooldownMax)
        XCTAssertFalse(session.revive())
        session.step(GameInput(jump: true))
        XCTAssertGreaterThan(session.player.y, 0)
        XCTAssertTrue(session.events.isEmpty)
    }

    func testReviveProtectsExactly120ActiveTicksAndRejectsASecondDefeat() throws {
        var session = try game()
        session.player.x = 480
        session.player.health = 1
        for _ in 0..<180 where session.endReason == nil { session.step(GameInput()) }
        XCTAssertEqual(session.endReason, .defeated)
        XCTAssertTrue(session.revive())
        for elapsed in 1...121 {
            // Start two real attack animations exactly one tick apart. Their frame 7
            // impacts land on the last protected tick and the first vulnerable tick.
            if elapsed == 82 || elapsed == 83 {
                var attacker = Fighter(id: elapsed, x: session.player.x + 30)
                attacker.noticed = true
                session.enemies.append(attacker)
            }
            session.step(GameInput())
            if elapsed <= 120 {
                XCTAssertEqual(session.player.health, 50)
                XCTAssertTrue(hits(session.events, target: -1).isEmpty)
            }
            if elapsed == 120 || elapsed == 121 {
                let attacker = try XCTUnwrap(session.enemies.first { $0.id == elapsed - 38 })
                XCTAssertEqual(attacker.visualFrame, 7)
                XCTAssertTrue(attacker.swingTargets.contains(-1))
            }
        }
        XCTAssertLessThan(session.player.health, 50)
        XCTAssertEqual(hits(session.events, target: -1).count, 1)
        for _ in 0..<2_000 where session.endReason == nil { session.step(GameInput()) }
        XCTAssertEqual(session.endReason, .defeated)
        let tick = session.tick
        XCTAssertFalse(session.revive())
        XCTAssertEqual(session.player.health, 0)
        XCTAssertEqual(session.endReason, .defeated)
        session.step(GameInput(move: 1, attack: true))
        XCTAssertEqual(session.tick, tick)
    }

    func testJumpReturnsToContinuousGroundAndReplayIsDeterministic() throws {
        var a = try game()
        var b = a
        var apex = 0.0
        for t in 0..<650 {
            let input = GameInput(move: t % 100 < 70 ? 1 : -1, jump: t % 54 == 0, attack: t % 90 > 64)
            a.step(input)
            b.step(input)
            apex = max(apex, a.player.y)
            XCTAssertEqual(a.player, b.player)
            XCTAssertEqual(a.enemies, b.enemies)
            XCTAssertEqual(a.events, b.events)
            XCTAssertEqual(a.score, b.score)
            XCTAssertLessThanOrEqual(a.sections.count, 3)
        }
        XCTAssertGreaterThan(apex, 60)
        for _ in 0..<60 { a.step(GameInput()) }
        XCTAssertTrue(a.player.grounded)
    }
}
