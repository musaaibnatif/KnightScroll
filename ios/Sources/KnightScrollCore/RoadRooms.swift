extension WorldGenerator {
    func roadSection(at index: Int, plan: RoadPlan) -> WorldSection {
        let districtIndex = index / RoadState.sectionsPerDistrict
        let position = index % RoadState.sectionsPerDistrict
        let district = plan.district(at: districtIndex)
        let roll = Self.mix(seed &+ UInt64(index))
        let start = Double(index) * Self.sectionWidth
        let room = RoomBuilder(index: index, start: start, district: district)
        if plan.practice {
            // The practice yard has no drops or further encounters.
            if index == 0 {
                if let opponent = plan.opponent {
                    room.spawn(opponent, at: 560)
                    return room.finish(opponent.title)
                }
                // Auto-run returns to the same spot after a dodge. A ledge
                // there would keep the knight above the opponent and hide
                // the counter prompt. Leave the manual yard's step intact.
                if !plan.simpleControls { room.step(160, 400) }
                switch plan.reserved {
                case .falcon: room.spawn(.sentry, at: 520)
                case .reaper: room.pair(at: 520)
                case .ironOath: room.spawn(.rusher, at: 600)
                case nil: room.spawn(.captain, at: 600, elite: true)
                }
            }
            return room.finish("Practice yard")
        }
        switch position {
        case 0:
            let opening = index == 0 ? plan.opening :
                Opening.next(seed: roll, excluding: nil)
            switch opening {
            case .hunt:
                room.spawn(.hound, at: 635)
                return room.finish("Hound trail")
            case .dive:
                room.spawn(.skull, at: 685)
                return room.finish("Ashfall")
            case .spell:
                room.spawn(.mage, at: 705)
                return room.finish("Ember court")
            case .duel:
                room.spawn(.skeleton, at: 520)
                return room.finish("The old road")
            case .ramp:
                room.step(230, 450, y: 30)
                room.step(450, 690, y: 60)
                room.spawn(.rusher, at: 820)
                return room.finish("Broken ramp")
            case .sentry:
                room.step(140, 445)
                room.spawn(.sentry, at: 550)
                return room.finish("Gate sentry")
            }
        case 1:
            room.pair(at: 945)
            if plan.projects.contains(.bridge) {
                // A normal jump covers 280 points on level ground and 210
                // on a 54-point ascent. Both landing zones allow early takeoff.
                room.step(345, 810)
                room.step(700, 1_255, y: 108)
                room.step(1_365, 1_500, y: 108)
                if plan.charter == .highRoad || plan.jobs.contains(.bridge) || districtIndex > 0 {
                    room.spawn(.sentry, at: 1_020, y: 108)
                    room.step(765, 920, y: 162)
                }
            }
            return room.finish("River crossing")
        case 2:
            if plan.projects.contains(.bridge) {
                room.step(0, 850, y: 108)
                room.step(880, 1_100)
            }
            // Even at the left patrol limit the guard cannot react until after
            // the crossing reward has been settled at x = 3,600.
            room.guardChest(at: 1_090)
            return room.finish("Toll gate")
        case 3:
            // One new pattern at a time, away from the toll gate fight.
            room.spawn(.hound, at: 765)
            room.pickup(PickupKind.allCases[Int(roll % 3)], at: 1_145)
            return room.finish("Kennel run")
        case 9:
            room.pickup(PickupKind.allCases[Int(roll % 3)], at: 715)
            return room.finish("Watchfire approach")
        case 4:
            room.step(420, 730)
            room.spawn(.sentry, at: 835)
            return room.finish("Guard drill")
        case 5 where plan.isRestored(at: districtIndex):
            return room.special()
        case 5:
            room.spawn(.skull, at: 805)
            return room.finish("Pyre walk")
        case 6:
            room.spawn(.mage, at: 870)
            return room.finish("Ember court")
        case 7 where plan.hasSecondFerry:
            room.step(765, 1_120)
            room.step(1_010, 1_465, y: 108)
            return room.finish("Return ferry")
        case 8 where plan.hasSecondFerry:
            room.step(105, 590, y: 108)
            room.pair(at: 695)
            return room.finish("Broken span")
        case 10:
            // The Market ration always has a reachable guarded chest after fire two.
            room.step(425, 805)
            room.step(720, 1_285, y: 108)
            room.guardChest(at: 930)
            room.spawn(.skeleton, at: 968)
            return room.finish("Provision store")
        case 15:
            if plan.charter == .highRoad {
                room.step(205, 520)
                room.step(410, 1_095, y: 108)
                room.step(455, 570, y: 162)
                room.spawn(.captain, at: 640, y: 108, elite: true)
            } else {
                room.step(55, 355)
                room.step(285, 995, y: 108)
                room.spawn(.captain, at: 640, elite: true)
            }
            if plan.charter == nil && plan.captain == .bypassed {
                room.chest(at: 820, guarded: true)
            }
            return room.finish("Watch captain")
        default:
            // Slots 11–14 form a permutation, so even a short seed cycle
            // cannot omit one of the district's four encounters.
            let blockRoll = Self.mix(seed ^ (UInt64(districtIndex) &* 0x773B_D8F7))
            let stride = (blockRoll & 4) == 0 ? 1 : 3
            let variant = (Int(blockRoll & 3) + position * stride) % 4
            let offset = Double(roll % 101) - 50
            return room.authored(variant, offset: offset, flank: plan.jobs.contains(.bridge))
        }
    }
}

