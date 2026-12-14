import Foundation

public enum Project: String, CaseIterable, Codable, Sendable {
    case bridge, ferry, market, forge, keep

    public var title: String { rawValue.capitalized }

    public var cost: Int {
        switch self {
        case .bridge, .ferry: 2
        case .market, .forge: 3
        case .keep: 4
        }
    }

    public var resident: String {
        switch self {
        case .bridge: "Mara"
        case .ferry: "Ivo"
        case .market: "Nell"
        case .forge: "Orren"
        case .keep: "Ada"
        }
    }
}

public enum District: String, CaseIterable, Codable, Sendable {
    case wall, gatehouse, crypt

    public var title: String { self == .wall ? "Outer Wall" : rawValue.capitalized }
}

public enum Charter: String, CaseIterable, Codable, Sendable {
    case highRoad, riverGuard

    public var title: String { self == .highRoad ? "High Road" : "River Guard" }
}

public struct Banner: Hashable, Codable, Sendable {
    public let district: District
    public let charter: Charter

    public init(district: District, charter: Charter) {
        self.district = district
        self.charter = charter
    }
}

public enum CaptainMemory: String, Codable, Sendable {
    case unknown, bypassed, defeated, lost
}

public enum Technique: String, CaseIterable, Codable, Sendable {
    case falcon, ironOath, reaper

    public var title: String { self == .ironOath ? "Iron Oath" : rawValue.capitalized }
}

public enum CosmeticSlot: String, CaseIterable, Codable, Sendable {
    case blade, mantle, steps

    public var title: String { rawValue.capitalized }
}

public enum CosmeticTheme: String, CaseIterable, Sendable {
    case frost, flame, night, mist, grove, sun

    public var title: String { rawValue.capitalized }
    public var pieces: [Cosmetic] { Cosmetic.allCases.filter { $0.theme == self } }

    public var outfit: Outfit {
        pieces.reduce(Outfit()) { $0.previewing($1) }
    }
}

public enum Cosmetic: String, CaseIterable, Codable, Sendable {
    case moonsteel, ember, amethyst, silver, jade, solar
    case wisp, cinder, twilight, cloud, ivy, halo
    case frostwake, blaze, star, ashfall, leaf, gold

    public var title: String { rawValue.capitalized }

    public var slot: CosmeticSlot {
        switch self {
        case .moonsteel, .ember, .amethyst, .silver, .jade, .solar: .blade
        case .wisp, .cinder, .twilight, .cloud, .ivy, .halo: .mantle
        case .frostwake, .blaze, .star, .ashfall, .leaf, .gold: .steps
        }
    }

    public var theme: CosmeticTheme {
        switch self {
        case .moonsteel, .wisp, .frostwake: .frost
        case .ember, .cinder, .blaze: .flame
        case .amethyst, .twilight, .star: .night
        case .silver, .cloud, .ashfall: .mist
        case .jade, .ivy, .leaf: .grove
        case .solar, .halo, .gold: .sun
        }
    }

    public static let collection = allCases.filter { $0 != .moonsteel }
}

public struct Outfit: Codable, Equatable, Sendable {
    public private(set) var blade: Cosmetic?
    public private(set) var mantle: Cosmetic?
    public private(set) var steps: Cosmetic?

    public init(blade: Cosmetic? = nil, mantle: Cosmetic? = nil, steps: Cosmetic? = nil) {
        self.blade = blade?.slot == .blade ? blade : nil
        self.mantle = mantle?.slot == .mantle ? mantle : nil
        self.steps = steps?.slot == .steps ? steps : nil
    }

    public func previewing(_ item: Cosmetic) -> Outfit {
        var preview = self
        preview[item.slot] = item
        return preview
    }

    /// The matching burst is presentation only. It never changes combat stats.
    public var matchedTheme: CosmeticTheme? {
        guard let theme = blade?.theme, mantle?.theme == theme, steps?.theme == theme else { return nil }
        return theme
    }

