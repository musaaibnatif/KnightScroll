public struct GameInput: Equatable, Sendable {
    public var move: Double
    public var jump: Bool
    public var attack: Bool

    /// Movement is held. Jump and attack are edges delivered once at the next simulation tick.
    public init(move: Double = 0, jump: Bool = false, attack: Bool = false) {
        self.move = move.isFinite ? min(1, max(-1, move)) : 0
        self.jump = jump
        self.attack = attack
    }
}

public enum EndReason: String, Codable, Sendable {
    case defeated, fell
}

public enum FighterAction: String, Sendable {
    case idle, run, jump, windup, strike, recover, hit, dead

    fileprivate var blocksMovement: Bool {
        switch self {
        case .windup, .strike, .recover, .hit, .dead: return true
        case .idle, .run, .jump: return false
        }
    }
}

public struct Fighter: Equatable, Sendable {
    public let id: Int
    public let isBoss: Bool
    public let maxHealth: Int
    public fileprivate(set) var health: Int
    public fileprivate(set) var x: Double
    public fileprivate(set) var y: Double
    public fileprivate(set) var facing: Int
    public fileprivate(set) var grounded = true
    public fileprivate(set) var action = FighterAction.idle
    public fileprivate(set) var actionTicks = 0

    fileprivate let spawnX: Double
    fileprivate var velocityY = 0.0
    fileprivate var immuneTicks = 0
    fileprivate var chasing = false

    fileprivate init(id: Int, x: Double, y: Double, facing: Int, health: Int, isBoss: Bool) {
        self.id = id
        self.x = x
        self.y = y
        self.spawnX = x
        self.facing = facing
        self.maxHealth = health
        self.health = health
        self.isBoss = isBoss
    }

    fileprivate mutating func enter(_ next: FighterAction) {
        if action != next {
            action = next
            actionTicks = 0
        }
    }

    fileprivate mutating func takeDamage(_ damage: Int) {
        guard health > 0, immuneTicks == 0 else { return }
        health = max(0, health - damage)
        enter(health == 0 ? .dead : .hit)
        immuneTicks = 14
    }
}

/// A fixed-step simulation. Positions are world points measured from each fighter's feet.
public struct GameSession {
    public static let tickDuration = 1.0 / 60.0

    public private(set) var tick = 0
    public private(set) var player: Fighter
    public private(set) var enemies: [Fighter] = []
    public private(set) var sections: [WorldSection] = []
    public private(set) var score = 0
    public private(set) var distance = 0.0
    public private(set) var firstEncounterStarted = false
    public private(set) var firstEncounterCompleted = false
    public private(set) var endReason: EndReason?

    private static let startX = 100.0
    private static let footRadius = 8.0
    private let world: WorldGenerator
    private let opening: OpeningDifficulty
    private let firstSpawnX: Double?
    private var random: CombatRandom
    private var sectionIndex = -1
    private var surfaces: [Surface] = []
    private var spawnFrontier = -1.0

    public init(seed: UInt64, opening: OpeningDifficulty = .standard) {
        self.opening = opening
        world = WorldGenerator(seed: seed, opening: opening)
        firstSpawnX = world.section(at: 0).enemies.first(where: { $0.id == 0 })?.x
        random = CombatRandom(seed: seed)
        player = Fighter(id: -1, x: Self.startX, y: 0, facing: 1, health: 100, isBoss: false)
        updateWorld()
    }

    public mutating func step(_ input: GameInput) {
        guard endReason == nil else { return }
        tick += 1
        let playerStrike = Self.advanceAction(&player, windup: 4, recovery: 10)
        let canMove = !player.action.blocksMovement
        let axis = input.move.isFinite ? min(1, max(-1, input.move)) : 0
        if canMove {
            if axis != 0 { player.facing = axis < 0 ? -1 : 1 }
            if input.jump && player.grounded {
                player.velocityY = 10.8
                player.grounded = false
            }
            if input.attack { player.enter(.windup) }
        }
        Self.move(&player, dx: canMove ? axis * 4.5 : 0, surfaces: surfaces)
        if !player.action.blocksMovement {
            player.enter(player.grounded ? (axis == 0 ? .idle : .run) : .jump)
        }
        distance = max(distance, player.x - Self.startX)
        updateWorld()
        if player.y < -180 {
            player.health = 0
            player.enter(.dead)
            endReason = .fell
            return
        }

        if let firstSpawnX, abs(player.x - firstSpawnX) <= 280 {
            firstEncounterStarted = true
        }
        if playerStrike { strikeEnemies() }
        for index in enemies.indices {
            updateEnemy(at: index)
            if player.health == 0 {
                endReason = .defeated
                break
            }
        }
        if endReason == nil, let firstSpawnX, player.x >= firstSpawnX + 280 {
            firstEncounterCompleted = firstEncounterStarted
        }
        enemies.removeAll { enemy in
            (enemy.action == .dead && enemy.actionTicks >= 32) ||
            enemy.x < player.x - 1_000
        }
    }

    private mutating func updateWorld() {
        let current = Int(player.x / WorldGenerator.sectionWidth)
        if current != sectionIndex {
            sectionIndex = current
            sections = (max(0, current - 1)...(current + 1)).map { world.section(at: $0) }
            surfaces = sections.flatMap(\.surfaces)
        }
        let ahead = player.x + 960
        guard ahead > spawnFrontier else { return }
        for section in sections {
            for spawn in section.enemies where spawn.x > spawnFrontier && spawn.x <= ahead {
                enemies.append(Fighter(id: spawn.id, x: spawn.x, y: spawn.y, facing: -1,
                                       health: spawn.isBoss ? 80 : 40, isBoss: spawn.isBoss))
            }
        }
        spawnFrontier = ahead
    }