/// A room exists only while constructing a streamable section. Coordinates in
/// templates are local so both approaching and backtracking use identical data.
private final class RoomBuilder {
    private let index: Int
    private let start: Double
    private let district: District
    private var base: Int { index * 8 }
    private var surfaces: [Surface]
    private var ceiling: Surface?
    private var enemies: [EnemySpawn] = []
    private var reward: PickupSpawn?
    private var cache: ChestSpawn?

    init(index: Int, start: Double, district: District) {
        self.index = index
        self.start = start
        self.district = district
        surfaces = [Surface(startX: start, endX: start + WorldGenerator.sectionWidth, y: 0, oneWay: false)]
    }

    func spawn(_ role: EnemyRole, at x: Double, y: Double = 0, elite: Bool = false) {
        let enemy = EnemySpawn(id: base + enemies.count, x: start + x, y: y, isElite: elite,
                               tier: WorldGenerator.tier(atX: start + x), role: role)
        enemies.append(enemy)
    }

    func pair(at x: Double) {
        spawn(.skeleton, at: x)
        spawn(.skeleton, at: x + 36)
    }

    func step(_ from: Double, _ to: Double, y: Double = 54) {
        surfaces.append(Surface(startX: start + from, endX: start + to, y: y, oneWay: true))
    }

    func chest(at x: Double, y: Double = 0, guarded: Bool = false) {
        cache = ChestSpawn(id: base + 4, x: start + x, guardID: guarded ? base : nil, y: y)
    }

    func guardChest(at x: Double) {
        spawn(.skeleton, at: x, elite: true)
        chest(at: x + 160, guarded: true)
    }

    func pickup(_ kind: PickupKind, at x: Double, y: Double = 0) {
        reward = PickupSpawn(id: base + 5, x: start + x, kind: kind, y: y)
    }

    func finish(_ title: String) -> WorldSection {
        let kind: SectionKind
        if cache?.guardID != nil { kind = .guardedChest }
        else if enemies.isEmpty { kind = .relief }
        else if enemies.count == 1 { kind = enemies[0].isElite ? .elite : .duel }
        else { kind = enemies.allSatisfy { $0.role == .skeleton && !$0.isElite } ? .cleave : .mixedPatrol }
        return WorldSection(index: index, surfaces: surfaces, enemies: enemies, chest: cache, pickup: reward,
                            kind: kind, room: RoadRoom(district: district, title: title), ceiling: ceiling)
    }

    func special() -> WorldSection {
        step(885, 1_245, y: 108)
        switch district {
        case .wall:
            step(145, 430)
            step(335, 815, y: 108)
            spawn(.sentry, at: 740, y: 108)
            pickup(.speed, at: 1_070, y: 108)
            return finish("The lost courier")
        case .gatehouse:
            spawn(.rusher, at: 740)
            pickup(.shield, at: 1_070, y: 108)
            return finish("The crowd at the gate")
        case .crypt:
            step(1_275, 1_490)
            spawn(.sentry, at: 740)
            chest(at: 1_070, y: 108)
            return finish("Lantern vault")
        }
    }

    func authored(_ variant: Int, offset: Double, flank: Bool) -> WorldSection {
        let x = 770 + offset
        switch (district, variant) {
        case (.wall, 0):
            step(195, 510)
            step(425, 745, y: 108)
            step(875, 1_235, y: 108)
            pair(at: x)
            chest(at: 1_125, y: 108)
            return finish("Broken scaffold")
        case (.wall, 1):
            step(180, 525)
            step(420, 1_075, y: 108)
            spawn(.sentry, at: x, y: 108)
            if flank { step(915, 1_325, y: 162) }
            pickup(.speed, at: 1_015, y: 108)
            return finish("Archer’s walk")
        case (.wall, 2):
            step(350, 690)
            step(915, 1_280)
            spawn(.skull, at: x)
            return finish("Windward stair")
        case (.wall, _):
            step(145, 465)
            step(385, 905, y: 108)
            if flank { step(1_020, 1_340, y: 108) }
            guardChest(at: x)
            return finish("East bastion")
        case (.gatehouse, 0):
            step(355, 645)
            spawn(.sentry, at: x)
            spawn(.skeleton, at: x + 105)
            return finish("Guard room")
        case (.gatehouse, 1):
            step(270, 560)
            step(910, 1_275)
            spawn(.hound, at: x)
            chest(at: 1_150, y: 54)
            return finish("Portcullis")
        case (.gatehouse, 2):
            step(160, 495)
            step(410, 1_215, y: 108)
            spawn(.sentry, at: x)
            spawn(.rusher, at: x + 65, y: 108)
            return finish("Twin gates")
        case (.gatehouse, _):
            step(365, 690)
            spawn(.sentry, at: x)
            pickup(.damage, at: x + 260)
            return finish("Sentry’s arch")
        case (.crypt, 0):
            ceiling = Surface(startX: start + 295, endX: start + 1_175, y: 135, oneWay: false)
            pair(at: x)
            return finish("Low catacomb")
        case (.crypt, 1):
            step(180, 575)
            step(970, 1_360)
            spawn(.mage, at: x)
            chest(at: 1_190, y: 54)
            return finish("Reliquary")
        case (.crypt, 2):
            ceiling = Surface(startX: start + 515, endX: start + 1_180, y: 128, oneWay: false)
            spawn(.rusher, at: x + 145)
            pickup(.shield, at: 330)
            return finish("Ossuary")
        case (.crypt, _):
            step(200, 500)
            step(435, 1_025, y: 108)
            pair(at: x)
            spawn(.sentry, at: 890, y: 108)
            chest(at: 975, y: 108)
            return finish("Burial vault")
        }
    }
}
