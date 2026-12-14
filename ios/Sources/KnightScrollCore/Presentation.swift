import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Rendering can run faster than combat. Samples never advance the simulation or
/// blend sprite cells. Discontinuities (respawns, boarding, scene changes) snap.
public struct MotionTrack: Sendable {
    private var previous: CGPoint?
    public private(set) var current: CGPoint?

    public init() {}

    public mutating func move(to point: CGPoint, continuous: Bool = true) {
        previous = continuous ? current : nil
        current = point
    }

    public func sample(_ fraction: Double) -> CGPoint {
        guard let current else { return .zero }
        guard let previous, fraction < 1,
              abs(current.x - previous.x) <= 64, abs(current.y - previous.y) <= 64 else { return current }
        let t = max(0, fraction)
        return CGPoint(x: previous.x + (current.x - previous.x) * t,
                       y: previous.y + (current.y - previous.y) * t)
    }
}

/// Advance once per simulation step. Display refreshes only sample this track.
public struct RoadCamera: Sendable {
    public private(set) var motion = MotionTrack()
    public init() {}

    public mutating func follow(playerX: Double, width: Double, leadingInset: Double,
                                simple: Bool, classicRoad: Bool, aboard: Bool,
                                reduced: Bool, reset: Bool = false) {
        let old = reset ? nil : motion.current
        let center = old.map { Double($0.x) } ?? playerX + width * 0.15
        let x = min(max(center, playerX + width * 0.06), playerX + width * 0.22)
        // A manual retreat to x=0 must leave space for the whole left-facing slash.
        let apron = simple ? max(0, leadingInset + 60 - GameSession.startX) : 160 + leadingInset
        let y = classicRoad ? 194.0 : (aboard ? 108.0 : 149.0)
        let oldY = old.map { Double($0.y) } ?? y
        motion.move(to: CGPoint(x: max(width / 2 - apron, x),
                                y: reduced ? y : oldY + (y - oldY) * 0.14),
                    continuous: !reset && (!reduced || oldY == y))
    }
}

public enum DisplayRate {
    public static func requested(highRefresh: Bool, maximum: Int, lowPower: Bool,
                                 thermalPressure: Bool) -> Int {
        highRefresh && maximum >= 120 && !lowPower && !thermalPressure ? 120 : 60
    }
}
