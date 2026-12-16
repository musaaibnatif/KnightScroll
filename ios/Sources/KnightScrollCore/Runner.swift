/// A lesson is visible only while waiting for an action. Demonstrations are
/// visual, so a player can always supply the actual input and earn the result.
public enum RunnerLesson: String, Sendable { case hit, jump }

/// A live prompt points at one opponent. Unlike a lesson it never poses the
/// knight, suspends the simulation or supplies a button press.
public struct RunnerCue: Equatable, Sendable {
    public let targetID: Int
    public let action: RunnerLesson
}

/// Give a player time to read the first move in the practice yard, and
/// another chance to see a counter if they get hit. A successful sequence
/// continues at full speed.
public struct PracticeFocus: Sendable {
    private enum State: Sendable { case ready, showing(Double), finished }
    private var state = State.ready

    public init() {}

    public mutating func slowMotion(at time: Double, cue: RunnerLesson?, acting: Bool, hurt: Bool) -> Bool {
        if hurt { state = .ready; return false }
        if acting { state = .finished }
        switch state {
        case .ready:
            guard cue != nil else { return false }
            state = .showing(time)
            return true
        case .showing(let start):
            guard cue != nil, time - start < 0.6 else {
                state = .finished
                return false
            }
            return true
        case .finished: return false
        }
    }
}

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

    /// Use the same lane and target as steering. Offer a move only during its
    /// usable input window, allowing for the jump arc or swing windup.
    public var runnerCue: RunnerCue? {
        guard let plan, plan.simpleControls, !plan.learnControls || lessonComplete,
              endReason == nil, !journey.practiceComplete, fire == nil, crossingOptions.isEmpty,
              player.grounded, player.canMove || player.visualPose == .attack,
              let foe = runnerTarget(contained: road.onFerry || plan.practice),
              foe.y == player.y else { return nil }
        let dx = foe.x - player.x
        let canHit = player.canMove && player.cooldownTicks == 0
        if let shot = foe.ember, !shot.reflected, canHit {
            // The two live swing cells cover ticks 7...17 after this input.
            // Leave a little margin at the inner hit and outer blade edges.
            let ahead = (shot.x - player.x) * Double(player.facing)
            let approach = -shot.speed * Double(player.facing)
            guard approach > 0, dx * Double(player.facing) > ahead,
                  (-6...88).contains(shot.y - player.y),
                  ahead - approach * 8 > 31, ahead - approach * 16 <= 142 else { return nil }
            return RunnerCue(targetID: foe.id, action: .hit)
        }
        if foe.braced {
            // Auto-run winds up near the apex. Speed carries the knight much
            // farther before that point, so prompt earlier on the road.
            let fast = !plan.practice && buffTicks[.speed] != nil
            let inRange = plan.practice ? (30...220).contains(abs(dx)) : (fast ? 155...280 : 60...220).contains(dx)
            guard player.canMove, player.cooldownTicks <= 12, inRange,
                  foe.action != .windup || foe.actionTicks <= 12 else { return nil }
            // In mixed formations a late jump can carry the knight past the
            // guard before the apex. Steering would then target the next foe.
            if dx < (fast ? 230 : 150), enemies.contains(where: {
                $0.health > 0 && $0.x > foe.x && $0.x < foe.x + 180 && road.canInteract(with: $0.id)
            }) { return nil }
            // A raised landing at the apex can ground the player before
            // contact, turning the downward swing into a blocked one.
            if !plan.practice {
                let apexX = player.x + 140 + 6 * Double(min(14, buffTicks[.speed] ?? 0))
                if sections.contains(where: { section in
                    section.surfaces.contains { $0.oneWay && $0.y > player.y && $0.y < player.y + 76 &&
                        $0.startX <= apexX && apexX <= $0.endX }
                }) { return nil }
            }
            return RunnerCue(targetID: foe.id, action: .jump)
        }
        if foe.rushing {
            // The 11-tick rush should cross during the high part of a jump.
            // A low crypt ceiling can prevent reaching the 48-point clearance.
            guard foe.action == .windup, (24...32).contains(foe.actionTicks),
                  dx * Double(foe.facing) < 0,
                  !sections.contains(where: { section in
                      guard let roof = section.ceiling else { return false }
                      return roof.startX <= player.x && player.x <= roof.endX
                  }) else { return nil }
            return RunnerCue(targetID: foe.id, action: .jump)
        }
        // In the yard a player can follow the highlighted buttons for the
        // entire drill. After a dodge, cue the real counter swing as well.
        if plan.practice, canHit, abs(dx) <= 115, dx * Double(player.facing) > 0,
           foe.role != .sentry || foe.action == .recover,
           foe.role != .mage, foe.action != .strike,
           foe.action != .windup || (foe.role == .skeleton && foe.actionTicks < 20),
           foe.role != .skull || (foe.action == .recover && foe.actionTicks <= 24) {
            return RunnerCue(targetID: foe.id, action: .hit)
        }
        if foe.role == .hound {
            // A long leap reaches the knight near its end. Jumping at the
            // start of the crouch would land directly on the hound.
            guard (foe.action == .windup && foe.actionTicks >= 21) || foe.action == .strike,
                  dx * Double(foe.facing) < -110 else { return nil }
            return RunnerCue(targetID: foe.id, action: .jump)
        }
        if highRoadDuel(foe), abs(dx) <= 115, canHit, foe.action != .strike,
           dx * Double(player.facing) > 0 {
            return RunnerCue(targetID: foe.id, action: .hit)
        }
        if foe.isElite, (0...125).contains(dx), canHit, foe.action != .strike,
           foe.action != .windup || foe.actionTicks < 31 {
            return RunnerCue(targetID: foe.id, action: .hit)
        }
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
        // A guard break or a dodged rush can leave the objective behind
        // the player. Keep the next swing in range while they are fighting.
        // A second jump against the wounded sentry behind the knight
        // should rise in place instead of carrying them into the bridge gap.
        // Releasing Hit through recovery lets the runner carry on as usual.
        let returnJump = foe.role == .sentry && foe.braced && foe.health < foe.maxHealth && dx < 0
        if highRoadDuel(foe), range <= 115, player.y >= foe.y,
           player.grounded || foe.action == .hit || foe.action == .recover || returnJump,
           input.attack || player.cooldownTicks > 0 {
            input.move = 0
        }
        return input
    }

    private func highRoadDuel(_ foe: Fighter) -> Bool {
        plan?.charter == .highRoad && journey.fires < 3 && (foe.id == 10 || foe.id == 120)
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
