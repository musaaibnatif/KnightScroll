import XCTest
@testable import KnightScrollCore

final class StarTrailTests: XCTestCase {
    private func stars(_ events: [GameEvent]) -> [Int] {
        events.compactMap {
            if case .progress(.star(let id)) = $0 { return id }
            return nil
        }
    }

    func testFirstArcReachableFromAnOrdinaryAutoRun() {
        var game = GameSession(seed: 4, plan: RoadPlan(simpleControls: true))
        var jumped = false
        for _ in 0..<1_200 where game.starsCollected < 3 && game.endReason == nil {
            let jump = game.player.x >= 4_485 && !jumped
            jumped = jumped || jump
            game.step(GameInput(jump: jump, attack: true))
        }
        XCTAssertTrue(game.journey.crossed)
        XCTAssertTrue(jumped)
        XCTAssertEqual(game.starsCollected, 3, "x=\(game.player.x)")
        XCTAssertNil(game.endReason)
    }

    func testSingleJumpWithHeldHitRefreshesPowerAndHealsOnce() {
        for simple in [true, false] {
            for boosted in [false, true] {
                var game = GameSession(seed: 4, plan: RoadPlan(simpleControls: simple))
                game.player.x = boosted ? 4_400 : 4_490
                game.player.health = 80
                if boosted { game.buffTicks[.speed] = 100 }
                game.buffTicks[.damage] = 100
                game.step(GameInput(attack: true))
                let arc = Array(game.roadStars.prefix(3))
                XCTAssertEqual(arc.map(\.x), [4_530, 4_630, 4_730])
                XCTAssertEqual(arc.map(\.y), [110, 150, 110])
                var events: [GameEvent] = []
                for tick in 0..<30 {
                    game.step(GameInput(move: 1, jump: tick == 0, attack: true))
                    events += game.events
                    if game.events.contains(where: { if case .star(_, true) = $0 { return true }; return false }) {
                        XCTAssertEqual(game.buffTicks[.damage], GameSession.buffDuration)
                    }
                }
                XCTAssertEqual(stars(events), [1, 2, 3])
                XCTAssertEqual(game.starsCollected, 3)
                XCTAssertTrue(game.roadStars.allSatisfy { $0.id > 3 })
                XCTAssertEqual(events.filter { if case .star = $0 { return true }; return false },
                               arc.map { .star($0, charged: $0.id == 3) })
                XCTAssertEqual(events.filter { if case .pickup(.damage, _) = $0 { return true }; return false }.count, 1)
                XCTAssertEqual(game.player.health, 86)
            }
        }
    }

    func testMissedStarDoesNotResetChargeAndWatchfireFreezesIt() {
        var game = GameSession(seed: 3, plan: RoadPlan())
        game.player.x = 4_590
        var ids: [Int] = []
        for tick in 0..<30 {
            game.step(GameInput(move: 1, jump: tick == 0))
            ids += stars(game.events)
        }
        XCTAssertEqual(ids, [2, 3])
        XCTAssertNil(game.buffTicks[.damage])
        game.player.x = 6_100
        game.step(GameInput())
        XCTAssertNotNil(game.fire)
        let visible = game.roadStars
        for _ in 0..<120 { game.step(GameInput(move: 1, jump: true)) }
        XCTAssertTrue(game.events.isEmpty)
        XCTAssertEqual(game.roadStars, visible)
        XCTAssertEqual(game.starsCollected, 2)
        XCTAssertTrue(game.chooseFire(nil))
        game.player.x = 7_190
        game.player.health = 98
        game.step(GameInput(move: 1, jump: true))
        game.step(GameInput(move: 1))
        XCTAssertEqual(stars(game.events), [4])
        XCTAssertEqual(game.buffTicks[.damage], GameSession.buffDuration)
        XCTAssertEqual(game.player.health, 100)
    }

    func testReversingAfterRevivalCannotClaimTheSameStarsAgain() {
        var game = GameSession(seed: 0, plan: RoadPlan())
        game.player.x = 4_490
        for tick in 0..<30 { game.step(GameInput(move: 1, jump: tick == 0)) }
        XCTAssertEqual(game.starsCollected, 3)
        game.player.health = 1
        game.enemies = [Fighter(id: 22, x: game.player.x + 36)]
        for _ in 0..<500 where game.endReason == nil { game.step(GameInput()) }
        XCTAssertTrue(game.revive())
        game.enemies.removeAll()
        for _ in 0..<30 { game.step(GameInput(move: -1)) }
        XCTAssertEqual(game.player.x, 4_490)
        for tick in 0..<30 {
            game.step(GameInput(move: 1, jump: tick == 0))
            XCTAssertTrue(stars(game.events).isEmpty)
            XCTAssertTrue(game.roadStars.allSatisfy { $0.id > 3 })
        }
        XCTAssertEqual(game.starsCollected, 3)
        let retry = GameSession(seed: 0, plan: game.plan)
        XCTAssertEqual(retry.starsCollected, 0)
        XCTAssertTrue(retry.roadStars.isEmpty)
    }

    func testRunningUnderneathPracticeAndUnplannedRunsNeverEarnStars() {
        for plan in [RoadPlan(simpleControls: true), RoadPlan(practice: true), nil] {
            var game = GameSession(seed: 30, plan: plan)
            game.player.x = 4_400
            let isolated = plan?.practice != false
            for tick in 0..<40 {
                game.step(GameInput(move: 1, jump: isolated && tick == 0))
                if isolated { XCTAssertTrue(game.roadStars.isEmpty) }
                XCTAssertTrue(stars(game.events).isEmpty)
            }
            XCTAssertEqual(game.starsCollected, 0)
            XCTAssertNil(game.buffTicks[.damage])
        }
    }

    func testLastArcReachableOnTheWayDownFromTheHighRoad() {
        for boosted in [false, true] {
            var game = GameSession(seed: 7, plan: RoadPlan(charter: .highRoad, simpleControls: true))
            game.player.x = 23_540
            game.step(GameInput()) // Stream the elevated captain platform before stepping off.
            game.player.y = 108
            if boosted { game.buffTicks[.speed] = 100 }
            var ids: [Int] = []
            for _ in 0..<30 {
                if game.fire != nil { XCTAssertTrue(game.chooseFire(nil)) }
                let jump = game.player.grounded && game.player.y == 0
                game.step(GameInput(jump: jump))
                ids += stars(game.events)
            }
            XCTAssertEqual(ids, [13, 14, 15])
        }
    }

    func testAllArcsLandOnTheRoadAcrossDistrictsAtBothSpeeds() {
        for boosted in [true, false] {
            var game = GameSession(seed: .max, plan: RoadPlan(simpleControls: true))
            var ids: [Int] = []
            for district in 0..<6 {
                for center in [4_630.0, 7_330, 10_340, 13_800, 23_720] {
                    game.player.x = Double(district) * RoadState.districtWidth + center - (boosted ? 230 : 140)
                    game.buffTicks[.speed] = boosted ? 100 : nil
                    for tick in 0..<30 {
                        if game.fire != nil { XCTAssertTrue(game.chooseFire(nil)) }
                        game.step(GameInput(jump: tick == 0))
                        ids += stars(game.events)
                        XCTAssertLessThanOrEqual(game.roadStars.count, 6)
                    }
                    XCTAssertTrue(game.player.grounded, "\(district) \(center) \(boosted) x=\(game.player.x) y=\(game.player.y)")
                }
            }
            XCTAssertEqual(ids, Array(1...90))
        }
    }
}
