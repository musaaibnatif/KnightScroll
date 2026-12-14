import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import KnightScrollCore

final class CrossingLayoutTests: XCTestCase {
    func testSignsAndVisibleLandmarksStayTappableAndDistinct() throws {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        town.apply(.fire(index: 1, district: .wall))
        town.apply(.fire(index: 2, district: .wall))
        XCTAssertTrue(town.build(.bridge))
        XCTAssertTrue(town.build(.ferry))
        let plan = RoadPlan(kingdom: town, charter: .riverGuard, simpleControls: true)
        let road = WorldGenerator(seed: 1, plan: plan)
        let beam = try XCTUnwrap(road.section(at: 1).surfaces.first(where: { $0.oneWay }))
        // Check the HUD against the real deck and first beam, independent of
        // the constants in CrossingLayout. The second stop has no bridge.
        for stop in [RoadState.firstPost, RoadState.secondPost] {
            var game = GameSession(seed: 1, plan: plan)
            game.player.x = stop - 5
            game.step(GameInput())
            if stop == RoadState.secondPost { XCTAssertTrue(game.chooseFire(nil)) }
            let deck = try XCTUnwrap(game.road.deck)
            XCTAssertTrue(game.crossingOptions.contains(.ferry))
            let sizes: [(CGFloat, CGFloat, CGRect)] = [
                (667, 375, CGRect(x: 0, y: 0, width: 667, height: 375)),
                (812, 375, CGRect(x: 44, y: 0, width: 724, height: 354)),
                (874, 402, CGRect(x: 62, y: 0, width: 750, height: 381)),
                (1133, 744, CGRect(x: 0, y: 24, width: 1133, height: 700)),
                (1366, 1024, CGRect(x: 0, y: 24, width: 1366, height: 980))
            ]
            for (width, height, safe) in sizes {
                let scale = height / 560
                let bounds = CGRect(origin: .zero, size: safe.size)
                for position: CGFloat in [0.35, 0.44] {
                    let post = CGPoint(x: width * position, y: 429 * scale)
                    func project(_ x: Double, _ y: Double) -> CGPoint {
                        CGPoint(x: post.x - safe.minX + (x - stop) * scale, y: post.y - safe.minY - y * scale)
                    }
                    var prior: [CGRect] = []
                    for route in game.crossingOptions {
                        let result = CrossingLayout(route, post: post, scale: scale, safeArea: safe)
                        let targets = [result.panel, result.landmark].compactMap { $0 }
                        for target in targets {
                            XCTAssertGreaterThanOrEqual(min(target.width, target.height), 44)
                            XCTAssertTrue(bounds.contains(target))
                            XCTAssertFalse(prior.contains { $0.intersects(target) })
                        }
                        prior += targets
                        switch route {
                        case .street: XCTAssertNil(result.landmark)
                        case .ferry:
                            let sail = try XCTUnwrap(result.landmark)
                            XCTAssertTrue(sail.contains(project(deck.startX + 42, deck.y + 34)))
                            XCTAssertTrue(sail.contains(project(deck.startX + 42, deck.y - 10)))
                        case .bridge:
                            let bridge = try XCTUnwrap(result.landmark)
                            for x in [beam.startX + 1, (beam.startX + beam.endX) / 2, beam.endX - 1] {
                                let point = project(x, beam.y - 10)
                                if bounds.contains(point) { XCTAssertTrue(bridge.contains(point)) }
                            }
                        }
                    }
                }
            }
        }
    }
}
