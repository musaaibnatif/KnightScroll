public enum EnemyRole: String, Codable, Sendable {
    case skeleton, sentry, rusher, captain, hound, skull, mage

    public static let bestiary: [EnemyRole] = [.hound, .skull, .mage]

    public var title: String {
        switch self {
        case .hound: "Ash Hound"
        case .skull: "Pyre Skull"
        case .mage: "Ember Mage"
        case .skeleton: "Skeleton"
        case .rusher: "Rusher"
        case .sentry: "Sentry"
        case .captain: "Captain"
        }
    }

    public var advice: String {
        switch self {
        case .hound: "Jump as it leaps"
        case .skull: "Run under the dive"
        case .mage: "Strike the fireball back"
        case .sentry: "Strike on the way down"
        case .rusher: "Jump over the rush"
        case .captain: "Watch for a change in stance"
        case .skeleton: "Counter after a miss"
        }
    }
}

public enum Opening: String, CaseIterable, Codable, Sendable {
    case duel, ramp, sentry, hunt, dive, spell

    /// A new march changes the very first encounter. A retry reuses the stored choice.
    public static func next(seed: UInt64, excluding previous: Opening?) -> Opening {
        let options = allCases.filter { $0 != previous }
        return options[Int(WorldGenerator.mix(seed) % UInt64(options.count))]
    }
}

/// A fixed snapshot. Saving a project mid-session must never change streamed terrain.
public struct RoadPlan: Codable, Equatable, Sendable {
    public let district: District
    public let charter: Charter?
    public let opening: Opening
    public let reserved: Technique?
    public let practice: Bool
    public let opponent: EnemyRole?
    public let projects: Set<Project>
    public let crewRescued: Bool
    public let jobs: Set<KingdomJob>
    public let restored: Set<District>
    public let captain: CaptainMemory
    public let simpleControls: Bool
    public let learnControls: Bool

    public init(kingdom: Kingdom = Kingdom(), district: District = .wall, charter: Charter? = nil,
                opening: Opening = .duel, reserved: Technique? = nil, practice: Bool = false,
                opponent: EnemyRole? = nil, simpleControls: Bool = false,
                learnControls: Bool = false) {
        self.district = district
        self.charter = practice ? nil : charter
        self.simpleControls = simpleControls
        self.learnControls = simpleControls && learnControls && !practice
        self.opening = self.learnControls ? .duel : opening
        self.opponent = practice ? opponent.flatMap { EnemyRole.bestiary.contains($0) ? $0 : nil } : nil
        self.reserved = self.opponent == nil ? reserved : nil
        self.practice = practice
        projects = kingdom.projects
        crewRescued = kingdom.crewRescued
        jobs = kingdom.jobs
        restored = kingdom.restored
        captain = kingdom.captain
    }

    public var hasSecondFerry: Bool {
        projects.contains(.ferry) && (charter == .riverGuard || jobs.contains(.ferry))
    }

    public func district(at districtIndex: Int) -> District {
        let rotation: [District] = [.wall, .gatehouse, .crypt]
        let first = rotation.firstIndex(of: district) ?? 0
        return rotation[(first + max(0, districtIndex) % rotation.count) % rotation.count]
    }

    public func isRestored(at districtIndex: Int) -> Bool {
        // A full circuit in this run has already lit the three fires here, even
        // though the original retry snapshot predates those completions.
        districtIndex >= 3 || restored.contains(district(at: districtIndex))
    }
}

/// All rooms meet at street level. The district determines the shape and threat
/// of the four reusable rooms between fixed story landmarks.
public struct RoadRoom: Hashable, Sendable {
    public let district: District
    public let title: String
}