    public fileprivate(set) subscript(slot: CosmeticSlot) -> Cosmetic? {
        get {
            switch slot {
            case .blade: blade
            case .mantle: mantle
            case .steps: steps
            }
        }
        set {
            switch slot {
            case .blade: blade = newValue
            case .mantle: mantle = newValue
            case .steps: steps = newValue
            }
        }
    }
}

public enum KingdomJob: String, CaseIterable, Codable, Sendable {
    case street, bridge, ferry
}

/// Only gameplay emits these events. Revival resumes the existing attempt and practice awards nothing.
public enum KingdomEvent: Hashable, Sendable {
    case rescue, crossing
    case job(KingdomJob)
    case ferryMissed, delivery
    case fire(index: Int, district: District)
    case star(id: Int)
    case guardBreak(enemyID: Int, tick: Int = 0)
    case captain(CaptainMemory)
    case banner(Banner)
    case record(Banner, meters: Int)
}

/// The save is a single snapshot. A wallet and a seal count are always derived from the
/// unlocks and earnings in that snapshot, so a restart cannot split a cost from its reward.
public struct Kingdom: Equatable, Codable, Sendable {
    private struct GuardBreak: Hashable, Codable, Sendable {
        let enemyID: Int
        let tick: Int
    }

    private struct Attempt: Equatable, Codable, Sendable {
        var id: UUID?
        var crossed = false
        var fireCount = 0
        var lastStarID: Int?
        var jobDistrict: Int?
        var breaks: Set<GuardBreak> = []
    }

    private var attempt = Attempt()
    public private(set) var crewRescued = false
    public private(set) var projects: Set<Project> = []
    public private(set) var lifetimeSupplies = 0
    public private(set) var jobs: Set<KingdomJob> = []
    public private(set) var parcelDelivered = false
    private var missedCargo: Bool?
    public var ferryMissed: Bool { missedCargo ?? false }
    public private(set) var restored: Set<District> = []
    public private(set) var captain: CaptainMemory = .unknown
    public private(set) var banners: Set<Banner> = []
    public private(set) var latestBanner: Banner?
    private var records: [Banner: Int] = [:]

    public private(set) var fires = 0
    // Optional so pre-trail saves keep their existing wallet and card preview.
    private var lifetimeStars: Int?
    public var stars: Int { lifetimeStars ?? 0 }
    public static let starsPerSeal = 18
    public private(set) var guardBreaks = 0
    private var earnedEcho = false
    public private(set) var equipped = Outfit()
    public private(set) var owned: Set<Cosmetic> = []
    // Optional for saves from before the three-card preview.
    private var deal: [Cosmetic]?

    public init() {}

    public static let supplyCap = Project.allCases.reduce(0) { $0 + $1.cost }
    private var spent: Int { projects.reduce(0) { $0 + $1.cost } }
    public var supplies: Int { max(0, lifetimeSupplies) - spent }

    public var availableDistricts: [District] {
        District.allCases.filter { $0 == .wall || restored.contains($0) }
    }

    public func bestDistance(for banner: Banner) -> Int { records[banner, default: 0] }

    /// A new attempt can reuse the exact same world seed. Its reward ledger is independent.
    public mutating func beginMarch(id: UUID = UUID()) {
        guard attempt.id != id else { return }
        attempt = Attempt(id: id)
    }

    public func canBuild(_ project: Project) -> Bool {
        guard crewRescued, !projects.contains(project), supplies >= project.cost else { return false }
        switch project {
        case .bridge, .ferry: return true
        case .market, .forge: return projects.contains(.bridge) || projects.contains(.ferry)
        case .keep: return projects.count == Project.allCases.count - 1
        }
    }

    @discardableResult
    public mutating func build(_ project: Project) -> Bool {
        guard canBuild(project) else { return false }
        return projects.insert(project).inserted
    }

    private mutating func bank(_ amount: Int) {
        if lifetimeSupplies < Self.supplyCap {
            lifetimeSupplies = min(Self.supplyCap, lifetimeSupplies + amount)
        }
    }

