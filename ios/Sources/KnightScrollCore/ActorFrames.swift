import Foundation

public enum ActorKind: String, CaseIterable, Sendable {
    case knight, skeleton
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

public struct ActorFrame: Sendable {
    public let texture: String
    fileprivate let rows: [[Range<Int>]]
    fileprivate let occupiedBounds: (left: Int, right: Int, top: Int, bottom: Int)

    fileprivate init(texture: String, rows: [[Range<Int>]]) {
        self.texture = texture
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
        guard manifest.version == 1, manifest.alphaThreshold == 127,
              (1...512).contains(manifest.width), (1...512).contains(manifest.height),
              manifest.width.isMultiple(of: 2), manifest.anchorX == manifest.width / 2, (0...manifest.height).contains(manifest.anchorY) else {
            throw ManifestError.invalid
        }
        for actor in ActorKind.allCases {
            let poses = manifest.actors[actor.rawValue]
            for pose in ActorPose.allCases {
                if (actor == .knight && pose == .react) || (actor == .skeleton && pose == .jump) { continue }
                guard let frames = poses?[pose.rawValue], !frames.isEmpty else { throw ManifestError.invalid }
            }
        }
        let decoded = try manifest.actors.mapValues { poses in
            try poses.mapValues { frames in
                try frames.map { frame in
                    guard frame.texture.hasSuffix(".png") else { throw ManifestError.invalid }
                    var rows = Array(repeating: [Range<Int>](), count: manifest.height)
                    for run in frame.runs {
                        guard run.count == 3, rows.indices.contains(run[0]),
                              run[1] >= 0, run[1] < run[2], run[2] <= manifest.width,
                              (rows[run[0]].last?.upperBound ?? 0) <= run[1] else {
                            throw ManifestError.invalid
                        }
                        rows[run[0]].append(run[1]..<run[2])
                    }
                    return ActorFrame(texture: frame.texture, rows: rows)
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
        let aTop = first.y + Double(anchorY - a.occupiedBounds.top) * first.scale
        let aBottom = first.y + Double(anchorY - a.occupiedBounds.bottom) * first.scale
        let bTop = second.y + Double(anchorY - b.occupiedBounds.top) * second.scale
        let bBottom = second.y + Double(anchorY - b.occupiedBounds.bottom) * second.scale

        let aLeft = leftEdge(a.occupiedBounds.left, a.occupiedBounds.right, at: first)
        let bLeft = leftEdge(b.occupiedBounds.left, b.occupiedBounds.right, at: second)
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
                    let xA = leftEdge(spanA.lowerBound, spanA.upperBound, at: first)
                    let endA = xA + Double(spanA.count) * first.scale
                    for spanB in b.rows[rowB] {
                        let xB = leftEdge(spanB.lowerBound, spanB.upperBound, at: second)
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

    private func leftEdge(_ start: Int, _ end: Int, at placement: ActorPlacement) -> Double {
        let offset = placement.facing < 0 ? anchorX - end : start - anchorX
        return placement.x + Double(offset) * placement.scale
    }

    /// Geometry for unit fixtures or a missing asset manifest. The app ships the original masks.
    public static let fallback: ActorFrames = {
        let counts: [String: [String: Int]] = [
            "knight": ["idle": 10, "run": 10, "jump": 3, "attack": 4, "hit": 3, "death": 10],
            "skeleton": ["idle": 11, "run": 13, "attack": 18, "hit": 8, "death": 15, "react": 4]
        ]
        let actors = counts.mapValues { counts in
            counts.mapValues { count in (0..<count).map { _ in
                ActorFrame(texture: "", rows: (0..<96).map { (50..<86).contains($0) ? [62..<83] : [] })
            } }
        }
        var withAttacks = actors
        for actor in ActorKind.allCases {
            let key = actor.rawValue
            let attack = withAttacks[key]![ActorPose.attack.rawValue]!
            withAttacks[key]?[ActorPose.attack.rawValue] = attack.map { _ in
                ActorFrame(texture: "", rows: (0..<96).map { row in
                    if (55..<67).contains(row) { return [62..<(actor == .knight ? 110 : 104)] }
                    return (50..<86).contains(row) ? [62..<83] : []
                })
            }
        }
        return ActorFrames(width: 144, height: 96, anchorX: 72, anchorY: 86, actors: withAttacks)
    }()
}
