public struct GameInput: Equatable, Sendable {
    public var move: Double
    public var jump: Bool
    public var attack: Bool

    /// Movement and strike are held. A jump press is delivered once.
    public init(move: Double = 0, jump: Bool = false, attack: Bool = false) {
        self.move = move
        self.jump = jump
        self.attack = attack
    }
}

public enum EndReason: String, Codable, Sendable { case defeated }

public enum FighterAction: String, Sendable {
    case idle, run, jump, react, windup, strike, recover, hit, dead
}

public enum GameEvent: Equatable, Sendable {
    case duelStarted, duelKilled, duelBypassed
    case hit(targetID: Int, x: Double, y: Double, damage: Int, critical: Bool)
    case killed(id: Int, x: Double, y: Double, valor: Int)
    case pickup(kind: PickupKind, x: Double)
    case healed(amount: Int, x: Double)
    case chestOpened(id: Int, x: Double)
    case cleave, speedPass
}

public struct MarchChest: Equatable, Sendable {
    public let id: Int
    public let x: Double
    let guardID: Int?
    public internal(set) var isLocked: Bool
    public internal(set) var isOpen = false

    init(_ spawn: ChestSpawn) {
        id = spawn.id
        x = spawn.x
        guardID = spawn.guardID
        isLocked = spawn.guardID != nil
    }
}

public struct Fighter: Equatable, Sendable {
    public let id: Int
    public let isElite: Bool
    public let tier: Int
    public let maxHealth: Int
    public internal(set) var health: Int
    public internal(set) var x: Double
    public internal(set) var y = 0.0
    public internal(set) var facing: Int
    public internal(set) var grounded = true
    public internal(set) var action = FighterAction.idle
    public fileprivate(set) var actionTicks = 0
    public fileprivate(set) var cooldownTicks = 0
    public var cooldownMax: Int { id == -1 ? 25 : (isElite ? 30 : 40) }
    public var visualScale: Double { isElite ? 3.2 : 2.3 }
    public var visualPose: ActorPose {
        switch action {
        case .idle: .idle
        case .run: .run
        case .jump: .jump
        case .windup, .strike, .recover: .attack
        case .hit: .hit
        case .dead: .death
        case .react: .react
        }
    }

    public var visualFrame: Int {
        let frame = animationTicks * 5 / 27  // 90 ms per reference sprite at 60 Hz.
        switch visualPose {
        case .idle: return frame % (id == -1 ? 10 : 11)
        case .run: return frame % (id == -1 ? 10 : 13)
        case .jump: return min(frame, 2)
        case .attack: return min(frame, id == -1 ? 3 : 17)
        case .death: return min(frame, id == -1 ? 9 : 14)
        case .hit: return min(frame, id == -1 ? 2 : 7)
        case .react: return min(frame, 3)
        }
    }

    public var placement: ActorPlacement {
        ActorPlacement(actor: id == -1 ? .knight : .skeleton, pose: visualPose,
                       index: visualFrame, x: x, y: y, facing: facing, scale: visualScale)
    }

    let spawnX: Double
    var velocityY = 0.0
    var animationTicks = 0
    var invulnerability = 0
    var stunImmunity = 0
    var noticed = false
    var passedWithSpeed = false
    var swingTargets: Set<Int> = []

    init(id: Int, x: Double, isElite: Bool = false, tier: Int = 0) {
        self.id = id
        self.x = x
        self.spawnX = x
        self.isElite = isElite
        self.tier = tier
        facing = id == -1 ? 1 : -1
        maxHealth = id == -1 ? 100 : Int(Double(isElite ? 70 : 40) * (1 + 0.2 * Double(tier)))
        health = maxHealth
    }

    var canMove: Bool { action == .idle || action == .run || action == .jump }

    mutating func enter(_ next: FighterAction) {
        guard action != next else { return }
        let wasAttack = visualPose == .attack
        action = next
        actionTicks = 0
        if !wasAttack || visualPose != .attack { animationTicks = 0 }
        if next == .windup { swingTargets.removeAll(keepingCapacity: true) }
    }

    mutating func advance() {
        actionTicks += 1
        animationTicks += 1
        cooldownTicks = max(0, cooldownTicks - 1)
        invulnerability = max(0, invulnerability - 1)
        stunImmunity = max(0, stunImmunity - 1)
        let frame = animationTicks * 5 / 27
        switch visualPose {
        case .attack:
            let start = id == -1 ? 1 : 7
            if frame >= (id == -1 ? 4 : 18) {
                cooldownTicks = cooldownMax
                enter(.idle)
            } else if frame >= start + 2 {
                enter(.recover)
            } else if frame >= start {
                enter(.strike)
            }
        case .hit where frame >= (id == -1 ? 3 : 8), .react where frame >= 4:
            enter(.idle)
        default: break
        }
    }
}