    /// Returns true only if progress changed. Fire indices are one-based across the *entire*
    /// march. The high-water mark stays bounded in memory even on an endless road.
    @discardableResult
    public mutating func apply(_ event: KingdomEvent) -> Bool {
        let previous = self
        switch event {
        case .rescue:
            guard !crewRescued else { return false }
            crewRescued = true
            bank(2)
        case .crossing:
            guard !attempt.crossed, attempt.fireCount == 0 else { return false }
            attempt.crossed = true
            bank(1)
        case .job(let job):
            guard projects.contains(.bridge) || projects.contains(.ferry),
                  job != .bridge || projects.contains(.bridge),
                  job != .ferry || projects.contains(.ferry) else { return false }
            if job == .ferry { missedCargo = nil }
            let district = attempt.fireCount / 3
            if attempt.jobDistrict != district, jobs.insert(job).inserted {
                attempt.jobDistrict = district
                bank(1)
            }
        case .ferryMissed:
            if projects.contains(.ferry) { missedCargo = true }
        case .delivery:
            if projects.contains(.market) { parcelDelivered = true }
        case .fire(let index, let district):
            guard index > 0, index - 1 == attempt.fireCount, fires < Int.max else { return false }
            attempt.fireCount = index
            fires += 1
            if index > 1 || !attempt.crossed { bank(1) }
            if fires == 1 {
                owned.insert(.moonsteel)
                // A player can already be wearing a blade earned from early stars.
                if equipped.blade == nil { equipped[.blade] = .moonsteel }
            }
            if fires.isMultiple(of: 3), sealPreview.isEmpty { dealSeal() }
            if index.isMultiple(of: 3) { restored.insert(district) }
        case .star(let id):
            // A missed star leaves a gap, so compare IDs instead of counting up.
            // Backtracking, a revive and reloading the same attempt cannot pay twice.
            guard id > (attempt.lastStarID ?? -1), stars < Int.max else { return false }
            attempt.lastStarID = id
            lifetimeStars = stars + 1
            if stars.isMultiple(of: Self.starsPerSeal), sealPreview.isEmpty { dealSeal() }
        case .guardBreak(let enemyID, let tick):
            guard equipped.blade == .moonsteel, guardBreaks < 3,
                  attempt.breaks.insert(GuardBreak(enemyID: enemyID, tick: tick)).inserted else { return false }
            guardBreaks += 1
        case .captain(let result):
            guard result != .unknown else { return false }
            captain = result
            if result == .defeated, equipped.blade == .moonsteel, guardBreaks == 3 { earnedEcho = true }
        case .banner(let banner):
            guard projects.contains(.keep), attempt.fireCount >= 3,
                  availableDistricts.contains(banner.district) else { return false }
            banners.insert(banner)
            latestBanner = banner
        case .record(let banner, let meters):
            guard projects.contains(.keep), availableDistricts.contains(banner.district),
                  meters > bestDistance(for: banner) else { return false }
            records[banner] = meters
        }
        return self != previous
    }

    public var moonsteelRank: Int {
        if earnedEcho { return 3 }
        if guardBreaks == 3 { return 2 }
        return owned.contains(.moonsteel) ? 1 : 0
    }

    public var remaining: [Cosmetic] { Cosmetic.collection.filter { !owned.contains($0) } }
    public var openings: Int { owned.count - (owned.contains(.moonsteel) ? 1 : 0) }
    private var earnedSeals: Int {
        min(fires / 3 + stars / Self.starsPerSeal, Cosmetic.collection.count)
    }
    public var seals: Int { max(0, earnedSeals - openings) }
    public var freePick: Bool { openings == 2 || openings == 5 }

    /// Opening the chest only reveals suggestions. A player can also pick any
    /// other unowned effect at the same cost. The offer stays put until a claim.
    public var sealPreview: [Cosmetic] { deal ?? [] }

    private mutating func dealSeal() {
        deal = seals > 0 ? Array(remaining.shuffled().prefix(3)) : nil
    }

