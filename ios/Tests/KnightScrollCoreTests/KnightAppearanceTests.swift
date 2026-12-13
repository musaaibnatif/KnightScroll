import XCTest
@testable import KnightScrollCore

final class KnightAppearanceTests: XCTestCase {
    func testEveryLoadoutUsesOnlyTheCurrentStrikePose() {
        let slots: [[Cosmetic?]] = CosmeticSlot.allCases.map { slot in
            [nil] + Cosmetic.allCases.filter { $0.slot == slot }.map { Optional($0) }
        }
        var checked = 0
        for blade in slots[0] {
            for mantle in slots[1] {
                for steps in slots[2] {
                    let outfit = Outfit(blade: blade, mantle: mantle, steps: steps)
                    for facing in [-1, 1] {
                        for rank in 1...3 {
                            for reduced in [false, true] {
                                checkAttack(outfit, facing: facing, rank: rank, reduced: reduced)
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(checked, 4_116)
    }

    private func checkAttack(_ outfit: Outfit, facing: Int, rank: Int, reduced: Bool) {
        var knight = Fighter(id: -1, x: 0)
        knight.facing = facing
        knight.enter(.windup)
        for age in 0...22 {
            if age != 0 { knight.advance() }
            let pose = KnightAppearance.player(knight, tick: 74 + age, outfit: outfit, rank: rank,
                                               events: .init(), reduced: reduced)
            XCTAssertEqual(pose.blade, (6...16).contains(age) ? outfit.blade : nil)
            XCTAssertEqual(pose.effects.first(where: { $0.layer == .mantle })?.item, outfit.mantle)
            let burst = pose.effects.first { $0.layer == .burst }
            XCTAssertEqual(burst != nil, outfit.matchedTheme != nil && (6...14).contains(age))
            XCTAssertTrue(pose.effects.allSatisfy { $0.facing == facing })
            XCTAssertTrue(pose.effects.allSatisfy { $0.layer == .mantle || $0.layer == .burst })
            if !reduced {
                let preview = KnightAppearance.preview(tick: 74 + age + (facing < 0 ? 160 : 0),
                                                       outfit: outfit, rank: rank, reduced: false)
                XCTAssertEqual(preview.blade, pose.blade)
                if age < 22 {
                    XCTAssertEqual(preview.actor.index, pose.actor.index)
                    XCTAssertEqual(preview.actor.pose, pose.actor.pose)
                }
                XCTAssertEqual(preview.actor.facing, facing)
                XCTAssertEqual(preview.effects.filter { $0.layer == .mantle || $0.layer == .burst }, pose.effects)
            }
        }
    }

    func testAllPreviewCellsAndReducedMotion() {
        for theme in CosmeticTheme.allCases {
            var stripCells: [KnightAppearance.Layer: Set<Int>] = [:]
            for tick in 0..<320 {
                let preview = KnightAppearance.preview(tick: tick, outfit: theme.outfit, rank: 3, reduced: false)
                for layer in preview.effects {
                    stripCells[layer.layer, default: []].insert(layer.frame)
                    XCTAssertEqual(layer.facing, preview.actor.facing)
                }
                XCTAssertEqual(preview.effects.map(\.layer.depth), preview.effects.map(\.layer.depth).sorted())
                XCTAssertEqual(preview.blade != nil, (80...90).contains(tick % 160))
                if preview.blade != nil {
                    XCTAssertFalse(preview.effects.contains { $0.layer == .echo })
                }
            }
            XCTAssertEqual(stripCells[.mantle], Set(0..<7))
            XCTAssertEqual(stripCells[.landing], Set(0..<9))
            XCTAssertEqual(stripCells[.burst], Set(0..<9))
            XCTAssertEqual(stripCells[.guardSpark], theme == .frost ? Set(0..<7) : nil)
            XCTAssertEqual(stripCells[.echo], theme == .frost ? [1] : nil)
            for tick in [0, 85, 160, 249] {
                let pose = KnightAppearance.preview(tick: tick, outfit: theme.outfit, rank: 3, reduced: true)
                XCTAssertEqual(pose.actor.index, 1)
                XCTAssertEqual(pose.blade, theme.outfit.blade)
                XCTAssertFalse(pose.effects.contains { $0.layer == .echo })
                XCTAssertTrue(pose.effects.allSatisfy { $0.frame == 3 })
            }
        }
    }

    func testSkippedDrawsAndRepeatedTicksCannotChangeTheSample() {
        var knight = Fighter(id: -1, x: 100)
        knight.enter(.windup)
        var expected: [KnightAppearance] = []
        for tick in 1...23 {
            if tick > 1 { knight.advance() }
            expected.append(.player(knight, tick: tick, outfit: CosmeticTheme.frost.outfit,
                                    rank: 3, events: .init(), reduced: false))
        }
        for fps in [20, 30, 60, 120] {
            var clock = SimulationClock()
            var player = Fighter(id: -1, x: 100)
            player.enter(.windup)
            var tick = 0
            for draw in 0...fps {
                let steps = clock.steps(at: Double(draw) / Double(fps))
                for _ in 0..<steps {
                    tick += 1
                    if tick > 1 { player.advance() }
                }
                if tick == 0 { continue }
                if tick > 23 { break }
                let sampled = KnightAppearance.player(player, tick: tick, outfit: CosmeticTheme.frost.outfit,
                                                      rank: 3, events: .init(), reduced: false)
                XCTAssertEqual(sampled.effects, expected[tick - 1].effects)
                XCTAssertEqual(sampled.blade, expected[tick - 1].blade)
                XCTAssertEqual(sampled.actor.index, expected[tick - 1].actor.index)
            }
        }
    }
}