/// World positions are measured at the fighter's feet. A tick is exactly 1/60 second.
public struct GameSession {
    public static let tickDuration = 1.0 / 60.0
    public static let startX = 100.0
    public static let pointsPerMeter = 50.0
    public private(set) var tick = 0
    public internal(set) var player = Fighter(id: -1, x: Self.startX)
    public internal(set) var enemies: [Fighter] = []
    public private(set) var sections: [WorldSection] = []
    public internal(set) var chests: [MarchChest] = []
    public internal(set) var pickups: [PickupSpawn] = []
    public private(set) var buffTicks: [PickupKind: Int] = [:]
    public private(set) var events: [GameEvent] = []
    public private(set) var score = 0
    public private(set) var kills = 0
    public private(set) var distance = 0.0
    public private(set) var firstEncounterStarted = false
    public private(set) var firstEncounterCompleted = false
    public private(set) var endReason: EndReason?
    public private(set) var defeatedByElite = false
    public private(set) var hasRevived = false
    public var strikeHint: Bool {
        guard firstEncounterStarted, !firstEncounterCompleted, player.canMove, player.cooldownTicks == 0,
              let target = enemies.first(where: { $0.id == 0 && $0.health > 0 }) else { return false }
        let slash = ActorPlacement(actor: .knight, pose: .attack, index: 1,
                                   x: player.x, y: player.y, facing: player.facing, scale: player.visualScale)
        return frames.overlap(slash, target.placement)
    }

    private let world: WorldGenerator
    private let frames: ActorFrames
    private let firstSpawnX: Double?
    private var random: CombatRandom
    private var sectionIndex = -1
    private var spawnFrontier = -1.0
    private var nextDropID = -1
    private static let buffDuration = 600

    public init(seed: UInt64, order: EncounterOrder = .varied, frames: ActorFrames = .fallback) {
        world = WorldGenerator(seed: seed, order: order)
        self.frames = frames
        firstSpawnX = world.section(at: 0).enemies.first(where: { $0.id == 0 })?.x
        random = CombatRandom(seed: seed)
        streamWorld()
    }

    /// Equip the ordinary timed shield before the first tick of a new run.
    public mutating func equipStartingShield() -> Bool {
        guard tick == 0, buffTicks[.shield] == nil else { return false }
        buffTicks[.shield] = Self.buffDuration
        return true
    }

    /// Continue this run at the place of defeat. Only the first successful claim has an effect.
    public mutating func revive() -> Bool {
        guard endReason == .defeated, !hasRevived else { return false }
        hasRevived = true
        endReason = nil
        defeatedByElite = false
        events.removeAll(keepingCapacity: true)
        player.health = 50
        player.y = 0
        player.velocityY = 0
        player.grounded = true
        player.enter(.idle)
        player.cooldownTicks = 0
        player.stunImmunity = 0
        player.swingTargets.removeAll(keepingCapacity: true)
        // advance() decrements before collisions, so ticks 1 through 120 are protected.
        player.invulnerability = 120 + 1
        for i in enemies.indices where enemies[i].health > 0 && enemies[i].visualPose == .attack {
            enemies[i].enter(.idle)
            enemies[i].cooldownTicks = enemies[i].cooldownMax
            enemies[i].swingTargets.removeAll(keepingCapacity: true)
        }
        return true
    }

    public mutating func step(_ input: GameInput) {
        events.removeAll(keepingCapacity: true)
        guard endReason == nil else { return }
        tick += 1
        player.advance()
        movePlayer(input)
        distance = max(distance, player.x - Self.startX)
        streamWorld()
        if !firstEncounterStarted, let firstSpawnX, player.x >= firstSpawnX - 340 {
            firstEncounterStarted = true
            events.append(.duelStarted)
        }

        if player.action == .strike { strikeEnemies() }
        for index in enemies.indices {
            updateEnemy(index)
            if player.health <= 0 { break }
        }
        if player.health > 0 {
            if !firstEncounterCompleted, let firstSpawnX, player.x >= firstSpawnX + 280 {
                firstEncounterCompleted = true
                events.append(.duelBypassed)
            }
            for kind in PickupKind.allCases {
                if let active = buffTicks[kind] {
                    buffTicks[kind] = active == 1 ? nil : active - 1
                }
            }
            collectLoot()
        }
        let cutoff = player.x - 1_500
        enemies.removeAll { ($0.action == .dead && $0.actionTicks >= 84) || $0.x < cutoff }
        pickups.removeAll { $0.x < cutoff }
        chests.removeAll { $0.x < cutoff }
    }

