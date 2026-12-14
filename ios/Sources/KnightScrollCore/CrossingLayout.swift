import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// SpriteKit projects the frozen post into the full view. All returned frames
/// are local to the HUD, whose origin can differ on either landscape side.
public struct CrossingLayout {
    public let panel: CGRect
    public let landmark: CGRect?

    public init(_ route: Crossing, post: CGPoint, scale: CGFloat, safeArea: CGRect) {
        let x = post.x - safeArea.minX
        let ground = post.y - safeArea.minY
        let bounds = CGRect(origin: .zero, size: safeArea.size)
        let width = min(190, max(124, bounds.width * 0.22))
        let height = min(80, max(60, bounds.height * 0.16))
        let center = x + (route == .ferry ? -258 : 250) * scale
        let streetTop = min(ground, bounds.height - height - 3)
        let top = route == .street ? streetTop : ground - 55 * scale - height
        panel = CGRect(x: min(bounds.width - width - 8, max(8, center - width / 2)),
                       y: max(58, top), width: width, height: height)

        // Match RoadScenery's 92-point ship and the first walkable beam.
        // Keep these separate from the panels so tapping empty sky does nothing.
        let art: CGRect
        switch route {
        case .ferry:
            // The deck starts 300 units behind the post, at y = -36. The
            // bottom-center of the ship is 42 across and 12 below the deck.
            art = CGRect(x: x - 304 * scale, y: ground - 44 * scale,
                         width: 92 * scale, height: 92 * scale)
        case .bridge:
            let start = CGFloat(WorldGenerator.sectionWidth - RoadState.firstPost + 345)
            art = CGRect(x: x + start * scale, y: ground - 54 * scale,
                         width: (810 - 345) * scale, height: 19 * scale)
        case .street:
            landmark = nil
            return
        }

        let visible = art.intersection(bounds)
        guard !visible.isNull, !visible.isEmpty else {
            landmark = nil
            return
        }
        let hitWidth = max(44, visible.width)
        let hitHeight = max(44, visible.height)
        let bottom = route == .bridge ? streetTop - 2 : bounds.height
        landmark = CGRect(x: max(0, min(bounds.width - hitWidth, visible.midX - hitWidth / 2)),
                          y: min(bottom - hitHeight, visible.midY - hitHeight / 2),
                          width: hitWidth, height: hitHeight)
    }
}
