import Foundation

public enum ActorKind: String, CaseIterable, Sendable {
    case knight, skeleton, hound, skull, mage

    fileprivate var counts: [ActorPose: Int] {
        switch self {
        case .knight: [.idle: 10, .run: 10, .jump: 3, .attack: 4, .hit: 3, .death: 10]
        case .skeleton: [.idle: 11, .run: 13, .attack: 18, .hit: 8, .death: 15, .react: 4]
        case .hound: [.idle: 6, .run: 5, .attack: 6, .death: 6]
        case .skull: [.idle: 8, .death: 6]
        case .mage: [.idle: 5, .attack: 10, .death: 6]
        }
    }

    fileprivate var usesStrip: Bool { self != .knight && self != .skeleton }
}

public enum ActorPose: String, CaseIterable, Sendable {
    case idle, run, jump, attack, hit, death, react
}

public struct ActorPlacement: Sendable {
    public let actor: ActorKind
    public let pose: ActorPose
    public let index: Int
    public let x: Double
    public let y: Double
    public let facing: Int
    public let scale: Double

    public init(actor: ActorKind, pose: ActorPose, index: Int, x: Double, y: Double, facing: Int, scale: Double) {
        self.actor = actor
        self.pose = pose
        self.index = index
        self.x = x
        self.y = y
        self.facing = facing
        self.scale = scale
    }
}

/// One cell of a left-facing horizontal sheet. Coordinates start at the
/// top-left of the selected cell, even when it has a transparent margin.
public struct ActorStrip: Decodable, Equatable, Sendable {
    public let index: Int
    public let count: Int
    public let width: Int
    public let height: Int
    public let anchorX: Int
    public let anchorY: Int

    fileprivate var valid: Bool {
        (1...512).contains(count) && (0..<count).contains(index) &&
        (1...512).contains(width) && (1...512).contains(height) &&
        (0...width).contains(anchorX) && (0...height).contains(anchorY)
    }
}

public struct ActorFrame: Sendable {
    public let texture: String
    public let strip: ActorStrip?
    fileprivate let rows: [[Range<Int>]]
    fileprivate let occupiedBounds: (left: Int, right: Int, top: Int, bottom: Int)

    fileprivate init(texture: String, strip: ActorStrip? = nil, rows: [[Range<Int>]]) {
        self.texture = texture
        self.strip = strip
        self.rows = rows
        let occupied = rows.indices.filter { !rows[$0].isEmpty }
        let left = occupied.compactMap { rows[$0].first?.lowerBound }.min() ?? 0
        let right = occupied.compactMap { rows[$0].last?.upperBound }.max() ?? 0
        occupiedBounds = (left, right, occupied.first ?? 0, (occupied.last ?? -1) + 1)
    }
}

/// Each opaque row is stored as horizontal spans. Rendering and collision use the same
/// source frame, foot pivot, facing, and scale.
public struct ActorFrames: Sendable {
    public let width: Int
    public let height: Int
    public let anchorX: Int
    public let anchorY: Int
    private let actors: [String: [String: [ActorFrame]]]

    private struct Manifest: Decodable {
        struct Frame: Decodable {
            let texture: String
            let strip: ActorStrip?
            let runs: [[Int]]
        }
        let version: Int
        let width: Int
        let height: Int
        let anchorX: Int
        let anchorY: Int
        let alphaThreshold: Int
        let actors: [String: [String: [Frame]]]
    }

    private enum ManifestError: Error { case invalid }

    public init(data: Data) throws {
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard (1...2).contains(manifest.version), manifest.alphaThreshold == 127,
              (1...512).contains(manifest.width), (1...512).contains(manifest.height),
              manifest.width.isMultiple(of: 2), manifest.anchorX == manifest.width / 2, (0...manifest.height).contains(manifest.anchorY) else {
            throw ManifestError.invalid
        }
        var decoded: [String: [String: [ActorFrame]]] = [:]
        for actor in ActorKind.allCases {
            if manifest.version == 1 && actor.usesStrip {
                decoded[actor.rawValue] = Self.fallback.actors[actor.rawValue]
                continue
            }
            let poses = manifest.actors[actor.rawValue]
            for (pose, count) in actor.counts {
                guard let frames = poses?[pose.rawValue], frames.count == count else { throw ManifestError.invalid }
                decoded[actor.rawValue, default: [:]][pose.rawValue] = try frames.map { frame in
                    guard frame.texture.hasSuffix(".png"), !frame.runs.isEmpty,
                          actor.usesStrip == (frame.strip != nil),
                          frame.strip?.valid != false else { throw ManifestError.invalid }
                    let width = frame.strip?.width ?? manifest.width
                    var rows = Array(repeating: [Range<Int>](), count: frame.strip?.height ?? manifest.height)
                    for run in frame.runs {
                        guard run.count == 3, rows.indices.contains(run[0]),
                              run[1] >= 0, run[1] < run[2], run[2] <= width,
                              (rows[run[0]].last?.upperBound ?? 0) <= run[1] else {
                            throw ManifestError.invalid
                        }
                        rows[run[0]].append(run[1]..<run[2])
                    }
                    return ActorFrame(texture: frame.texture, strip: frame.strip, rows: rows)
                }
            }
        }
        self.init(width: manifest.width, height: manifest.height, anchorX: manifest.anchorX,
                  anchorY: manifest.anchorY, actors: decoded)
    }

