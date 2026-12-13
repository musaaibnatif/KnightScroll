/// A single, foot-relative description shared by the game and the Armory.
/// x and y are in world points with positive y upwards, including for the preview.
public struct KnightAppearance: Sendable {
    public enum Layer: Int, CaseIterable, Sendable {
        case mantle, echo, landing, burst, guardSpark, impact

        /// The knight is drawn at zero. Never rely on SpriteKit sibling order.
        public var depth: Double {
            switch self {
            case .mantle: -0.5
            case .echo: -0.1
            case .landing: 0.1
            case .burst: 0.2
            case .guardSpark: 0.3
            case .impact: 0.4
            }
        }
    }

    public struct Effect: Sendable, Equatable {
        public let layer: Layer
        public let item: Cosmetic
        public let frame: Int
        public let x: Double
        public let y: Double
        public let facing: Int
        public let height: Double
        public let opacity: Double
    }

    public let actor: ActorPlacement
    /// Active strike frames replace the actor texture. There is no extra arc on top.
    public let blade: Cosmetic?
    public private(set) var effects: [Effect] = []

    public static func player(_ fighter: Fighter, tick: Int, outfit: Outfit, rank: Int,
                              events: KnightEffectEvents, reduced: Bool) -> Self {
        Self(actor: fighter.placement, tick: tick,
             strikeAge: fighter.action == .strike ? fighter.actionTicks : nil,
             outfit: fighter.health > 0 ? outfit : Outfit(), rank: rank, reduced: reduced,
             landing: events.landing, guardBreak: events.guardBreak, kill: events.meleeKill,
             impact: events.impact)
    }

    private typealias Mark = KnightEffectEvents.Mark

    private init(actor: ActorPlacement, tick: Int, strikeAge: Int?, outfit: Outfit,
                 rank: Int, reduced: Bool, landing: Mark?, guardBreak: Mark?, kill: Mark?, impact: Mark?) {
        self.actor = actor
        blade = actor.pose == .attack && !SweepMask.spans(for: actor.index).isEmpty ? outfit.blade : nil
        guard outfit.blade != nil || outfit.mantle != nil || outfit.steps != nil else { return }

        func age(_ event: Mark?, duration: Int) -> Int? {
            guard let event, (0..<duration).contains(tick - event.tick) else { return nil }
            return tick - event.tick
        }

        let direction = Double(actor.facing)
        if let item = outfit.mantle {
            effects.append(Effect(layer: .mantle, item: item, frame: reduced ? 3 : tick / 5 % 7,
                                  x: actor.x - direction * 14, y: actor.y + 54,
                                  facing: actor.facing, height: 93, opacity: 0.84))
        }
        if blade == nil, outfit.blade == .moonsteel, rank >= 3, !reduced, let kill,
           let elapsed = age(kill, duration: 18), elapsed >= 6 {
            // Use the actual strike silhouette and its original pivot even after a turn.
            effects.append(Effect(layer: .echo, item: .moonsteel, frame: kill.frame,
                                  x: kill.x, y: kill.y, facing: kill.facing,
                                  height: 96 * actor.scale, opacity: Double(18 - elapsed) / 19))
        }
        if let item = outfit.steps, let landing,
           let elapsed = age(landing, duration: reduced ? 7 : 18) {
            effects.append(Effect(layer: .landing, item: item, frame: reduced ? 3 : elapsed / 2,
                                  x: landing.x - Double(landing.facing) * 5, y: landing.y + 12,
                                  facing: landing.facing, height: 88, opacity: 1))
        }
        if blade != nil, let elapsed = strikeAge, (0..<9).contains(elapsed),
           outfit.matchedTheme != nil, let item = outfit.steps {
            effects.append(Effect(layer: .burst, item: item, frame: reduced ? 3 : elapsed,
                                  x: actor.x + direction * 90, y: actor.y + 88,
                                  facing: actor.facing, height: 78, opacity: 1))
        }
        if outfit.blade == .moonsteel, rank >= 2, let guardBreak,
           let elapsed = age(guardBreak, duration: reduced ? 7 : 14) {
            effects.append(Effect(layer: .guardSpark, item: .wisp, frame: reduced ? 3 : elapsed / 2,
                                  x: guardBreak.x, y: guardBreak.y, facing: guardBreak.facing,
                                  height: 72, opacity: 1))
        }
        if outfit.blade != nil, let impact, let elapsed = age(impact, duration: reduced ? 7 : 14) {
            effects.append(Effect(layer: .impact, item: .wisp, frame: reduced ? 3 : elapsed / 2,
                                  x: impact.x, y: impact.y, facing: impact.facing,
                                  height: 72, opacity: 1))
        }
    }

    public static let previewHalfCycle = 160
    public static let previewStrike = 80

    /// Stage an example encounter on the same 60 Hz clock used by combat.
    /// The neutral foot pivot is (0, 0). The second half is its horizontal reflection.
    public static func preview(tick: Int, outfit: Outfit, rank: Int, reduced: Bool) -> Self {
        let cycle = reduced ? previewStrike : max(0, tick) % (2 * previewHalfCycle)
        let t = cycle % previewHalfCycle
        let direction = cycle < previewHalfCycle ? 1 : -1
        let strike = previewStrike
        let jumpStart = 28
        let landed = 56
        let pose: ActorPose
        let frame: Int
        var lift = 0.0
        switch t {
        case 15..<jumpStart:
            pose = .run
            frame = Fighter.animationFrame(at: t - 15)
        case jumpStart..<landed:
            pose = .jump
            let progress = Double(t - jumpStart) / Double(landed - jumpStart)
            lift = 120 * progress * (1 - progress)
            frame = min(2, Fighter.animationFrame(at: t - jumpStart))
        case (strike - 6)..<(strike + 16):
            pose = .attack
            frame = Fighter.animationFrame(at: t - (strike - 6))
        default:
            pose = .idle
            frame = Fighter.animationFrame(at: t) % 10
        }
        let actor = ActorPlacement(actor: .knight, pose: pose, index: frame, x: 0, y: lift,
                                   facing: direction, scale: Fighter.knightScale)
        let contact = Mark(tick: strike, x: Double(direction) * 90, y: 54, facing: direction)
        let kill = Mark(tick: strike, x: 0, y: 0, facing: direction, frame: 1)
        let landing = Mark(tick: reduced ? strike : landed, x: 0, y: 0, facing: direction)
        return Self(actor: actor, tick: t, strikeAge: t - strike, outfit: outfit, rank: rank,
                    reduced: reduced, landing: landing, guardBreak: contact, kill: kill, impact: nil)
    }
}
