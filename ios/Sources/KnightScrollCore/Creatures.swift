/// Timings are in 60 Hz simulation ticks. The windup and the attack use the
/// same locked heading, so a dodge never has to beat a midair turn.
struct CreatureAttack: Sendable {
    let range: Double
    let windup: Int
    let active: Int
    let recovery: Int
}

extension EnemyRole {
    var pattern: CreatureAttack? {
        switch self {
        case .hound: CreatureAttack(range: 288, windup: 23, active: 23, recovery: 36)
        case .skull: CreatureAttack(range: 340, windup: 29, active: 24, recovery: 44)
        case .mage: CreatureAttack(range: 475, windup: 39, active: 12, recovery: 58)
        default: nil
        }
    }

    public var isCreature: Bool { pattern != nil }

    var actor: ActorKind {
        switch self {
        case .hound: .hound
        case .skull: .skull
        case .mage: .mage
        default: .skeleton
        }
    }

    var baseHealth: Int {
        switch self {
        case .hound: 30
        case .skull: 23
        case .mage: 35
        default: 40
        }
    }
}

/// One ember per living mage. It expires on the first contact or after
/// travelling one lane. A reflected ember can only hit its caster.
public struct Ember: Sendable, Equatable {
    public internal(set) var x: Double
    public let y: Double
    public internal(set) var speed: Double
    public internal(set) var reflected = false
    var age = 0
}

extension Fighter {
    /// World y remains the floor under the creature. This offset is applied
    /// exactly once to both the rendered sprite and its opaque collision rows.
    var creatureLift: Double {
        switch role {
        case .hound:
            guard action == .strike, let pattern = role.pattern else { return 0 }
            let t = Double(actionTicks + 1) / Double(pattern.active)
            return 4 * 42 * t * (1 - t)
        case .skull:
            switch action {
            case .strike: return max(9, 112 - Double(max(0, actionTicks - 6)) * 8)
            case .recover: return 9 + Double(max(0, actionTicks - 30)) * 7
            case .hit: return 9 + Double(actionTicks) * 5
            case .dead: return deathLift
            default: return 112
            }
        default: return 0
        }
    }

    var creatureFrame: Int {
        if action == .dead { return min(5, actionTicks / 4) }
        switch role {
        case .skull: return (lifeTicks / 5) % 8
        case .mage:
            switch action {
            case .windup: return min(5, actionTicks * 6 / 39)
            case .strike: return 6 + min(2, actionTicks / 4)
            case .recover: return 9
            default: return (lifeTicks / 7) % 5
            }
        case .hound:
            switch action {
            case .windup: return 0
            case .strike: return min(4, 1 + actionTicks * 4 / 23)
            case .recover: return 5
            case .run: return (lifeTicks / 5) % 5
            default: return (lifeTicks / 7) % 6
            }
        default: return 0
        }
    }

    public var windupProgress: Double {
        guard action == .windup else { return 0 }
        return min(1, Double(actionTicks + 1) / Double(role.pattern?.windup ?? 38))
    }

    mutating func advanceCreature(_ attack: CreatureAttack) {
        switch action {
        case .windup where actionTicks >= attack.windup: enter(.strike)
        case .strike where actionTicks >= attack.active: enter(.recover)
        case .recover where actionTicks >= attack.recovery:
            cooldownTicks = cooldownMax
            enter(.idle)
        case .hit where actionTicks >= 21: enter(.idle)
        default: break
        }
    }

    mutating func updateCreature(toward player: Fighter, inLane: Bool, attack: CreatureAttack) {
        if canMove {
            let delta = player.x - x
            let distance = abs(delta)
            let alert = inLane && distance <= max(attack.range, 425) && abs(player.y - y) < 145
            if alert {
                facing = delta < 0 ? -1 : 1
                if cooldownTicks == 0 && distance <= attack.range && ember == nil {
                    let overshoot = role == .skull ? 25.0 : 45.0
                    leapStride = Double(facing) * max(75, distance + overshoot) / Double(attack.active)
                    enter(.windup)
                } else if role != .mage && distance > attack.range * 0.68 {
                    x += Double(facing) * (role == .skull ? 2.1 : 3.6)
                    enter(.run)
                } else {
                    enter(.idle)
                }
            } else {
                enter(.idle)
            }
        }
        if action == .strike {
            if role == .mage {
                if actionTicks == 0 {
                    ember = Ember(x: x + Double(facing) * 36, y: y + 41, speed: Double(facing) * 6)
                }
            } else {
                x = max(0, x + leapStride)
            }
        }
    }
}
