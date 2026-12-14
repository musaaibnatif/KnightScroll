import KnightScrollCore
import SpriteKit
import UIKit

/// Only event history depends on the simulation. Drawing is a read-only sample
/// even when hit stop repeats a tick or a display frame spans several steps.
@MainActor
final class KnightEffects {
    private var events = KnightEffectEvents()
    private let nodes = KnightAppearance.Layer.allCases.map { _ in SKSpriteNode() }

    // Landing, impact and echo marks stay in world space as the knight
    // moves between ticks. The mantle and burst remain attached to its pose.
    private var marks: [(node: SKSpriteNode, position: CGPoint)] = []

    func alignMarks(to origin: CGPoint, deckOffset: CGFloat) {
        for mark in marks {
            let dx = mark.node === nodes[KnightAppearance.Layer.landing.rawValue] ? deckOffset : 0
            mark.node.position = CGPoint(x: mark.position.x + dx - origin.x, y: mark.position.y - origin.y)
        }
    }

    func reset() {
        marks.removeAll(keepingCapacity: true)
        events = KnightEffectEvents()
        for node in nodes {
            node.removeFromParent()
            node.isHidden = true
        }
    }

    func record(_ session: GameSession, wasGrounded: Bool) {
        events.record(session, wasGrounded: wasGrounded)
    }

    func sample(_ session: GameSession, outfit: Outfit, rank: Int) -> KnightAppearance {
        KnightAppearance.player(session.player, tick: session.tick, outfit: outfit, rank: rank,
                                events: events, reduced: UIAccessibility.isReduceMotionEnabled)
    }

    func draw(parent: SKNode, appearance: KnightAppearance, art: GameArt) {
        marks.removeAll(keepingCapacity: true)
        for node in nodes { node.isHidden = true }
        for effect in appearance.effects {
            let node = nodes[effect.layer.rawValue]
            let texture: SKTexture?
            if effect.layer == .echo {
                texture = art.sweep(effect.item, frame: effect.frame, echo: true)
            } else {
                texture = art.particle(effect.item, frame: effect.frame)
            }
            guard let texture else { continue }
            if node.parent !== parent {
                node.removeFromParent()
                parent.addChild(node)
            }
            node.texture = texture
            // Convert world marks back into the moving knight's local space.
            node.position = CGPoint(x: effect.x - appearance.actor.x, y: effect.y - appearance.actor.y)
            if effect.layer != .mantle && effect.layer != .burst {
                marks.append((node, CGPoint(x: effect.x, y: effect.y)))
            }
            let isEcho = effect.layer == .echo
            node.anchorPoint = isEcho ? CGPoint(x: 0.5, y: 10.0 / 96) : CGPoint(x: 0.5, y: 0.5)
            node.size = CGSize(width: isEcho ? effect.height * 1.5 : effect.height, height: effect.height)
            node.xScale = CGFloat(effect.facing)
            node.zPosition = effect.layer.depth
            node.alpha = effect.opacity
            node.isHidden = false
        }
    }
}

#if DEBUG
@MainActor private let snapshotArt = GameArt()

/// Exercise the real texture, pivot and layer code in a fixed 148 × 104 viewport.
@MainActor
func alignmentScene(frame: Int, facing: Int, theme: CosmeticTheme) -> SKScene {
    let scene = SKScene(size: CGSize(width: 148, height: 104))
    scene.scaleMode = .resizeFill
    scene.backgroundColor = UIColor(red: 0.05, green: 0.08, blue: 0.13, alpha: 1)
    let art = snapshotArt
    let appearance = KnightPortrait.snapshot(frame: frame, facing: facing, theme: theme)
    let root = SKNode()
    root.position = CGPoint(x: KnightPortrait.footX(facing), y: 104 - KnightPortrait.baseline)
    root.setScale(KnightPortrait.pointsPerPixel / appearance.actor.scale)
    scene.addChild(root)
    let knight = SKSpriteNode()
    root.addChild(knight)
    art.draw(knight, at: appearance.actor, deathFrame: nil, blade: appearance.blade)
    KnightEffects().draw(parent: root, appearance: appearance, art: art)
    return scene
}
#endif
