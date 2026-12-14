/// A lesson is visible only while waiting for an action. Demonstrations are
/// visual, so a player can always supply the actual input and earn the result.
public enum RunnerLesson: String, Sendable { case hit, jump }

extension GameSession {
    public static let lessonCartX = startX + 19 * pointsPerMeter
    private static let takeoffX = lessonCartX - 120

    public var lessonComplete: Bool {
        plan?.learnControls == true && player.x >= Self.lessonCartX + 60
    }

    public var lesson: RunnerLesson? {
        guard plan?.learnControls == true, !lessonComplete, player.grounded else { return nil }
        if player.x >= Self.takeoffX { return .jump }
        if player.canMove, let first = enemies.first(where: { $0.id == 0 && $0.health > 0 }),
           (0...95).contains(first.x - player.x) { return .hit }
        return nil
    }

    /// Translate two buttons into the ordinary movement and attack inputs.
    /// No hit, kill or reward can skip the normal animation and mask checks.
    mutating func runnerInput(_ raw: GameInput) -> GameInput {
        var input = raw
        input.move = 1
        if player.canMove { player.facing = 1 }
        if plan?.learnControls == true && !lessonComplete {
            input.move = lessonPace(jump: raw.jump)
            return input
        }
        let contained = road.onFerry || plan?.practice == true
        guard let foe = runnerTarget(contained: contained) else {
            if contained { input.move = 0 }
            return input
        }

        let dx = foe.x - player.x
        let range = abs(dx)
        if player.canMove { player.facing = dx < 0 ? -1 : 1 }

        // Stay in reach for a short counter after jumping over a committed
        // leap. Leave if the target is already well behind the knight.
        if (foe.role == .hound && (foe.action == .windup || foe.action == .strike)) ||
            foe.rushing || (foe.vulnerable && range <= 150 && foe.actionTicks < 28) {
            input.move = 0
        } else if foe.role == .mage && (foe.action == .windup || foe.ember != nil) {
            // Give the player time to see the cast and time their reflection.
            input.move = 0
        } else if foe.role == .skull && (foe.action == .windup || foe.action == .strike) {
            if dx <= -48 { input.move = 0 }
        } else if foe.braced && !player.grounded && player.y > foe.y &&
                    player.velocityY <= 1 && range <= 125 {
            // The jump is the gesture. Start the normal windup near the apex
            // so the swing can make contact while descending.
            input.attack = true
            if range <= 90 { input.move = 0 }
        } else if contained {
            // Move relative to the deck, which supplies its own forward speed.
            input.move = range > 85 ? (dx > 0 ? 0.5 : -0.5) : 0
        } else if player.grounded && !input.jump && dx > 0 && dx <= 220 {
            input.move = dx > 126 ? 0.55 : 0.27
        }
        return input
    }

    private func lessonPace(jump: Bool) -> Double {
        if let first = enemies.first(where: { $0.id == 0 && $0.health > 0 }),
           player.x < first.x, player.grounded && !jump {
            let untilStop = first.x - player.x - 95
            return min(0.7, max(0, untilStop / 10))
        }
        // A jump too far from the cart must finish before trying again.
        // Never consume an early press, clip through the cart or lose health.
        if player.x <= Self.takeoffX && !jump && (player.grounded || player.velocityY < 0) {
            return min(1, (Self.takeoffX - player.x) / 10)
        }
        return 1
    }

    private func runnerTarget(contained: Bool) -> Fighter? {
        var closest: Fighter?
        var distance = contained ? Double.infinity : 500
        for enemy in enemies where enemy.health > 0 && road.canInteract(with: enemy.id) {
            let dx = enemy.x - player.x
            guard abs(dx) < distance, abs(enemy.y - player.y) < 80, contained || dx >= -160 else { continue }
            distance = abs(dx)
            closest = enemy
        }
        return closest
    }
}

/// Repeat the hint while the lesson is unresolved. Holding Hit at the cart
/// cannot defer Jump, even during the recovery frames of a swing.
public struct RunnerGuidance: Sendable {
    private var waiting: RunnerLesson?
    private var elapsed = 0
    public var demo: RunnerLesson? { elapsed >= 180 ? waiting : nil }
    public var demoTick: Int { max(0, elapsed - 180) }

    public init() {}

    public mutating func step(_ lesson: RunnerLesson?, input: GameInput) {
        if waiting != lesson || lesson == nil || input.jump || (lesson == .hit && input.attack) {
            waiting = lesson
            elapsed = 0
        } else {
            elapsed = (elapsed + 1) % 222
        }
    }
}
