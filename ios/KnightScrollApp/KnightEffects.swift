import KnightScrollCore
import SpriteKit
import UIKit

/// Presentation only. None of these sprites participates in collision detection.
@MainActor
final class KnightEffects {
    private let mantle = SKSpriteNode()
    private let steps = SKSpriteNode()
    private let swing = SKSpriteNode()
    private let echo = SKSpriteNode()
    private let spark = SKSpriteNode()
    private let burst = SKSpriteNode()
    private var textures: [String: SKTexture] = [:]
    private var wasGrounded = true
    private var landingTick = -100
    private var startTick = -100
    private var impactTick = -100
    private var finishTick = -100
    private var wasSwinging = false

    func reset() {
        for sprite in [mantle, steps, swing, echo, spark, burst] {
            sprite.removeFromParent()
            sprite.isHidden = true
        }
        wasGrounded = true
        wasSwinging = false
        startTick = -100
        landingTick = -100
        impactTick = -100
        finishTick = -100
    }

    func contact(at tick: Int) { impactTick = tick }
    func finished(at tick: Int) { finishTick = tick }

    private func frame(_ item: Cosmetic, _ index: Int, _ art: GameArt) -> SKTexture? {
        let number = max(0, index) % WardrobeArt.frameCount(item)
        guard let name = WardrobeArt.texture(item, frame: number),
              let base = art.texture(named: name) else { return nil }
        if item.slot == .blade { return base }
        let key = name + String(number)
        if let existing = textures[key] { return existing }
        let texture = SKTexture(rect: WardrobeArt.frameRect(item, frame: number), in: base)
        texture.filteringMode = .nearest
        textures[key] = texture
        return texture
    }

    func draw(parent: SKNode, fighter: Fighter, tick: Int, outfit: Outfit, rank: Int, art: GameArt) {
        let facing = CGFloat(fighter.facing)
        let reduced = UIAccessibility.isReduceMotionEnabled
        if !wasGrounded && fighter.grounded { landingTick = tick }
        wasGrounded = fighter.grounded
        let swinging = fighter.action == .strike
        if swinging && !wasSwinging { startTick = tick }
        wasSwinging = swinging
        for node in [mantle, steps, swing, echo, spark, burst] { node.isHidden = true }
        guard fighter.health > 0 else { return }
        func display(_ node: SKSpriteNode, _ item: Cosmetic, _ index: Int, at x: CGFloat, _ y: CGFloat,
                     size: CGFloat, depth: CGFloat, alpha: CGFloat = 1) {
            guard let texture = frame(item, index, art) else { return }
            if node.parent !== parent {
                node.removeFromParent()
                parent.addChild(node)
            }
            node.texture = texture
            node.position = CGPoint(x: facing * x, y: y)
            let aspect = texture.size().width / max(1, texture.size().height)
            node.size = CGSize(width: size * aspect, height: size)
            node.xScale = facing
            node.zPosition = depth
            node.alpha = alpha
            let tint = WardrobeArt.tint(item)
            node.color = tint ?? .white
            node.colorBlendFactor = tint == nil ? 0 : 1
            node.isHidden = false
        }
        if let item = outfit.mantle {
            display(mantle, item, reduced ? 3 : tick / 5, at: -14, 54, size: 93, depth: -0.5, alpha: 0.84)
        }
        if let item = outfit.steps, tick - landingTick < (reduced ? 7 : 18) {
            display(steps, item, reduced ? 3 : (tick - landingTick) / 2, at: -5, 12, size: 88, depth: 0.1)
        }
        guard let blade = outfit.blade else { return }
        if swinging {
            display(swing, blade, reduced ? 3 : min(5, (tick - startTick) / 2),
                    at: 75, 54, size: 122, depth: 0.2, alpha: 0.88)
        }
        if outfit.matchedTheme != nil, let item = outfit.steps, tick - startTick < WardrobeArt.frameCount(item) {
            display(burst, item, reduced ? 3 : tick - startTick, at: 90, 88, size: 78, depth: 0.3)
        }
        if blade == .moonsteel && rank >= 2 && tick - impactTick < (reduced ? 7 : 14) {
            display(spark, .wisp, reduced ? 3 : (tick - impactTick) / 2, at: 90, 54, size: 72, depth: 0.3)
        }
        if blade == .moonsteel && rank >= 3 && !reduced && (6..<18).contains(tick - finishTick) {
            display(echo, blade, (tick - finishTick - 6) / 2, at: 66, 49, size: 116,
                    depth: 0.1, alpha: CGFloat(18 - tick + finishTick) / 19)
        }
    }
}
