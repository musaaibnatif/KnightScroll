import Dispatch
import Foundation
import XCTest
@testable import KnightScrollCore

final class EndlessRegressionTests: XCTestCase {
    private func restoredTown() -> Kingdom {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for index in 1...12 {
            town.apply(.fire(index: index, district: District.allCases[(index - 1) / 3 % 3]))
        }
        for project in Project.allCases { XCTAssertTrue(town.build(project)) }
        return town
    }

    private func frames() throws -> ActorFrames {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        return try ActorFrames(data: Data(contentsOf: file))
    }

    /// Resolve menu choices on their simulation tick, independently of how many ticks
    /// fit in a render frame. Events must agree even between render samples.
    private func advance(_ game: inout GameSession, choosing lane: Crossing) {
        if !game.crossingOptions.isEmpty {
            XCTAssertTrue(game.selectCrossing(game.crossingOptions.contains(lane) ? lane : .street))
        }
        if let fire = game.fire {
            let pick = fire.automaticChoice(reserved: game.plan?.reserved)
            XCTAssertTrue(game.chooseFire(pick.technique, heal: pick.heal, shield: pick.shield))
        }
        let guardAhead = game.enemies.contains {
            $0.braced && game.road.canInteract(with: $0.id) && abs($0.x - game.player.x) < 120 &&
                abs($0.y - game.player.y) < 80
        }
        let takeoff = game.buffTicks[.speed] != nil ? 230.0 : 140.0
        let arcAhead = game.roadStars.contains {
            $0.id % 3 == 2 && abs($0.x - game.player.x - takeoff) <= 12
        }
        let jump = game.player.grounded && (guardAhead || arcAhead)
        game.step(GameInput(jump: jump, attack: true))
    }

    private struct TickEvent: Equatable {
        let tick: Int
        let events: [GameEvent]
    }

    /// Reproduce a new player's path without injecting health, rewards, enemies
    /// or position. Hold Hit, follow a cue nine ticks later and jump for arcs.
    private func play(_ plan: RoadPlan, seed: Int, frames: ActorFrames, town: inout Kingdom,
                      until fires: Int, ignoreFlags: Bool = false) -> GameSession {
        town.beginMarch()
        var game = GameSession(seed: UInt64(seed), frames: frames, plan: plan)
        var queued = -1
        var lastJump = -50
        for _ in 0..<50_000 {
            if !game.crossingOptions.isEmpty {
                // Discover the ferries on free runs. Follow the flags during
                // a challenge, staying on the road at any unmarked return dock.
                let unmarked: Crossing = plan.charter == nil ? .ferry : .street
                let lane = ignoreFlags ? .street : game.bannerRoute ?? unmarked
                XCTAssertTrue(game.selectCrossing(game.crossingOptions.contains(lane) ? lane : .street))
            }
            if let fire = game.fire {
                let pick = fire.automaticChoice(reserved: plan.reserved)
                XCTAssertTrue(game.chooseFire(pick.technique, heal: pick.heal, shield: pick.shield))
            }
            if game.runnerCue?.action == .jump && queued < 0 { queued = game.tick + 9 }
            let takeoff = game.buffTicks[.speed] == nil ? 160.0 : 250.0
            let arc = game.roadStars.contains {
                $0.id % 3 == 2 && abs($0.x - game.player.x - takeoff) <= 12
            }
            let jump = game.lesson == .jump ||
                (game.player.grounded && game.tick - lastJump > 12 && (game.tick == queued || arc))
            if jump { lastJump = game.tick }
            if game.tick >= queued { queued = -1 }
            game.step(GameInput(jump: jump, attack: true))
            for case .progress(let event) in game.events { town.apply(event) }
            if game.endReason != nil || game.journey.fires >= fires { return game }
        }
        XCTFail("Runner stopped at \(game.player.x) for seed \(seed)")
        return game
    }