    private mutating func movePlayer(_ input: GameInput) {
        let axis = input.move.isFinite ? min(1, max(-1, input.move)) : 0
        if player.canMove {
            if axis != 0 { player.facing = axis < 0 ? -1 : 1 }
            if input.jump && player.grounded { player.velocityY = 11 }
            let speed = buffTicks[.speed] != nil
            let oldX = player.x
            var next = max(0, oldX + axis * (speed ? 16 : 10))
            for i in enemies.indices where enemies[i].isElite && enemies[i].health > 0 {
                let x = enemies[i].x
                guard axis != 0, player.y < enemies[i].y + 96 else { continue }
                if speed {
                    let crossed = (oldX < x && next >= x) || (oldX > x && next <= x)
                    if crossed && !enemies[i].passedWithSpeed {
                        enemies[i].passedWithSpeed = true
                        events.append(.speedPass)
                    }
                } else if axis > 0 && oldX <= x {
                    next = min(next, max(oldX, x - 52))
                } else if axis < 0 && oldX >= x {
                    next = max(next, min(oldX, x + 52))
                }
            }
            player.x = next
            if input.attack && player.cooldownTicks == 0 { player.enter(.windup) }
        }
        player.velocityY -= 0.75
        player.y = max(0, player.y + player.velocityY)
        player.grounded = player.y == 0
        if player.grounded { player.velocityY = 0 }
        if player.canMove {
            player.enter(player.grounded ? (axis == 0 ? .idle : .run) : .jump)
        }
    }

    private mutating func streamWorld() {
        let section = Int(player.x / WorldGenerator.sectionWidth)
        if section != sectionIndex {
            sectionIndex = section
            sections = (max(0, section - 1)...(section + 1)).map { world.section(at: $0) }
        }
        let ahead = player.x + 1_100
        guard ahead > spawnFrontier else { return }
        for section in sections {
            for spawn in section.enemies where spawn.x > spawnFrontier && spawn.x <= ahead {
                enemies.append(Fighter(id: spawn.id, x: spawn.x, isElite: spawn.isElite, tier: spawn.tier))
            }
            if let chest = section.chest, chest.x > spawnFrontier && chest.x <= ahead {
                chests.append(MarchChest(chest))
            }
            if let pickup = section.pickup, pickup.x > spawnFrontier && pickup.x <= ahead {
                pickups.append(pickup)
            }
        }
        spawnFrontier = ahead
    }

    private mutating func strikeEnemies() {
        for i in enemies.indices where enemies[i].health > 0 && !player.swingTargets.contains(enemies[i].id) {
            guard frames.overlap(player.placement, enemies[i].placement) else { continue }
            player.swingTargets.insert(enemies[i].id)
            let critical = random.roll(0...99) < 15
            var damage = random.roll(13...24)
            if buffTicks[.damage] != nil { damage *= 2 }
            if critical { damage = damage * 18 / 10 }
            enemies[i].health = max(0, enemies[i].health - damage)
            events.append(.hit(targetID: enemies[i].id, x: enemies[i].x, y: enemies[i].y,
                               damage: damage, critical: critical))
            if player.swingTargets.count == 2 { events.append(.cleave) }
            if enemies[i].health == 0 {
                enemies[i].enter(.dead)
                rewardKill(enemies[i])
            } else if enemies[i].stunImmunity == 0 && enemies[i].visualPose != .attack {
                enemies[i].enter(.hit)
                enemies[i].stunImmunity = 40
            }
        }
    }

    private mutating func rewardKill(_ enemy: Fighter) {
        kills += 1
        let valor = random.roll(enemy.isElite ? 40...70 : 15...24)
        score += valor
        events.append(.killed(id: enemy.id, x: enemy.x, y: enemy.y, valor: valor))
        if enemy.id == 0 && !firstEncounterCompleted {
            firstEncounterCompleted = true
            events.append(.duelKilled)
        }
        for i in chests.indices where chests[i].guardID == enemy.id { chests[i].isLocked = false }
        if random.roll(0...99) < (enemy.isElite ? 28 : 8) {
            heal(random.roll(enemy.isElite ? 15...25 : 10...18))
        }
        if enemy.isElite && random.roll(0...99) < 15 { dropBuff(at: enemy.x) }
    }

