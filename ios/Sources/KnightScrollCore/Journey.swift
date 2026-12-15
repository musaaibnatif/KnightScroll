/// A safe pause in the live simulation. Offers depend on layout and previously
/// selected techniques, never on the random draws used for hits or cosmetics.
public struct FireOffer: Equatable, Sendable {
    public let index: Int
    public let district: District
    public let held: [Technique]
    public let techniques: [Technique]
    public let recover: Bool
    public let captainShield: Bool

    init(index: Int, district: District, held: [Technique], health: Int,
         seed: UInt64, reserved: Technique?, defeatedCaptain: Bool) {
        self.index = index
        self.district = district
        self.held = held
        recover = health < 100
        var available = Technique.allCases.filter { !held.contains($0) }
        var ordered: [Technique] = []
        if index == 1, let reserved, available.contains(reserved) {
            ordered.append(reserved)
            available.removeAll { $0 == reserved }
        }
        var roll = seed ^ UInt64(index) ^ 0x361AF552
        while !available.isEmpty {
            roll = WorldGenerator.mix(roll)
            ordered.append(available.remove(at: Int(roll % UInt64(available.count))))
        }
        let standardCount = health < 100 ? 1 : 2
        // At two held techniques there's only one unowned technique. The
        // captain still grants an extra option when no distinct one remains.
        captainShield = defeatedCaptain && ordered.count <= standardCount
        techniques = Array(ordered.prefix(standardCount + (defeatedCaptain ? 1 : 0)))
    }

    /// An automatic stop spends exactly one offer and never replaces an equipped skill.
    /// Use the same seeded order as the manual menu, independent of combat and cosmetics.
    public func automaticChoice(reserved: Technique?) -> (technique: Technique?, heal: Bool, shield: Bool) {
        if index == 1, held.count < 2, let reserved, techniques.contains(reserved) {
            return (reserved, false, false)
        }
        if recover { return (nil, true, false) }
        if held.count < 2, let skill = techniques.first { return (skill, false, false) }
        return (nil, false, captainShield)
    }
}

/// Per-attempt state. The previous district's encounter IDs are discarded at its
/// final fire, even if the player continues indefinitely.
public struct Journey: Equatable, Sendable {
    public private(set) var fires = 0
    public internal(set) var practiceComplete = false
    public internal(set) var rescued = false
    public internal(set) var parcel = false
    public internal(set) var ration = false
    public internal(set) var charterWon = false
    public internal(set) var crossed = false
    public internal(set) var crewSafe = false
    public internal(set) var captainDefeated = false
    var passedCaptain = false
    var streetCleave = false
    var kills: Set<Int> = []
    var firstDeck = false
    var secondDeck = false
    var escorted = false

    public var districtIndex: Int { fires / 3 }
    public var nextFireMeters: Int {
        districtIndex * 480 + [120, 300, 480][fires % 3]
    }
    public static func fireMeters(_ number: Int) -> Int {
        let index = max(1, number) - 1
        return index / 3 * 480 + [120, 300, 480][index % 3]
    }

    mutating func lightFire() {
        fires += 1
        if fires.isMultiple(of: 3) {
            kills.removeAll(keepingCapacity: true)
            passedCaptain = false
            captainDefeated = false
            crossed = false
            streetCleave = false
            firstDeck = false
            secondDeck = false
            escorted = false
            crewSafe = false
            parcel = false
        }
    }
}

extension GameSession {
    /// Invalid or duplicate actions leave the simulation paused or unchanged.
    @discardableResult
    public mutating func chooseFire(_ technique: Technique?, replacing: Technique? = nil, heal: Bool = false,
                                    shield: Bool = false) -> Bool {
        guard let offer = fire, offer.held == techniques else { return false }
        if shield && (!offer.captainShield || technique != nil || heal || replacing != nil) { return false }
        if let technique {
            guard !heal, offer.techniques.contains(technique), !techniques.contains(technique) else { return false }
            if techniques.count >= 2 {
                guard let replacing, let slot = techniques.firstIndex(of: replacing) else { return false }
                techniques[slot] = technique
            } else {
                guard replacing == nil else { return false }
                techniques.append(technique)
            }
            player.retainBenefits(for: techniques)
        } else if replacing != nil || (heal && !offer.recover) {
            return false
        }
        events.removeAll(keepingCapacity: true)
        if heal { self.heal(25) }
        if shield { grantExit(.shield) }
        fire = nil
        return true
    }