    private init(width: Int, height: Int, anchorX: Int, anchorY: Int, actors: [String: [String: [ActorFrame]]]) {
        self.width = width
        self.height = height
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.actors = actors
    }

    public func count(actor: ActorKind, pose: ActorPose) -> Int {
        frames(actor: actor, pose: pose).count
    }

    public func frame(actor: ActorKind, pose: ActorPose, index: Int) -> ActorFrame {
        let animation = frames(actor: actor, pose: pose)
        return animation[min(max(index, 0), animation.count - 1)]
    }

    private func frames(actor: ActorKind, pose: ActorPose) -> [ActorFrame] {
        let poses = actors[actor.rawValue]!
        if let frames = poses[pose.rawValue], !frames.isEmpty { return frames }
        return poses[ActorPose.idle.rawValue]!
    }

    public func overlap(_ first: ActorPlacement, _ second: ActorPlacement) -> Bool {
        guard first.scale > 0, second.scale > 0 else { return false }
        let a = frame(actor: first.actor, pose: first.pose, index: first.index)
        let b = frame(actor: second.actor, pose: second.pose, index: second.index)
        let aY = a.strip?.anchorY ?? anchorY
        let bY = b.strip?.anchorY ?? anchorY
        let aTop = first.y + Double(aY - a.occupiedBounds.top) * first.scale
        let aBottom = first.y + Double(aY - a.occupiedBounds.bottom) * first.scale
        let bTop = second.y + Double(bY - b.occupiedBounds.top) * second.scale
        let bBottom = second.y + Double(bY - b.occupiedBounds.bottom) * second.scale

        let aLeft = leftEdge(a.occupiedBounds.left, a.occupiedBounds.right, in: a, at: first)
        let bLeft = leftEdge(b.occupiedBounds.left, b.occupiedBounds.right, in: b, at: second)
        guard aLeft < bLeft + Double(b.occupiedBounds.right - b.occupiedBounds.left) * second.scale,
              bLeft < aLeft + Double(a.occupiedBounds.right - a.occupiedBounds.left) * first.scale,
              min(aTop, bTop) > max(aBottom, bBottom) else { return false }

        // Walk only rows from the two masks that can intersect vertically.
        var rowA = a.occupiedBounds.top
        var rowB = b.occupiedBounds.top
        var topA = aTop
        var topB = bTop
        while rowA < a.occupiedBounds.bottom, rowB < b.occupiedBounds.bottom {
            let bottomA = topA - first.scale
            let bottomB = topB - second.scale
            if min(topA, topB) > max(bottomA, bottomB) {
                for spanA in a.rows[rowA] {
                    let xA = leftEdge(spanA.lowerBound, spanA.upperBound, in: a, at: first)
                    let endA = xA + Double(spanA.count) * first.scale
                    for spanB in b.rows[rowB] {
                        let xB = leftEdge(spanB.lowerBound, spanB.upperBound, in: b, at: second)
                        if xB < endA, xA < xB + Double(spanB.count) * second.scale { return true }
                    }
                }
            }
            if bottomA >= bottomB {
                rowA += 1
                topA = bottomA
            }
            if bottomB >= bottomA {
                rowB += 1
                topB = bottomB
            }
        }
        return false
    }

    private func leftEdge(_ start: Int, _ end: Int, in frame: ActorFrame, at placement: ActorPlacement) -> Double {
        let pivot = frame.strip?.anchorX ?? anchorX
        // The original actors face right. The unmodified creature sheets face left.
        let mirrored = (placement.facing < 0) != (frame.strip != nil)
        let offset = mirrored ? pivot - end : start - pivot
        return placement.x + Double(offset) * placement.scale
    }

    /// Geometry for unit fixtures or a missing asset manifest. The app ships the original masks.
    public static let fallback: ActorFrames = {
        var actors: [String: [String: [ActorFrame]]] = [:]
        for actor in ActorKind.allCases {
            for (pose, count) in actor.counts {
                let rows: [[Range<Int>]] = (0..<96).map { row in
                    switch actor {
                    case .hound: return (62..<86).contains(row) ? [52..<92] : []
                    case .skull: return (0..<86).contains(row) ? [37..<107] : []
                    case .mage: return (44..<86).contains(row) ? [56..<88] : []
                    case .knight, .skeleton:
                        if pose == .attack && (55..<67).contains(row) { return [62..<(actor == .knight ? 110 : 104)] }
                        return (50..<86).contains(row) ? [62..<83] : []
                    }
                }
                actors[actor.rawValue, default: [:]][pose.rawValue] =
                    Array(repeating: ActorFrame(texture: "", rows: rows), count: count)
            }
        }
        return ActorFrames(width: 144, height: 96, anchorX: 72, anchorY: 86, actors: actors)
    }()
}
