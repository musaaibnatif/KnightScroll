public enum EncounterOrder: String, Codable, Sendable {
    case fixed, varied
}

public enum PickupKind: String, CaseIterable, Codable, Sendable {
    case speed, damage, shield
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
    public let isElite: Bool
    public let tier: Int
    public internal(set) var role: EnemyRole = .skeleton
}

public struct ChestSpawn: Hashable, Sendable {
    public let id: Int
    public let x: Double
    public let guardID: Int?
    public internal(set) var y: Double = 0
}

public struct PickupSpawn: Hashable, Sendable {
    public let id: Int
    public let x: Double
    public let kind: PickupKind
    public internal(set) var y: Double = 0
}

public enum SectionKind: CaseIterable, Hashable, Sendable {
    case duel, cleave, elite, guardedChest, relief, mixedPatrol
}

public struct WorldSection: Hashable, Sendable {
    public let index: Int
    public let surfaces: [Surface]
    public let enemies: [EnemySpawn]
    public let chest: ChestSpawn?
    public let pickup: PickupSpawn?
    public let kind: SectionKind
    public internal(set) var room: RoadRoom?
    public internal(set) var ceiling: Surface?
}

public struct WorldGenerator: Sendable {
    public static let sectionWidth = 1_500.0
    public let seed: UInt64
    public let order: EncounterOrder
    public let plan: RoadPlan?

    private static let introduction: [SectionKind] = [.duel, .cleave, .elite, .guardedChest, .relief]
    private static let cycle: [SectionKind] = [.duel, .cleave, .relief, .elite, .mixedPatrol, .guardedChest, .relief]

    public init(seed: UInt64, order: EncounterOrder = .varied, plan: RoadPlan? = nil) {
        self.seed = seed
        self.order = order
        self.plan = plan
    }

    public func section(at index: Int) -> WorldSection {
        precondition(index >= 0)
        if let plan { return roadSection(at: index, plan: plan) }
        let source = templateIndex(for: index)
        let kind = Self.kind(at: source)
        let start = Double(index) * Self.sectionWidth
        let floor = Surface(startX: start, endX: start + Self.sectionWidth, y: 0, oneWay: false)

        // Keep formation and item rolls with their template when its position in the cycle changes.
        let variation = Self.mix(seed &+ UInt64(source))
        let center = index == 0 ? 520.0 : 750 + Double(variation % 161) - 80
        let baseID = index * 8
        func enemy(at offset: Double, slot: Int = 0, elite: Bool = false) -> EnemySpawn {
            let x = start + offset
            return EnemySpawn(id: baseID + slot, x: x, y: 0, isElite: elite, tier: Self.tier(atX: x))
        }

        let enemies: [EnemySpawn]
        var chest: ChestSpawn?
        var pickup: PickupSpawn?
        switch kind {
        case .duel:
            enemies = [enemy(at: center)]
        case .cleave:
            // Two normals enter sword range together, giving the player a chance to cleave both.
            enemies = [enemy(at: center), enemy(at: center + 36, slot: 1)]
        case .elite:
            enemies = [enemy(at: center, elite: true)]
        case .guardedChest:
            let guardian = enemy(at: center, elite: true)
            enemies = [guardian]
            chest = ChestSpawn(id: baseID + 4, x: guardian.x + 90, guardID: guardian.id)
        case .relief:
            enemies = []
            let items = PickupKind.allCases
            let item = items[Int((variation >> 8) % UInt64(items.count))]
            pickup = PickupSpawn(id: baseID + 5, x: start + center, kind: item)
        case .mixedPatrol:
            enemies = [enemy(at: center), enemy(at: center + 36, slot: 1),
                       enemy(at: center + 230, slot: 2, elite: true)]
        }

        // The completed game also rolls an ordinary, unguarded chest on eligible chunks.
        // Use a separate roll so making a chest rare does not also pin its enemies in place.
        if index >= Self.introduction.count, chest == nil, pickup == nil {
            let chestRoll = Self.mix(variation ^ 0xC43E_9A21_D750_B86F)
            if chestRoll % 100 < 12 {
                let chestX = start + 1_145 + Double((chestRoll >> 8) % 121)
                chest = ChestSpawn(id: baseID + 4, x: chestX, guardID: nil)
            }
        }
        return WorldSection(index: index, surfaces: [floor], enemies: enemies, chest: chest,
                            pickup: pickup, kind: kind)
    }

    private static func kind(at index: Int) -> SectionKind {
        if index < introduction.count { return introduction[index] }
        return cycle[(index - introduction.count) % cycle.count]
    }

    static func tier(atX x: Double) -> Int {
        let meters = (x - GameSession.startX) / GameSession.pointsPerMeter
        return min(5, max(0, Int(meters / 200)))
    }

    private func templateIndex(for index: Int) -> Int {
        guard order == .varied, index >= Self.introduction.count, Self.kind(at: index) != .relief else {
            return index
        }
        let blockStart = index - (index - Self.introduction.count) % Self.cycle.count
        let tier = Self.tier(atX: Double(index) * Self.sectionWidth)
        let slots = (blockStart..<(blockStart + Self.cycle.count)).filter { candidate in
            let start = Double(candidate) * Self.sectionWidth
            // A template straddling a tier boundary keeps its slot. Recovery sections also stay spaced.
            return Self.kind(at: candidate) != .relief && Self.tier(atX: start) == tier &&
                Self.tier(atX: start + Self.sectionWidth) == tier
        }
        guard slots.count > 1, let position = slots.firstIndex(of: index) else { return index }
        var shuffled = slots
        var state = seed &+ UInt64(blockStart)
        for last in stride(from: shuffled.count - 1, through: 1, by: -1) {
            state = Self.mix(state)
            shuffled.swapAt(last, Int(state % UInt64(last + 1)))
        }
        return shuffled[position]
    }

    static func mix(_ input: UInt64) -> UInt64 {
        var value = input &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
