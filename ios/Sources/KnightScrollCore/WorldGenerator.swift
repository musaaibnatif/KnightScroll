public enum OpeningDifficulty: String, Codable, Sendable {
    case standard
    case gentle
}

public struct Surface: Hashable, Sendable {
    public let startX: Double
    public let endX: Double
    public let y: Double
    public let oneWay: Bool
}

public struct EnemySpawn: Hashable, Sendable {
    public let id: Int
    public let x: Double
    public let y: Double
    public let isBoss: Bool
}

public enum SectionKind: CaseIterable, Hashable, Sendable {
    case gate, road, rampart, bridge, crossing, garrison
}

public struct WorldSection: Hashable, Sendable {
    public let index: Int
    public let surfaces: [Surface]
    public let enemies: [EnemySpawn]
    public let kind: SectionKind

    public var hasFork: Bool { kind == .gate || kind == .rampart }
}

public struct WorldGenerator: Sendable {
    public static let sectionWidth: Double = 1_536
    public let seed: UInt64

    public init(seed: UInt64, opening _: OpeningDifficulty = .standard) {
        self.seed = seed
    }

    public func section(at index: Int) -> WorldSection {
        precondition(index >= 0)
        let start = Double(index) * Self.sectionWidth
        let width = Self.sectionWidth
        let variation = Double(Self.mix(seed &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15) % 4) * 16
        let kind = kind(at: index)

        func floor(_ left: Double, _ right: Double) -> Surface {
            Surface(startX: start + left, endX: start + right, y: 0, oneWay: false)
        }

        func platform(_ left: Double, _ right: Double, _ height: Double) -> Surface {
            Surface(startX: start + left, endX: start + right, y: height, oneWay: true)
        }

        func enemy(_ x: Double, slot: Int = 0, boss: Bool = false) -> EnemySpawn {
            EnemySpawn(id: index * 2 + slot, x: start + x, y: 0, isBoss: boss)
        }

        let surfaces: [Surface]
        let enemies: [EnemySpawn]
        switch kind {
        case .gate:
            surfaces = [floor(0, width), platform(320, 464, 56), platform(418, 764, 104), platform(710, 886, 56)]
            enemies = [enemy(520)]
        case .road:
            surfaces = [floor(0, width), platform(360 + variation, 520 + variation, 54)]
            enemies = [enemy(740 + variation)]
        case .rampart:
            surfaces = [floor(0, width), platform(300, 462, 54), platform(408, 814 + variation, 100),
                        platform(760 + variation, 960 + variation, 54)]
            enemies = [enemy(560 + variation), enemy(1_180, slot: 1)]
        case .bridge:
            let gap = 702 + variation
            surfaces = [floor(0, gap), floor(gap + 64, width), platform(1_028, 1_246, 54)]
            enemies = [enemy(1_014)]
        case .crossing:
            let firstGap = 474 + variation
            let secondGap = 1_086 - variation
            surfaces = [floor(0, firstGap), floor(firstGap + 76, secondGap), floor(secondGap + 72, width),
                        platform(780, 924, 50)]
            enemies = [enemy(866), enemy(1_364, slot: 1)]
        case .garrison:
            surfaces = [floor(0, width), platform(382, 536, 52), platform(1_112, 1_294, 52)]
            enemies = [enemy(810 + variation, boss: true)]
        }
        return WorldSection(index: index, surfaces: surfaces, enemies: enemies, kind: kind)
    }

    private func kind(at index: Int) -> SectionKind {
        switch index {
        case 0: return .gate
        case 1: return .bridge
        case 2: return .rampart
        case _ where index % 5 == 4: return .garrison
        default:
            // Rotate the four regular patterns between each recurring boss encounter.
            let options: [SectionKind] = [.road, .rampart, .bridge, .crossing]
            let cycle = UInt64(index / 5)
            let shift = Int(Self.mix(seed &+ cycle) % 4)
            return options[(index % 5 + shift) % options.count]
        }
    }

    private static func mix(_ input: UInt64) -> UInt64 {
        var value = input &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