    private mutating func updateEnemy(_ i: Int) {
        var enemy = enemies[i]
        if enemy.health > 0 && abs(enemy.x - player.x) > 1_100 { return }
        enemy.advance()
        if enemy.canMove {
            let delta = player.x - enemy.x
            let nearby = abs(delta) <= 340 && player.y < 105 && (enemy.id != 0 || firstEncounterStarted)
            if nearby {
                enemy.facing = delta < 0 ? -1 : 1
                if !enemy.noticed {
                    enemy.noticed = true
                    enemy.enter(.react)
                } else {
                    let attackRange = enemy.isElite ? 62.0 : 45.0
                    if abs(delta) <= attackRange && enemy.cooldownTicks == 0 {
                        enemy.enter(.windup)
                    } else if abs(delta) > attackRange - 4 {
                        enemy.x += Double(enemy.facing) * (enemy.isElite ? 2.6 : 2.2)
                        enemy.enter(.run)
                    } else {
                        enemy.enter(.idle)
                    }
                }
            } else {
                if enemy.x <= enemy.spawnX - 42 { enemy.facing = 1 }
                if enemy.x >= enemy.spawnX + 42 { enemy.facing = -1 }
                enemy.x = max(0, enemy.x + Double(enemy.facing) * 0.75)
                enemy.enter(.run)
            }
        }
        if enemy.action == .strike && !enemy.swingTargets.contains(player.id) &&
            frames.overlap(enemy.placement, player.placement) {
            enemy.swingTargets.insert(player.id)
            if player.invulnerability == 0 {
                let tier = 1 + 0.15 * Double(enemy.tier)
                let low = Int(Double(enemy.isElite ? 12 : 8) * tier)
                let high = Int(Double(enemy.isElite ? 22 : 16) * tier)
                var damage = random.roll(low...high)
                if buffTicks[.shield] != nil { damage = max(1, damage / 2) }
                player.health = max(0, player.health - damage)
                player.invulnerability = 30
                player.enter(player.health == 0 ? .dead : .hit)
                events.append(.hit(targetID: player.id, x: player.x, y: player.y,
                                   damage: damage, critical: false))
                if player.health == 0 {
                    endReason = .defeated
                    defeatedByElite = enemy.isElite
                }
            }
        }
        enemies[i] = enemy
    }

    private mutating func collectLoot() {
        guard player.y <= 46 else { return }
        for i in chests.indices where !chests[i].isOpen && !chests[i].isLocked && abs(player.x - chests[i].x) <= 40 {
            chests[i].isOpen = true
            let chest = chests[i]
            events.append(.chestOpened(id: chest.id, x: chest.x))
            if chest.guardID == nil && random.roll(0...99) < 70 {
                heal(random.roll(20...45))
            } else {
                dropBuff(at: chest.x)
            }
        }
        for pickup in pickups where abs(pickup.x - player.x) <= 35 {
            buffTicks[pickup.kind] = Self.buffDuration
            events.append(.pickup(kind: pickup.kind, x: pickup.x))
        }
        pickups.removeAll { abs($0.x - player.x) <= 35 }
    }

    private mutating func dropBuff(at x: Double) {
        let kinds = PickupKind.allCases
        pickups.append(PickupSpawn(id: nextDropID, x: x, kind: kinds[random.roll(0...(kinds.count - 1))]))
        nextDropID -= 1
    }

    private mutating func heal(_ requested: Int) {
        let amount = min(requested, player.maxHealth - player.health)
        if amount > 0 {
            player.health += amount
            events.append(.healed(amount: amount, x: player.x))
        }
    }

    #if DEBUG
    public mutating func prepareForUITestSupplies() {
        player.health = 55
        pickups.append(PickupSpawn(id: nextDropID, x: player.x, kind: .speed))
        nextDropID -= 1
    }

    public mutating func prepareForUITestDuel(lowVitality: Bool) {
        guard let guardFighter = enemies.first(where: { $0.id == 0 }) else { return }
        player.x = guardFighter.x - (lowVitality ? 30 : 85)
        if lowVitality { player.health = 1 }
    }
    #endif
}

private struct CombatRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed ^ 0xD1B54A32D192ED03 }

    mutating func roll(_ range: ClosedRange<Int>) -> Int {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        return range.lowerBound + Int(value % UInt64(range.count))
    }
}