    func testNewSaveCanEarnEveryBannerAndLookThroughPlay() throws {
        let suite = "march.progression." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let art = try frames()
        var town = Kingdom.load(from: defaults)
        let goals = District.allCases.flatMap { district in
            Charter.allCases.map { Banner(district: district, charter: $0) }
        }
        for seed in 0..<(goals.count + 2) {
            let goal = seed < 2 ? nil : goals[seed - 2]
            let district = goal?.district ?? town.availableDistricts.last ?? .wall
            XCTAssertTrue(town.availableDistricts.contains(district))
            if goal != nil { XCTAssertTrue(town.projects.contains(.keep)) }
            let plan = RoadPlan(kingdom: town, district: district, charter: goal?.charter,
                                opening: Opening.allCases[seed % Opening.allCases.count],
                                simpleControls: true, learnControls: !town.crewRescued)
            let game = play(plan, seed: seed, frames: art, town: &town, until: goal == nil ? 9 : 3)
            if let goal {
                XCTAssertTrue(game.journey.charterWon, "\(goal) at \(game.distance / 50) m")
                XCTAssertTrue(town.banners.contains(goal))
                if game.journey.charterWon {
                    XCTAssertTrue(town.apply(.record(goal, meters: Int(game.distance / GameSession.pointsPerMeter))))
                }
            }
            for project in Project.allCases where town.canBuild(project) { XCTAssertTrue(town.build(project)) }
            for _ in 0..<town.seals {
                let choice = try XCTUnwrap(town.sealPreview.first)
                XCTAssertEqual(town.openSeal(choice: choice, directChoice: true), choice)
            }
            XCTAssertTrue(town.save(to: defaults))
            let loaded = Kingdom.load(from: defaults)
            XCTAssertEqual(loaded, town)
            town = loaded
        }
        XCTAssertEqual(town.projects, Set(Project.allCases))
        XCTAssertEqual(town.restored, Set(District.allCases))
        XCTAssertEqual(town.banners, Set(goals))
        XCTAssertTrue(goals.allSatisfy { town.bestDistance(for: $0) >= 480 })
        XCTAssertEqual(town.owned, Set(Cosmetic.allCases))
        XCTAssertEqual(town.seals, 0)
    }

    func testSkippingMarkedRoutesNeverPaysOutABanner() throws {
        let art = try frames()
        for charter in Charter.allCases {
            var town = restoredTown()
            let plan = RoadPlan(kingdom: town, charter: charter, simpleControls: true)
            let game = play(plan, seed: 0, frames: art, town: &town, until: 3, ignoreFlags: true)
            XCTAssertEqual(game.journey.fires, 3, charter.rawValue)
            XCTAssertFalse(game.journey.charterWon)
            XCTAssertTrue(town.banners.isEmpty)
        }
    }

    func testEveryOpeningAndCharterReplaysAtAllFrameRates() throws {
        let town = restoredTown()
        let art = try frames()
        for (index, opening) in Opening.allCases.enumerated() {
            let charter = Charter.allCases[index % 2]
            let district = District.allCases[index % 3]
            let plan = RoadPlan(kingdom: town, district: district, charter: charter, opening: opening,
                                simpleControls: true)
            let lane: Crossing = charter == .riverGuard ? .ferry : .bridge
            let start = GameSession(seed: UInt64(index), frames: art, plan: plan)
            func replay(_ rate: Int) -> (GameSession, [TickEvent]) {
                var game = start
                var clock = SimulationClock()
                var events: [TickEvent] = []
                for frame in 0...(rate * 30) {
                    for _ in 0..<clock.steps(at: Double(frame) / Double(rate)) {
                        advance(&game, choosing: lane)
                        if !game.events.isEmpty {
                            events.append(TickEvent(tick: game.tick, events: game.events))
                        }
                    }
                }
                return (game, events)
            }
            let (expected, events) = replay(60)
            XCTAssertEqual(expected.tick, 1_800, opening.rawValue)
            XCTAssertEqual(expected.road.crossing, lane, opening.rawValue)
            XCTAssertGreaterThanOrEqual(expected.journey.fires, 1, opening.rawValue)
            for rate in [20, 30, 120] {
                let (actual, observed) = replay(rate)
                let label = "\(opening) \(district) \(charter) @ \(rate) Hz"
                XCTAssertEqual(actual.tick, expected.tick, label)
                XCTAssertEqual(actual.player, expected.player, label)
                XCTAssertEqual(actual.enemies, expected.enemies, label)
                XCTAssertEqual(actual.chests, expected.chests, label)
                XCTAssertEqual(actual.pickups, expected.pickups, label)
                XCTAssertEqual(actual.roadStars, expected.roadStars, label)
                XCTAssertEqual(actual.starsCollected, expected.starsCollected, label)
                XCTAssertEqual(actual.runnerCue, expected.runnerCue, label)
                XCTAssertEqual(actual.buffTicks, expected.buffTicks, label)
                XCTAssertEqual(actual.techniques, expected.techniques, label)
                XCTAssertEqual(actual.journey, expected.journey, label)
                XCTAssertEqual(actual.road.deck, expected.road.deck, label)
                XCTAssertEqual(actual.road.crossing, expected.road.crossing, label)
                XCTAssertEqual(actual.score, expected.score, label)
                XCTAssertEqual(observed, events, label)
            }
        }
    }