    mutating func updateJourney(_ plan: RoadPlan) {
        if plan.practice {
            // The yard is isolated from scoring, grants and the live road.
            journey.practiceComplete = player.health > 0 && !enemies.contains { $0.health > 0 && $0.id < 8 }
            player.x = min(player.x, 1_200)
            return
        }
        let index = journey.districtIndex
        let district = plan.district(at: index)
        let idBase = index * 128
        let localX = player.x - Double(index) * 24_000
        // Consume combat events from this tick once. The same kill can both
        // complete a charter objective and unlock its original guarded chest.
        for event in events {
            switch event {
            case .battle(.guardBreak, let target):
                events.append(.progress(.guardBreak(enemyID: target, tick: tick)))
                if target == idBase + 40 && district == .crypt && plan.isRestored(at: index) {
                    road.unlockExit(districtIndex: index)
                    events.append(.announcement("Vault open"))
                }
            case .battle(.counter, let target):
                if target == idBase + 40 && district == .gatehouse && plan.isRestored(at: index) {
                    road.unlockExit(districtIndex: index)
                    events.append(.announcement("Gate open"))
                }
            case .cleave:
                if player.swingTargets.isSuperset(of: [idBase + 8, idBase + 9]) { journey.streetCleave = true }
            case .killed(let id, _, _, _):
                let localID = id - idBase
                guard (0..<128).contains(localID) else { continue }
                journey.kills.insert(localID)
                if localID == 120 {
                    journey.captainDefeated = true
                    events.append(.progress(.captain(.defeated)))
                } else if localID == 40 && district == .wall && plan.isRestored(at: index) && localX < 9_000 {
                    road.unlockExit(districtIndex: index)
                    events.append(.announcement("Courier safe"))
                }
            default: break
            }
        }
        guard player.health > 0 else {
            if enemies.contains(where: { $0.role == .captain && $0.action == .strike && $0.swingTargets.contains(player.id) }) {
                events.append(.progress(.captain(.lost)))
            }
            return
        }
        if !journey.rescued && distance >= 25 * Self.pointsPerMeter {
            journey.rescued = true
            events.append(.progress(.rescue))
        }
        if road.lastDeck == 1 { journey.firstDeck = journey.kills.contains(14) }
        if road.lastDeck == 2 {
            journey.secondDeck = journey.kills.isSuperset(of: [62, 63])
            if journey.secondDeck { events.append(.announcement("Second deck clear")) }
        }
        if !journey.crossed, let lane = road.finishCrossing(player: player) {
            journey.crossed = true
            if index == 0 { events.append(.progress(.crossing)) }
            switch lane {
            case .bridge:
                journey.escorted = journey.kills.contains(10)
                grantExit(lane.bonus)
                if road.cleanBridge { events.append(.progress(.job(.bridge))) }
            case .ferry:
                if journey.firstDeck {
                    grantExit(lane.bonus)
                    events.append(.progress(.job(.ferry)))
                } else {
                    events.append(.progress(.ferryMissed))
                }
            case .street:
                if journey.kills.isSuperset(of: [8, 9]) { grantExit(lane.bonus) }
                if !plan.projects.isEmpty && journey.streetCleave { events.append(.progress(.job(.street))) }
            }
            if lane == .bridge || (lane == .ferry && (!plan.simpleControls || journey.firstDeck)) {
                journey.parcel = plan.projects.contains(.market)
                journey.crewSafe = plan.projects.isSuperset(of: [.bridge, .ferry])
            }
        }
        if localX >= 23_520, !journey.captainDefeated, !journey.passedCaptain {
            journey.passedCaptain = true
            events.append(.progress(.captain(.bypassed)))
        }
        if distance >= Double(journey.nextFireMeters) * Self.pointsPerMeter {
            arriveAtFire(plan, district: district)
        }
    }