    /// Returns true only on the first tick of a strike, regardless of rendering rate.
    private static func advanceAction(_ actor: inout Fighter, windup: Int, recovery: Int) -> Bool {
        actor.actionTicks += 1
        actor.immuneTicks = max(0, actor.immuneTicks - 1)
        switch actor.action {
        case .windup where actor.actionTicks >= windup:
            actor.enter(.strike)
            return true
        case .strike where actor.actionTicks >= 3:
            actor.enter(.recover)
        case .recover where actor.actionTicks >= recovery, .hit where actor.actionTicks >= 7:
            actor.enter(.idle)
        default:
            break
        }
        return false
    }

    private static func move(_ actor: inout Fighter, dx: Double, surfaces: [Surface]) {
        var nextX = max(0, actor.x + dx)
        if dx != 0 {
            for surface in surfaces where !surface.oneWay && actor.y < surface.y - 0.01 {
                if dx > 0 && actor.x + footRadius <= surface.startX {
                    nextX = min(nextX, surface.startX - footRadius)
                } else if dx < 0 && actor.x - footRadius >= surface.endX {
                    nextX = max(nextX, surface.endX + footRadius)
                }
            }
        }
        actor.x = nextX
        actor.velocityY -= 0.45
        let nextY = actor.y + actor.velocityY
        var landing: Double?
        if actor.velocityY <= 0 {
            // Allow ascending through a one-way ledge; use the highest crossed top on descent.
            for surface in surfaces where actor.x + footRadius > surface.startX &&
                actor.x - footRadius < surface.endX &&
                actor.y >= surface.y && nextY <= surface.y {
                landing = max(landing ?? surface.y, surface.y)
            }
        }
        actor.grounded = landing != nil
        actor.y = landing ?? nextY
        if actor.grounded { actor.velocityY = 0 }
    }

    private static func reaches(_ attacker: Fighter, _ target: Fighter, reach: Double) -> Bool {
        let ahead = (target.x - attacker.x) * Double(attacker.facing)
        return ahead >= -12 && ahead <= reach && abs(target.y - attacker.y) < 46
    }

    private mutating func strikeEnemies() {
        for index in enemies.indices where enemies[index].health > 0 && enemies[index].immuneTicks == 0 {
            guard Self.reaches(player, enemies[index], reach: 70) else { continue }
            let damage = random.roll(8...20)
            enemies[index].takeDamage(damage)
            if enemies[index].health == 0 {
                score += random.roll(enemies[index].isBoss ? 25...50 : 10...16)
                if enemies[index].id == 0 { firstEncounterCompleted = true }
            }
        }
    }

    private mutating func updateEnemy(at index: Int) {
        var enemy = enemies[index]
        // On a long retreat, preserve already-streamed encounters beyond the loaded terrain.
        if enemy.health > 0 && enemy.x > player.x + 1_100 { return }
        let easierOpening = opening == .gentle && enemy.id == 0
        let strike = Self.advanceAction(&enemy, windup: easierOpening ? 36 : 24, recovery: 23)
        if strike && player.immuneTicks == 0 && Self.reaches(enemy, player, reach: 55) {
            player.takeDamage(random.roll(8...18))
        }
        if !enemy.action.blocksMovement {
            let difference = player.x - enemy.x
            let encounterOpen = enemy.id != 0 || firstEncounterStarted
            let nearby = encounterOpen && abs(difference) <= 280 && abs(player.y - enemy.y) < 145
            // Hysteresis keeps the enemy engaged when the knight retreats a few steps.
            enemy.chasing = nearby || (enemy.chasing && abs(difference) < 380)
            var dx = 0.0
            if enemy.chasing {
                enemy.facing = difference < 0 ? -1 : 1
                if Self.reaches(enemy, player, reach: 47) {
                    enemy.enter(.windup)
                } else if abs(difference) > 25 {
                    dx = Double(enemy.facing) * 1.6
                }
            } else {
                if enemy.x <= enemy.spawnX - 42 { enemy.facing = 1 }
                if enemy.x >= enemy.spawnX + 42 { enemy.facing = -1 }
                dx = Double(enemy.facing) * 0.6
            }
            if enemy.grounded && dx != 0 {
                let toe = enemy.x + dx + Double(enemy.facing) * Self.footRadius
                let supported = surfaces.contains {
                    toe >= $0.startX && toe <= $0.endX && abs($0.y - enemy.y) < 1
                }
                if !supported {
                    dx = 0
                    if !enemy.chasing { enemy.facing *= -1 }
                }
            }
            Self.move(&enemy, dx: dx, surfaces: surfaces)
            if !enemy.action.blocksMovement { enemy.enter(dx == 0 ? .idle : .run) }
        } else if enemy.health > 0 {
            Self.move(&enemy, dx: 0, surfaces: surfaces)
        }
        enemies[index] = enemy
    }
}

/// Independent from terrain selection so combat draws never shuffle future sections.
private struct CombatRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed ^ 0xD1B54A32D192ED03
    }

    mutating func roll(_ range: ClosedRange<Int>) -> Int {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        return range.lowerBound + Int(value % UInt64(range.count))
    }
}
