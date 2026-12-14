/// The center of the pickup in the same world coordinates as the knight's feet.
public struct RoadStar: Equatable, Sendable {
    public let id: Int
    public let x: Double
    public let y: Double
}

/// Authored gaps between encounters, clear of the crossing posts and watchfires.
/// A normal jump travels 280 points. Start just before the first star and the
/// knight will crest by the middle one, even when the speed pickup is active.
struct StarTrail {
    private static let centers = [4_630.0, 7_330, 10_340, 13_800, 23_720]
    private(set) var visible: [RoadStar] = []
    private(set) var collected = 0
    private var lastID = 0

    // Rebuild only when the streamed sections change. One high-water mark
    // retires skipped stars behind a catch and survives backtracking/revival.
    mutating func load(_ sections: [WorldSection]) {
        visible.removeAll(keepingCapacity: true)
        for section in sections {
            let district = section.index / RoadState.sectionsPerDistrict
            let room = section.index % RoadState.sectionsPerDistrict
            for (arc, center) in Self.centers.enumerated() where Int(center / WorldGenerator.sectionWidth) == room {
                let start = Double(district) * RoadState.districtWidth + center
                for offset in 0..<3 {
                    let id = (district * Self.centers.count + arc) * 3 + offset + 1
                    guard id > lastID else { continue }
                    visible.append(RoadStar(id: id, x: start + Double(offset - 1) * 100,
                                            y: offset == 1 ? 150 : 110))
                }
            }
        }
    }

    mutating func collect(with player: Fighter) -> RoadStar? {
        // Allow contact from boots to helmet, independent of the animation
        // frame. Walking underneath or swinging a longer blade can't collect.
        guard !player.grounded, let star = visible.first(where: {
            abs($0.x - player.x) <= 46 && (0...94).contains($0.y - player.y)
        }) else { return nil }
        lastID = star.id
        collected += 1
        visible.removeAll { $0.id <= lastID }
        return star
    }
}