    /// Draws use the system RNG, never the layout or combat stream. Opening 3 and 6 require
    /// an explicit unowned choice. Invalid input cannot consume a seal or bypass the odds.
    @discardableResult
    public mutating func openSeal(choice: Cosmetic? = nil, directChoice: Bool = false) -> Cosmetic? {
        guard seals > 0, (choice != nil) == (freePick || directChoice) else { return nil }
        let pool = remaining
        guard let reward = choice ?? pool.randomElement(), pool.contains(reward) else { return nil }
        owned.insert(reward)
        dealSeal()
        return reward
    }

    @discardableResult
    public mutating func equip(_ cosmetic: Cosmetic) -> Bool {
        guard owned.contains(cosmetic), equipped[cosmetic.slot] != cosmetic else { return false }
        equipped[cosmetic.slot] = cosmetic
        return true
    }

    public func completed(_ theme: CosmeticTheme) -> Bool {
        owned.isSuperset(of: theme.pieces)
    }

    /// Never replace part of an outfit on a failed request.
    @discardableResult
    public mutating func wearSet(_ theme: CosmeticTheme) -> Bool {
        guard completed(theme), equipped.matchedTheme != theme else { return false }
        equipped = theme.outfit
        return true
    }

    @discardableResult
    public mutating func unequip(_ slot: CosmeticSlot) -> Bool {
        guard equipped[slot] != nil else { return false }
        equipped[slot] = nil
        return true
    }
}

extension Kingdom {
    static let saveKey = "march.kingdom.v1"
    static let recoveryKey = saveKey + ".recovery"

    private var consistent: Bool {
        guard (spent...Self.supplyCap).contains(lifetimeSupplies),
              projects.isEmpty || (crewRescued && (projects.contains(.bridge) || projects.contains(.ferry))),
              !projects.contains(.keep) || projects.count == Project.allCases.count,
              fires >= 0, (0...fires).contains(attempt.fireCount),
              stars >= 0, attempt.lastStarID.map({ $0 >= 0 && stars > 0 }) ?? true,
              owned.contains(.moonsteel) == (fires > 0), openings <= earnedSeals,
              (0...3).contains(guardBreaks), attempt.breaks.count <= guardBreaks,
              !earnedEcho || guardBreaks == 3 else { return false }
        for slot in CosmeticSlot.allCases {
            if let piece = equipped[slot], piece.slot != slot || !owned.contains(piece) { return false }
        }
        return true
    }

    public static func load(from defaults: UserDefaults = .standard) -> Kingdom {
        let keys = [saveKey, recoveryKey]
        for key in keys {
            guard let data = defaults.data(forKey: key),
                  var snapshot = try? JSONDecoder().decode(Self.self, from: data),
                  snapshot.consistent else { continue }
            // Migrate older saves and repair invalid previews without touching
            // the wallet, unlocks or equipped items.
            let preview = snapshot.sealPreview
            let count = snapshot.seals > 0 ? min(3, snapshot.remaining.count) : 0
            if preview.count != count || Set(preview).count != count || !Set(preview).isSubset(of: snapshot.remaining) {
                snapshot.dealSeal()
                snapshot.save(to: defaults)
            } else {
                // save(to:) writes the primary first. Heal a stale or damaged
                // counterpart before a later launch can undo a purchase.
                let other = key == saveKey ? recoveryKey : saveKey
                if defaults.data(forKey: other) != data { defaults.set(data, forKey: other) }
            }
            return snapshot
        }
        // Neither copy decoded. Keep one rescue slot per entry for later repair,
        // even if the next march writes a fresh save. Never grow a history.
        for key in keys {
            let archive = key + ".damaged"
            if let data = defaults.data(forKey: key), defaults.data(forKey: archive) != data {
                defaults.set(data, forKey: archive)
            }
        }
        return Kingdom()
    }

    /// Store a complete second copy for a damaged primary entry. An interrupted reveal
    /// always reopens with its award already present in the Armory.
    @discardableResult
    public func save(to defaults: UserDefaults = .standard) -> Bool {
        guard consistent, let data = try? JSONEncoder().encode(self) else { return false }
        defaults.set(data, forKey: Self.saveKey)
        defaults.set(data, forKey: Self.recoveryKey)
        return true
    }
}
