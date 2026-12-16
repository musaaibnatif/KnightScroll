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
    case star(RoadStar, charged: Bool)
    case healed(amount: Int, x: Double)
    case chestOpened(id: Int, x: Double)
    case cleave, speedPass
    case battle(BattleCue, targetID: Int)
    case progress(KingdomEvent)
    case announcement(String)
}

public struct MarchChest: Equatable, Sendable {
    public let id: Int
    public let x: Double
    public let y: Double
    let guardID: Int?
    public internal(set) var isLocked: Bool
    public internal(set) var isOpen = false

    init(_ spawn: ChestSpawn) {
        id = spawn.id
        x = spawn.x
        y = spawn.y
        guardID = spawn.guardID
        isLocked = spawn.guardID != nil
    }
}

/// A cue describes an outcome of a real contact, never an additional damage source.
public enum BattleCue: String, Equatable, Sendable {
    case guardBreak, counter, rebound, block, cleaveHeal, airJump, braced, reflect, cast
}

public struct Fighter: Equatable, Sendable {
    public let id: Int
    public let isElite: Bool
    public let tier: Int
    public let role: EnemyRole
    public let maxHealth: Int
    public internal(set) var health: Int
    public internal(set) var x: Double
    public internal(set) var y = 0.0
    public internal(set) var facing: Int
    public internal(set) var grounded = true
    public internal(set) var action = FighterAction.idle
    public fileprivate(set) var actionTicks = 0
    public internal(set) var cooldownTicks = 0
    public var cooldownMax: Int { id == -1 ? 25 : (isElite ? 30 : 40) }
    static let knightScale = 2.3

    /// 90 ms per original frame at 60 simulation ticks per second.
    static func animationFrame(at ticks: Int) -> Int { ticks * 5 / 27 }