    private mutating func grantExit(_ kind: PickupKind) {
        buffTicks[kind] = Self.buffDuration
        events.append(.pickup(kind: kind, x: player.x))
    }

    private mutating func arriveAtFire(_ plan: RoadPlan, district: District) {
        let number = journey.fires + 1
        events.append(.progress(.fire(index: number, district: district)))
        if number % 3 == 2 && journey.parcel {
            journey.parcel = false
            journey.ration = true
            events.append(.progress(.delivery))
        }
        if number == 3, let charter = plan.charter {
            let completed = switch charter {
            case .highRoad: journey.escorted && journey.captainDefeated
            case .riverGuard: journey.firstDeck && journey.secondDeck
            }
            if completed {
                journey.charterWon = true
                events.append(.progress(.banner(Banner(district: district, charter: charter))))
            }
        }
        fire = FireOffer(index: number, district: district, held: techniques, health: player.health,
                         seed: world.seed, reserved: plan.reserved, defeatedCaptain: journey.captainDefeated)
        journey.lightFire()
    }
}

extension GameSession {
    public var routeTitle: String {
        guard let plan else { return "" }
        if let opponent = plan.opponent { return "Practice / " + opponent.title }
        if plan.practice { return "Forge / " + (plan.reserved?.title ?? "Captain") }
        let district = plan.district(at: journey.districtIndex)
        return "\(district.title)  /  Fire \(journey.nextFireMeters)m"
    }

    public var routeDetail: String {
        guard let plan else { return "" }
        if let opponent = plan.opponent {
            if plan.simpleControls {
                switch opponent {
                case .mage: return "Hit the fireball back"
                case .skull: return "Hit after the dive"
                default: break
                }
            }
            return opponent.advice
        }
        if plan.practice {
            if plan.simpleControls {
                switch plan.reserved {
                case .falcon: return "Jump over the guard"
                case .ironOath: return "Jump, then hit"
                case .reaper: return "Hit both at once"
                case nil: return "Jump over the rush"
                }
            }
            switch plan.reserved {
            case .falcon: return "Strike on the way down"
            case .ironOath: return "Dodge, then counter"
            case .reaper: return "Hit both in one swing"
            case nil: return "Watch for the rush"
            }
        }
        let x = player.x - Double(journey.districtIndex) * RoadState.districtWidth
        if road.onFerry { return "Clear the deck before docking" }
        if let threat = enemies.first(where: {
            $0.health > 0 && $0.role.isCreature && (-160...490).contains($0.x - player.x)
        }) {
            return threat.role.advice
        }
        if !plan.crewRescued && !journey.rescued { return "Rescue the builders at 25m" }
        if !journey.crossed && x < 2_050 && x > 1_030 {
            if plan.simpleControls, plan.projects.contains(.bridge) || plan.projects.contains(.ferry) {
                return "Tap a path"
            }
            if plan.projects.isSuperset(of: [.bridge, .ferry]) { return "Jump left to sail, right to climb" }
            if plan.projects.contains(.bridge) { return "Jump right at the bridge" }
            if plan.projects.contains(.ferry) { return "Jump left at the pier" }
        }
        if player.airJumpReady { return "Midair jump ready" }
        if player.falconPrimed { return "Falcon ready" }
        if player.guardCharge > 0 { return player.guardCharge == 2 ? "Full block ready" : "Half block ready" }
        if let charter = plan.charter, journey.fires < 3 {
            switch charter {
            case .highRoad: return journey.escorted ? "Defeat the captain" : "Clear the high sentry"
            case .riverGuard: return journey.firstDeck ? "Defend the second ferry" : "Defend both ferries"
            }
        }
        if journey.parcel { return "Parcel for the second fire" }
        if journey.ration { return "Ration in the next guarded chest" }
        return techniques.map(\.title).joined(separator: "  +  ")
    }
}
