import Foundation
import XCTest
@testable import KnightScrollCore

final class CreatureFrameTests: XCTestCase {
    private let manifest = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("KnightScrollApp/GameAssets/ActorFrames.json")

    func testStripSelectionsAndLandingPivots() throws {
        let frames = try ActorFrames(data: Data(contentsOf: manifest))
        XCTAssertEqual(frames.count(actor: .hound, pose: .idle), 6)
        XCTAssertEqual(frames.count(actor: .hound, pose: .run), 5)
        for (index, pivot) in [48, 48, 44, 33, 44, 48].enumerated() {
            let cell = try XCTUnwrap(frames.frame(actor: .hound, pose: .attack, index: index).strip)
            XCTAssertEqual(cell.width, 65)
            XCTAssertEqual(cell.anchorY, pivot)
            XCTAssertEqual(cell.index, index)
        }
        let skull = try XCTUnwrap(frames.frame(actor: .skull, pose: .attack, index: 7).strip)
        XCTAssertEqual(skull.count, 8)
        XCTAssertEqual(skull.height, 112)
        XCTAssertEqual(skull.anchorY, 106)
        XCTAssertEqual(frames.frame(actor: .mage, pose: .idle, index: 4).strip?.index, 4)
        XCTAssertEqual(frames.frame(actor: .mage, pose: .attack, index: 0).strip?.index, 5)
        XCTAssertEqual(frames.frame(actor: .mage, pose: .attack, index: 9).strip?.index, 14)
        for kind in [ActorKind.hound, .skull, .mage] {
            XCTAssertEqual(frames.frame(actor: kind, pose: .death, index: -1).strip?.index, 2)
            XCTAssertEqual(frames.frame(actor: kind, pose: .death, index: 100).strip?.index, 7)
            for pose in ActorPose.allCases {
                XCTAssertEqual(ActorFrames.fallback.count(actor: kind, pose: pose), frames.count(actor: kind, pose: pose))
            }
        }
    }

    func testOpaqueEdgesTrackFacingAndFeetInsteadOfCellMargins() throws {
        let frames = try ActorFrames(data: Data(contentsOf: manifest))
        let knight = ActorPlacement(actor: .knight, pose: .idle, index: 0, x: 0, y: 0, facing: 1, scale: 1)
        // Last integer x with a shared opaque pixel in each source pose at 1x.
        let distances: [(ActorKind, ActorPose, Int, Double)] = [
            (.hound, .idle, 0, 29), (.mage, .attack, 6, 42), (.skull, .idle, 3, 49)
        ]
        for (kind, pose, frame, edge) in distances {
            func target(_ x: Double, facing: Int = -1) -> ActorPlacement {
                ActorPlacement(actor: kind, pose: pose, index: frame, x: x, y: 0, facing: facing, scale: 1)
            }
            XCTAssertTrue(frames.overlap(knight, target(edge)))
            XCTAssertTrue(frames.overlap(target(edge), knight))
            XCTAssertFalse(frames.overlap(knight, target(edge + 1)))
            XCTAssertFalse(frames.overlap(knight, target(edge, facing: 1)))
        }
        let leaping = ActorPlacement(actor: .hound, pose: .attack, index: 3, x: 0, y: 30, facing: -1, scale: 1)
        XCTAssertTrue(frames.overlap(knight, leaping))
    }

    func testInvalidCellRejectedAndLegacyManifestStillLoads() throws {
        let data = try Data(contentsOf: manifest)
        let original = String(decoding: data, as: UTF8.self)
        let invalid = original.replacingOccurrences(of: #""index":0,"count":8"#, with: #""index":8,"count":8"#)
        XCTAssertThrowsError(try ActorFrames(data: Data(invalid.utf8)))
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let actors = try XCTUnwrap(root["actors"] as? [String: Any])
        root["version"] = 1
        root["actors"] = actors.filter { $0.key == "knight" || $0.key == "skeleton" }
        let legacy = try ActorFrames(data: JSONSerialization.data(withJSONObject: root))
        XCTAssertEqual(legacy.frame(actor: .knight, pose: .attack, index: 1).texture, "knight_attack_1.png")
        XCTAssertEqual(legacy.count(actor: .mage, pose: .attack), 10)
    }
}
