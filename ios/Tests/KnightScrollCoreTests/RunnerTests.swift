import Foundation
import XCTest
@testable import KnightScrollCore

final class RunnerTests: XCTestCase {
    private func game(learning: Bool = false, opening: Opening = .duel,
                      practice: EnemyRole? = nil, town: Kingdom = Kingdom()) throws -> GameSession {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        return GameSession(seed: 17, frames: try ActorFrames(data: Data(contentsOf: file)),
                           plan: RoadPlan(kingdom: town, opening: opening, practice: practice != nil,
                                          opponent: practice, simpleControls: true, learnControls: learning))
    }

    func testLessonWaitsSafelyThenOneHitAndOneJumpRescueTheBuilders() throws {
        var run = try game(learning: true, opening: .spell)
        XCTAssertEqual(run.plan?.opening, .duel)
        for _ in 0..<600 { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .hit)
        XCTAssertEqual(run.player.health, 100)
        XCTAssertTrue((5..<10).contains(Int(run.distance / GameSession.pointsPerMeter)))
        run.step(GameInput(attack: true))
        for _ in 0..<600 { run.step(GameInput()) }
        XCTAssertEqual(run.kills, 1)
        XCTAssertEqual(run.player.health, 100)
        XCTAssertEqual(run.lesson, .jump)
        XCTAssertFalse(run.lessonComplete)
        XCTAssertFalse(run.journey.rescued)
        run.step(GameInput(jump: true))
        var town = Kingdom()
        town.beginMarch()
        for _ in 0..<110 {
            run.step(GameInput())
            for case .progress(let event) in run.events { town.apply(event) }
            if town.crewRescued { break }
        }
        XCTAssertTrue(run.lessonComplete)
        XCTAssertNil(run.lesson)
        XCTAssertEqual(town.supplies, 2)
        XCTAssertTrue(town.build(.bridge))
        XCTAssertTrue(run.crossingOptions.isEmpty)
        var next = try game(town: town)
        for _ in 0..<600 where next.crossingOptions.isEmpty { next.step(GameInput()) }
        XCTAssertEqual(next.crossingOptions, [.bridge, .street])
    }

    func testJumpCanBypassFirstDuel() throws {
        var run = try game(learning: true)
        for _ in 0..<100 where run.lesson == nil { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .hit)
        run.step(GameInput(jump: true))
        for _ in 0..<250 { run.step(GameInput()) }
        XCTAssertEqual(run.lesson, .jump)
        XCTAssertEqual(run.kills, 0)
        XCTAssertEqual(run.player.health, 100)
    }

    func testEveryFreshOpeningCanReachTheFirstFork() throws {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        XCTAssertTrue(town.build(.bridge))
        for opener in Opening.allCases {
            var run = try game(opening: opener, town: town)
            for _ in 0..<600 where run.crossingOptions.isEmpty {
                run.step(GameInput())
            }
            XCTAssertNil(run.endReason, opener.rawValue)
            XCTAssertEqual(run.crossingOptions, [.bridge, .street], "\(opener) at \(run.player.x)")
        }
    }

    func testGuardCanBeBrokenWithOneJump() throws {
        var run = try game()
        run.enemies = [Fighter(id: 24, x: 300, role: .sentry)]
        var brokeGuard = false
        for tick in 0..<35 {
            run.step(GameInput(jump: tick == 0))
            if run.events.contains(.battle(.guardBreak, targetID: 24)) { brokeGuard = true }
        }
        XCTAssertTrue(brokeGuard)
    }

    func testPracticeIsSeparateFromTheLessonAndFromPermanentRewards() throws {
        for foe in EnemyRole.bestiary {
            var run = try game(learning: true, practice: foe)
            XCTAssertFalse(try XCTUnwrap(run.plan).learnControls)
            for tick in 0..<1200 {
                run.step(GameInput(attack: tick.isMultiple(of: 12)))
                XCTAssertTrue(run.crossingOptions.isEmpty)
                XCTAssertNil(run.lesson)
                XCTAssertFalse(run.events.contains { if case .progress = $0 { return true }; return false })
                if run.journey.practiceComplete || run.endReason != nil { break }
            }
            XCTAssertTrue(run.journey.practiceComplete || run.endReason != nil, foe.rawValue)
        }
    }
}