    func testThirtySimulatedMinutesKeepActorsAndRewardsBounded() throws {
        let plan = RoadPlan(kingdom: restoredTown(), charter: .riverGuard, simpleControls: true)
        var game = GameSession(seed: 41, frames: try frames(), plan: plan)
        // Isolate streaming from defeat. All movement, combat, generation, drops and
        // transfers between districts still use ordinary ticks and real sprite masks.
        let ticks = 30 * 60 * 60
        game.player.invulnerability = ticks + 1
        var fires = 0
        var peakEnemies = 0
        var peakLoot = 0
        var peakKills = 0
        var peakStars = 0
        var previousStar = 0
        var crossings: Set<Crossing> = []
        let measureTicks = ProcessInfo.processInfo.environment["MEASURE_MARCH"] == "1"
        var costs: [UInt64] = []
        if measureTicks { costs.reserveCapacity(ticks) }
        for _ in 0..<ticks {
            let lane: Crossing = [.ferry, .bridge, .street][game.journey.districtIndex % 3]
            let start = measureTicks ? DispatchTime.now().uptimeNanoseconds : 0
            advance(&game, choosing: lane)
            if measureTicks { costs.append(DispatchTime.now().uptimeNanoseconds - start) }
            for case .progress(.star(let id)) in game.events {
                XCTAssertGreaterThan(id, previousStar)
                previousStar = id
            }
            if let path = game.road.crossing { crossings.insert(path) }
            if let flame = game.fire {
                fires += 1
                XCTAssertEqual(flame.index, fires)
                XCTAssertEqual(flame.district, plan.district(at: (fires - 1) / 3))
                if fires.isMultiple(of: 3) { XCTAssertTrue(game.journey.kills.isEmpty) }
            }
            guard game.sections.count <= 3, game.techniques.count <= 2 else {
                return XCTFail("Unbounded state at tick \(game.tick)")
            }
            peakEnemies = max(peakEnemies, game.enemies.count)
            peakLoot = max(peakLoot, game.chests.count + game.pickups.count)
            peakKills = max(peakKills, game.journey.kills.count)
            peakStars = max(peakStars, game.roadStars.count)
        }
        let meters = Int(game.distance / GameSession.pointsPerMeter)
        print("March \(game.tick) ticks, \(meters) m, \(fires) fires, " +
              "peaks \(peakEnemies) enemies, \(peakLoot) loot, \(peakKills) tracked kills")
        print("Collected \(game.starsCollected) stars, peak \(peakStars) in memory")
        if measureTicks {
            costs.sort()
            print("Core tick nanoseconds p50=\(costs[ticks/2]) p95=\(costs[ticks*95/100]) " +
                  "p99=\(costs[ticks*99/100]) max=\(costs[ticks-1])")
        }
        XCTAssertEqual(game.tick, ticks)
        XCTAssertGreaterThanOrEqual(fires, 60)
        XCTAssertEqual(crossings, [.ferry, .bridge, .street])
        XCTAssertLessThanOrEqual(peakEnemies, 12)
        XCTAssertLessThanOrEqual(peakLoot, 12)
        XCTAssertLessThanOrEqual(peakKills, RoadState.sectionsPerDistrict * 3)
        XCTAssertGreaterThan(game.starsCollected, 100)
        XCTAssertLessThanOrEqual(peakStars, 6)
    }

    func testTwentyFreshStartsResetTransientStateAndReplayTheOpening() throws {
        let art = try frames()
        let plan = RoadPlan(kingdom: restoredTown(), opening: .spell, simpleControls: true)
        var game = GameSession(seed: 12, frames: art, plan: plan)
        var first: GameSession?
        for _ in 0..<20 {
            game = GameSession(seed: 12, frames: art, plan: plan)
            XCTAssertEqual(game.tick, 0)
            XCTAssertEqual(game.player.health, 100)
            XCTAssertNil(game.fire)
            XCTAssertTrue(game.techniques.isEmpty)
            XCTAssertTrue(game.buffTicks.isEmpty)
            XCTAssertEqual(game.journey.fires, 0)
            XCTAssertEqual(game.starsCollected, 0)
            XCTAssertFalse(game.road.onFerry)
            for _ in 0..<1800 { advance(&game, choosing: .ferry) }
            if let first {
                XCTAssertEqual(first.player, game.player)
                XCTAssertEqual(first.enemies, game.enemies)
                XCTAssertEqual(first.journey, game.journey)
                XCTAssertEqual(first.score, game.score)
            } else {
                XCTAssertEqual(game.road.crossing, .ferry)
                first = game
            }
        }
    }
}