    public var visualScale: Double {
        if id == -1 { return Self.knightScale }
        if action == .dead && role.isCreature { return 1.3 }
        switch role {
        case .hound: return 2.2
        case .skull: return 0.75
        case .mage: return 2.1
        default: return isElite ? 3.2 : 2.3
        }
    }
    public internal(set) var ember: Ember?
    var leapStride = 0.0
    var deathLift = 0.0
    var lifeTicks = 0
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
        if role.isCreature { return creatureFrame }
        let frame = Self.animationFrame(at: animationTicks)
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
        ActorPlacement(actor: id == -1 ? .knight : role.actor, pose: visualPose,
                       index: visualFrame, x: x, y: y + creatureLift, facing: facing, scale: visualScale)
    }

    let spawnX: Double
    var velocityY = 0.0
    var animationTicks = 0
    var invulnerability = 0
    var stunImmunity = 0
    var noticed = false
    var passedWithSpeed = false
    var swingTargets: Set<Int> = []

    // Captain stance changes only when an attack resolves or its guard breaks.
    private var rushStance: Bool
    private var rushStride = 0.0
    fileprivate var countered = false
    public var braced: Bool {
        (role == .sentry || (role == .captain && !rushStance)) &&
            (canMove || action == .react || action == .windup)
    }
    public var rushing: Bool { rushStance && (action == .windup || action == .strike) }
    public var vulnerable: Bool { action == .recover && swingTargets.isEmpty && !countered && ember == nil }

    /// 0 = none, 1 = half damage, 2 = a full block. Shield always takes priority.
    public internal(set) var guardCharge = 0
    public internal(set) var airJumpReady = false
    // A rebound can keep the knight in the air for more than one swing.
    // Spending the jump does not grant another until the next landing.
    fileprivate var airJumpGranted = false
    public internal(set) var falconPrimed = false
    fileprivate var swing = SwingEffects()
    // Spent bonuses belong to their encounter and leave memory with its fighters.
    fileprivate var reaperSpent = false
    fileprivate var fullBlockSpent = false

    fileprivate struct SwingEffects: Equatable, Sendable {
        var blocked = false
        var brokeGuard = false
        var counter = false
        var descended = false
        var rebound = false
        var cleaveHeal = false
        var fullBlock = false
        var primedAtStart = false
    }

    init(id: Int, x: Double, isElite: Bool = false, tier: Int = 0,
         role: EnemyRole = .skeleton, captainRushFirst: Bool = false, training: Bool = false) {
        self.id = id
        self.x = x
        self.spawnX = x
        self.isElite = isElite
        self.tier = tier
        self.role = role
        rushStance = role == .rusher || (role == .captain && captainRushFirst)
        facing = id == -1 ? 1 : -1
        let healthScale = 1 + 0.2 * Double(tier)
        maxHealth = id == -1 ? 100 : training ? 13 : Int(Double(isElite ? 70 : role.baseHealth) * healthScale)
        health = maxHealth
    }

    var canMove: Bool { action == .idle || action == .run || action == .jump }

    mutating func enter(_ next: FighterAction) {
        guard action != next else { return }
        if next == .dead {
            deathLift = creatureLift
            ember = nil
        }
        let wasAttack = visualPose == .attack
        action = next
        actionTicks = 0
        if !wasAttack || visualPose != .attack { animationTicks = 0 }
        if next == .windup {
            swingTargets.removeAll(keepingCapacity: true)
            countered = false
            swing = SwingEffects(primedAtStart: falconPrimed)
        }
    }

    mutating func retainBenefits(for techniques: [Technique]) {
        let oath = techniques.contains(.ironOath)
        let falcon = techniques.contains(.falcon)
        let reaper = techniques.contains(.reaper)
        if !oath { guardCharge = 0 }
        if !reaper { guardCharge = min(1, guardCharge) }
        if !falcon || !oath {
            falconPrimed = false
            swing.primedAtStart = false
        }
        if !falcon || !reaper { airJumpReady = false }
    }

    fileprivate var attackRange: Double {
        if rushStance { return 250 }
        if braced { return isElite ? 80 : 60 }
        return isElite ? 62 : 45
    }

    fileprivate mutating func commitAttack(distance: Double) {
        // The two active skeleton frames occupy eleven simulation ticks. Lock
        // direction and travel at the tell, in deck-relative space on a ferry.
        rushStride = Double(facing) * max(95, distance + 45) / 11
        enter(.windup)
    }

    fileprivate mutating func moveRush() {
        if rushStance && action == .strike { x = max(0, x + rushStride) }
    }

    fileprivate mutating func breakGuard() {
        if role == .captain { rushStance.toggle() }
        enter(.hit)
        stunImmunity = 40
    }

    mutating func advance() {
        if grounded { airJumpGranted = false }
        lifeTicks += 1
        actionTicks += 1
        animationTicks += 1
        cooldownTicks = max(0, cooldownTicks - 1)
        invulnerability = max(0, invulnerability - 1)
        stunImmunity = max(0, stunImmunity - 1)
        if let attack = role.pattern {
            advanceCreature(attack)
            return
        }
        let frame = Self.animationFrame(at: animationTicks)
        switch visualPose {
        case .attack:
            let start = id == -1 ? 1 : 7
            if frame >= (id == -1 ? 4 : 18) {
                cooldownTicks = cooldownMax
                if role == .captain { rushStance.toggle() }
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
    private var trail = StarTrail()
    public var roadStars: [RoadStar] { trail.visible }
    public var starsCollected: Int { trail.collected }
    public internal(set) var buffTicks: [PickupKind: Int] = [:]
    public internal(set) var events: [GameEvent] = []
    public internal(set) var road = RoadState()
    public internal(set) var journey = Journey()
    public internal(set) var techniques: [Technique] = []
    public internal(set) var fire: FireOffer?
    public var plan: RoadPlan? { world.plan }
    public private(set) var score = 0
    public private(set) var kills = 0
    public private(set) var distance = 0.0
    public private(set) var firstEncounterStarted = false
    public private(set) var firstEncounterCompleted = false
    public private(set) var endReason: EndReason?
    public private(set) var defeatedByElite = false
    public private(set) var defeatedBy: EnemyRole?
    public private(set) var hasRevived = false
    public var strikeHint: Bool {
        guard firstEncounterStarted, !firstEncounterCompleted, player.canMove, player.cooldownTicks == 0,
              let target = enemies.first(where: { $0.id == 0 && $0.health > 0 }) else { return false }
        let slash = ActorPlacement(actor: .knight, pose: .attack, index: 1,
                                   x: player.x, y: player.y, facing: player.facing, scale: player.visualScale)
        return frames.overlap(slash, target.placement)
    }

    let world: WorldGenerator
    private let frames: ActorFrames
    private let firstSpawnX: Double?
    private let firstAlertRange: Double
    private var random: CombatRandom
    private var sectionIndex = -1
    private var spawnFrontier = -1.0
    private var nextDropID = -1
    static let buffDuration = 600

    public init(seed: UInt64, order: EncounterOrder = .varied, frames: ActorFrames = .fallback, plan: RoadPlan? = nil) {
        world = WorldGenerator(seed: seed, order: order, plan: plan)
        if let plan, plan.practice, let skill = plan.reserved { techniques = [skill] }
        self.frames = frames
        let first = world.section(at: 0).enemies.first(where: { $0.id == 0 })
        firstSpawnX = first?.x
        firstAlertRange = first?.role.pattern.map { max(425, $0.range) } ?? 340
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
        guard endReason == .defeated, !hasRevived, plan?.practice != true else { return false }
        hasRevived = true
        endReason = nil
        defeatedByElite = false
        defeatedBy = nil
        events.removeAll(keepingCapacity: true)
        player.health = 50
        player.y = 0
        player.velocityY = 0
        player.grounded = true
        player.airJumpReady = false
        if plan != nil { road.revive(&player) }
        player.enter(.idle)
        player.cooldownTicks = 0
        player.stunImmunity = 0
        player.swingTargets.removeAll(keepingCapacity: true)
        // advance() decrements before collisions, so ticks 1 through 120 are protected.
        player.invulnerability = 120 + 1
        for i in enemies.indices where enemies[i].health > 0 {
            enemies[i].ember = nil
            guard enemies[i].visualPose == .attack else { continue }
            enemies[i].enter(.idle)
            enemies[i].cooldownTicks = enemies[i].cooldownMax
            enemies[i].swingTargets.removeAll(keepingCapacity: true)
        }
        return true
    }

    public mutating func step(_ input: GameInput) {
        events.removeAll(keepingCapacity: true)
        guard endReason == nil, fire == nil, !journey.practiceComplete, crossingOptions.isEmpty else { return }
        tick += 1
        player.advance()
        movePlayer(plan?.simpleControls == true ? runnerInput(input) : input)
        distance = max(distance, player.x - Self.startX)
        streamWorld()
        if !firstEncounterStarted, let firstSpawnX, player.x >= firstSpawnX - firstAlertRange {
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
        if let plan { updateJourney(plan) }
        let cutoff = player.x - 1_500
        enemies.removeAll { ($0.action == .dead && $0.actionTicks >= ($0.role.isCreature ? 24 : 84)) || $0.x < cutoff }
        pickups.removeAll { $0.x < cutoff }
        chests.removeAll { $0.x < cutoff }
    }

    private mutating func movePlayer(_ input: GameInput) {
        let axis = input.move.isFinite ? min(1, max(-1, input.move)) : 0
        if input.jump && !player.grounded && player.airJumpReady {
            player.velocityY = 11
            player.airJumpReady = false
            events.append(.battle(.airJump, targetID: player.id))
        }
        // A held strike must not eat the tap at a crossing post. Keep the
        // original grounded attack commitment and lock facing through a swing.
        let jumpingStrike = plan != nil && player.visualPose == .attack && (input.jump || !player.grounded)
        if player.canMove || jumpingStrike {
            if plan?.simpleControls != true && axis != 0 && !jumpingStrike { player.facing = axis < 0 ? -1 : 1 }
            if input.jump && player.grounded { player.velocityY = 11 }
            let speed = buffTicks[.speed] != nil
            let oldX = player.x
            var next = max(0, oldX + axis * (speed ? 16 : 10))
            for i in enemies.indices where enemies[i].isElite && enemies[i].health > 0 && !road.onFerry {
                let x = enemies[i].x
                guard axis != 0, abs(player.y - enemies[i].y) < 96 else { continue }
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
            player.x = plan == nil ? next : max(next, Self.startX + distance - 1_000)
            if input.attack && player.canMove && player.cooldownTicks == 0 { player.enter(.windup) }
        }
        if let plan {
            road.advance(plan: plan, player: &player, enemies: &enemies, sections: sections, input: input)
        } else {
            player.velocityY -= 0.75
            player.y = max(0, player.y + player.velocityY)
            player.grounded = player.y == 0
            if player.grounded { player.velocityY = 0 }
        }
        if player.grounded { player.airJumpReady = false }
        if player.canMove {
            player.enter(player.grounded ? (axis == 0 ? .idle : .run) : .jump)
        }
    }

    private mutating func streamWorld() {
        let section = Int(player.x / WorldGenerator.sectionWidth)
        if section != sectionIndex {
            sectionIndex = section
            sections = (max(0, section - 1)...(section + 1)).map { world.section(at: $0) }
            if plan?.practice == false { trail.load(sections) }
        }
        let ahead = player.x + 1_100
        guard ahead > spawnFrontier else { return }
        for section in sections {
            for spawn in section.enemies where spawn.x > spawnFrontier && spawn.x <= ahead {
                var fighter = Fighter(id: spawn.id, x: spawn.x, isElite: spawn.isElite, tier: spawn.tier,
                                      role: spawn.role, captainRushFirst: plan?.captain == .defeated,
                                      training: spawn.id == 0 && plan?.learnControls == true)
                fighter.y = spawn.y
                enemies.append(fighter)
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

    private func sharesLane(with enemy: Fighter) -> Bool {
        guard plan != nil else { return true }
        return road.canInteract(with: enemy.id) && (!player.grounded || abs(player.y - enemy.y) < 80)
    }

    private mutating func strikeEnemies() {
        // Use the same approach velocity for every contact on this tick, even
        // when the first target triggers a rebound.
        let falling = !player.grounded && player.velocityY < 0
        for i in enemies.indices where enemies[i].health > 0 && !player.swingTargets.contains(enemies[i].id) {
            let enemy = enemies[i]
            guard sharesLane(with: enemy), frames.overlap(player.placement, enemy.placement) else { continue }
            let descending = falling && player.y > enemy.y
            let brokeGuard = enemy.braced && descending
            if enemy.braced && !brokeGuard && (player.x - enemy.x) * Double(enemy.facing) >= 0 {
                if !player.swing.blocked {
                    player.swing.blocked = true
                    events.append(.battle(.braced, targetID: enemy.id))
                }
                // A blocked frame is not a hit. A later frame of the same swing
                // can still break the guard on the way down.
                continue
            }
            player.swingTargets.insert(enemy.id)
            if brokeGuard {
                enemies[i].breakGuard()
                if !player.swing.brokeGuard {
                    player.swing.brokeGuard = true
                    events.append(.battle(.guardBreak, targetID: enemy.id))
                }
            }
            if enemy.vulnerable && (plan != nil || enemy.role != .skeleton || !techniques.isEmpty) {
                enemies[i].countered = true
                if !player.swing.counter {
                    player.swing.counter = true
                    if techniques.contains(.ironOath) {
                        player.guardCharge = max(1, player.guardCharge)
                        if techniques.contains(.falcon) { player.falconPrimed = true }
                    }
                    events.append(.battle(.counter, targetID: enemy.id))
                }
            }
            if !techniques.isEmpty {
                applyTechniques(targetID: enemy.id, descending: descending, brokeGuard: brokeGuard)
            }
            let critical = random.roll(0...99) < 15
            var damage = random.roll(13...24)
            if buffTicks[.damage] != nil { damage *= 2 }
            if critical { damage = damage * 18 / 10 }
            enemies[i].health = max(0, enemies[i].health - damage)
            events.append(.hit(targetID: enemies[i].id, x: enemies[i].x, y: enemy.placement.y,
                               damage: damage, critical: critical))
            if player.swingTargets.count == 2 { events.append(.cleave) }
            if enemies[i].health == 0 {
                enemies[i].enter(.dead)
                rewardKill(enemies[i])
            } else if enemies[i].stunImmunity == 0 &&
                        (enemies[i].visualPose != .attack || (enemy.role == .mage && enemy.action == .windup)) {
                enemies[i].enter(.hit)
                enemies[i].stunImmunity = 40
            }
        }
    }

    /// A formation occupies one block of eight spawn IDs. Claim all groups
    /// touched by this cleave to avoid awarding twice at a section boundary.
    private mutating func claimCleaveBonus(_ spent: WritableKeyPath<Fighter, Bool>) -> Bool {
        let groups = Set(player.swingTargets.map { $0 / 8 })
        let members = enemies.indices.filter { groups.contains(enemies[$0].id / 8) }
        guard !members.contains(where: { enemies[$0][keyPath: spent] }) else { return false }
        for index in members { enemies[index][keyPath: spent] = true }
        return true
    }

    private mutating func applyTechniques(targetID: Int, descending: Bool, brokeGuard: Bool) {
        let oath = techniques.contains(.ironOath)
        let falcon = techniques.contains(.falcon)
        let reaper = techniques.contains(.reaper)
        player.swing.descended = player.swing.descended || descending

        if falcon && descending && !player.swing.rebound && (brokeGuard || player.swing.primedAtStart) {
            player.swing.rebound = true
            player.falconPrimed = oath && player.swing.counter
            player.velocityY = 13
            events.append(.battle(.rebound, targetID: targetID))
        }
        guard reaper && player.swingTargets.count >= 2 else { return }
        if !player.swing.cleaveHeal {
            player.swing.cleaveHeal = true
            if claimCleaveBonus(\.reaperSpent) {
                heal(5)
                events.append(.battle(.cleaveHeal, targetID: targetID))
            }
        }
        if oath && player.swing.counter && !player.swing.fullBlock {
            player.swing.fullBlock = true
            if claimCleaveBonus(\.fullBlockSpent) { player.guardCharge = 2 }
        }
        if falcon && player.swing.descended && !player.grounded && !player.airJumpGranted {
            player.airJumpGranted = true
            player.airJumpReady = true
            events.append(.battle(.airJump, targetID: targetID))
        }
    }

    private mutating func rewardKill(_ enemy: Fighter) {
        kills += 1
        if plan?.practice == true {
            // Retain the contact feedback without rolling Valor, healing
            // or loot that belongs to a scored march.
            events.append(.killed(id: enemy.id, x: enemy.x, y: enemy.y, valor: 0))
            return
        }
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
        if enemy.isElite && random.roll(0...99) < 15 { dropBuff(at: enemy.x, y: enemy.y) }
    }

    private mutating func updateEnemy(_ i: Int) {
        var enemy = enemies[i]
        if enemy.health > 0 && abs(enemy.x - player.x) > 1_100 {
            enemies[i].ember = nil
            return
        }
        enemy.advance()
        if enemy.id == 0 && plan?.learnControls == true {
            // A single tap always defeats the training skeleton. It reacts
            // when the knight approaches, but cannot attack a waiting child.
            if firstEncounterStarted && !enemy.noticed && enemy.canMove {
                enemy.noticed = true
                enemy.enter(.react)
            }
            enemies[i] = enemy
            return
        }
        if let pattern = enemy.role.pattern, enemy.health > 0 {
            enemy.updateCreature(toward: player, inLane: road.canInteract(with: enemy.id), attack: pattern)
            if plan?.simpleControls == true && enemy.role == .skull &&
                enemy.action == .windup && enemy.actionTicks == 0 {
                // Aim at the runner's projected path. Keep the dive locked
                // after this tick so it cannot chase a successful dodge.
                enemy.leapStride *= 0.25
            }
            if enemy.role == .mage {
                updateSpell(&enemy)
                enemies[i] = enemy
                return
            }
        } else if enemy.canMove {
            let delta = player.x - enemy.x
            let withinHeight = plan == nil ? player.y < 105 : abs(player.y - enemy.y) < 100
            let nearby = abs(delta) <= 340 && withinHeight && sharesLane(with: enemy) &&
                (enemy.id != 0 || firstEncounterStarted)
            if nearby {
                enemy.facing = delta < 0 ? -1 : 1
                if !enemy.noticed {
                    enemy.noticed = true
                    enemy.enter(.react)
                } else {
                    let attackRange = enemy.attackRange
                    if abs(delta) <= attackRange && enemy.cooldownTicks == 0 {
                        enemy.commitAttack(distance: abs(delta))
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
        enemy.moveRush()
        if plan != nil { road.constrain(&enemy, sections: sections) }
        let clearedRush = enemy.rushing && !player.grounded && player.y - enemy.y >= 48
        if enemy.action == .strike && !enemy.swingTargets.contains(player.id) &&
            sharesLane(with: enemy) && !clearedRush &&
            !(enemy.role == .hound && player.y >= enemy.y + 35) &&
            frames.overlap(enemy.placement, player.placement) {
            takeHit(from: &enemy)
        }
        enemies[i] = enemy
    }

    private mutating func updateSpell(_ enemy: inout Fighter) {
        guard var shot = enemy.ember else { return }
        enemy.ember = nil
        guard road.canInteract(with: enemy.id), shot.age < 115 else { return }
        if shot.age == 0 && !shot.reflected { events.append(.battle(.cast, targetID: enemy.id)) }
        shot.age += 1
        shot.x += shot.speed
        if shot.reflected {
            if abs(shot.x - enemy.x) <= 25 {
                let damage = enemy.health
                enemy.health = 0
                enemy.enter(.dead)
                events.append(.hit(targetID: enemy.id, x: enemy.x, y: enemy.y, damage: damage, critical: true))
                rewardKill(enemy)
                return
            }
        } else {
            let ahead = (shot.x - player.x) * Double(player.facing)
            let height = shot.y - player.y
            // The knight's two active frames reach about 140 points ahead.
            // Only the forward arc can return an incoming ember.
            if player.action == .strike, shot.speed * Double(player.facing) < 0,
               (0...142).contains(ahead), (-6...88).contains(height) {
                shot.reflected = true
                shot.speed = -shot.speed * 1.7
                shot.age = 0
                events.append(.battle(.reflect, targetID: enemy.id))
            } else if abs(ahead) <= 31 && (-10...95).contains(height) {
                takeHit(from: &enemy)
                return
            } else if (shot.x - player.x) * Double(enemy.facing) > 36 {
                // A clean jump leaves a brief counter window. The ember is
                // spent once it has gone past the player, never behind them.
                return
            }
        }
        enemy.ember = shot
    }

    private mutating func takeHit(from enemy: inout Fighter) {
        enemy.swingTargets.insert(player.id)
        guard player.invulnerability == 0 else { return }
        let tier = 1 + 0.15 * Double(enemy.tier)
        let low = Int(Double(enemy.isElite ? 12 : 8) * tier)
        let high = Int(Double(enemy.isElite ? 22 : 16) * tier)
        var damage = random.roll(low...high)
        if buffTicks[.shield] != nil {
            damage = max(1, damage / 2)
        } else if player.guardCharge > 0 {
            let full = player.guardCharge == 2
            player.guardCharge = 0
            events.append(.battle(.block, targetID: enemy.id))
            if full {
                player.invulnerability = 30
                return
            }
            damage = max(1, damage / 2)
        }
        player.health = max(0, player.health - damage)
        player.invulnerability = 30
        player.enter(player.health == 0 ? .dead : .hit)
        events.append(.hit(targetID: player.id, x: player.x, y: player.y,
                           damage: damage, critical: false))
        if player.health == 0 {
            endReason = .defeated
            defeatedByElite = enemy.isElite
            defeatedBy = enemy.role
        }
    }

    private mutating func collectLoot() {
        guard !road.onFerry else { return }
        for i in chests.indices where !chests[i].isOpen && !chests[i].isLocked &&
            abs(player.x - chests[i].x) <= 40 && abs(player.y - chests[i].y) <= 46 {
            chests[i].isOpen = true
            let chest = chests[i]
            events.append(.chestOpened(id: chest.id, x: chest.x))
            if chest.guardID != nil && journey.ration {
                journey.ration = false
                heal(15)
                events.append(.announcement("Nell’s ration"))
            }
            if chest.guardID == nil && random.roll(0...99) < 70 {
                heal(random.roll(20...45))
            } else {
                dropBuff(at: chest.x, y: chest.y)
            }
        }
        for pickup in pickups where abs(pickup.x - player.x) <= 35 && abs(pickup.y - player.y) <= 46 {
            buffTicks[pickup.kind] = Self.buffDuration
            events.append(.pickup(kind: pickup.kind, x: pickup.x))
        }
        pickups.removeAll { abs($0.x - player.x) <= 35 && abs($0.y - player.y) <= 46 }
        if let star = trail.collect(with: player) {
            // Partial arcs carry forward. Skipping a star never resets the charge.
            let charged = starsCollected.isMultiple(of: 3)
            events.append(.star(star, charged: charged))
            events.append(.progress(.star(id: star.id)))
            if charged {
                buffTicks[.damage] = Self.buffDuration
                events.append(.pickup(kind: .damage, x: player.x))
                heal(6)
            }
        }
    }

    private mutating func dropBuff(at x: Double, y: Double) {
        let kinds = PickupKind.allCases
        pickups.append(PickupSpawn(id: nextDropID, x: x, kind: kinds[random.roll(0...(kinds.count - 1))], y: y))
        nextDropID -= 1
    }

    mutating func heal(_ requested: Int) {
        let amount = min(requested, player.maxHealth - player.health)
        if amount > 0 {
            player.health += amount
            events.append(.healed(amount: amount, x: player.x))
        }
    }

    #if DEBUG
    public mutating func prepareForUITestStars() {
        player.x = 4_490
        player.health = 80
        distance = player.x - Self.startX
        streamWorld()
        enemies.removeAll()
        chests.removeAll()
    }

    public mutating func prepareForUITestCrossing() {
        player.x = RoadState.firstPost - 10
        enemies.removeAll()
    }

    public mutating func prepareForUITestWatchfire() {
        player.x = Self.startX + 120 * Self.pointsPerMeter
        player.health = 72
    }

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
