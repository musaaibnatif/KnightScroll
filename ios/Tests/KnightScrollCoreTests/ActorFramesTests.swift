import Foundation
import XCTest
@testable import KnightScrollCore

final class ActorFramesTests: XCTestCase {
    func testOriginalFramesLoadAndRespectFacingAndHeight() throws {
        let manifest = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")
        let frames = try ActorFrames(data: Data(contentsOf: manifest))
        XCTAssertEqual(frames.count(actor: .knight, pose: .attack), 4)
        XCTAssertEqual(frames.count(actor: .skeleton, pose: .attack), 18)
        XCTAssertEqual(frames.count(actor: .skeleton, pose: .react), 4)
        let attacker = ActorPlacement(actor: .knight, pose: .attack, index: 1, x: 0, y: 0, facing: 1, scale: 2.3)
        let mirrored = ActorPlacement(actor: .knight, pose: .attack, index: 1, x: 0, y: 0, facing: -1, scale: 2.3)
        func target(_ x: Double, _ y: Double = 0) -> ActorPlacement {
            ActorPlacement(actor: .skeleton, pose: .idle, index: 0, x: x, y: y, facing: 1, scale: 2.3)
        }
        XCTAssertTrue(frames.overlap(attacker, target(28)))
        XCTAssertFalse(frames.overlap(attacker, target(-68)))
        XCTAssertTrue(frames.overlap(mirrored, target(-28)))
        XCTAssertFalse(frames.overlap(attacker, target(28, 120)))
    }
}
