/// Sample once after every simulation step, including steps between display frames.
/// Marks are world-space snapshots. The renderer decides how long each stays visible.
public struct KnightEffectEvents: Sendable {
    public struct Mark: Equatable, Sendable {
        public let tick: Int
        public fileprivate(set) var x: Double
        public let y: Double
        public let facing: Int
        public let frame: Int

        public init(tick: Int, x: Double, y: Double, facing: Int, frame: Int = 1) {
            self.tick = tick
            self.x = x
            self.y = y
            self.facing = facing
            self.frame = frame
        }
    }

    public private(set) var landing: Mark?
    public private(set) var guardBreak: Mark?
    public private(set) var meleeKill: Mark?
    public private(set) var impact: Mark?

    private var landingDeckOffset: Double?
    private var swingTargets: Set<Int> = []

    public init() {}

    public mutating func record(_ session: GameSession, wasGrounded: Bool) {
        let knight = session.player
        guard knight.health > 0, session.endReason == nil else {
            self = Self()
            return
        }

        let deck = session.road.onFerry ? session.road.deck : nil
        if !wasGrounded && knight.grounded {
            landing = Mark(tick: session.tick, x: knight.x, y: knight.y, facing: knight.facing)
            landingDeckOffset = deck.map { knight.x - $0.startX }
        } else if let offset = landingDeckOffset {
            if let deck {
                landing?.x = deck.startX + offset
            } else {
                landing = nil
                landingDeckOffset = nil
            }
        }

        // Only the first hit on a target during a swing can be melee. A reflected
        // ember can finish that same mage during the swing, even on the same tick.
        if knight.action != .strike && knight.action != .hit { swingTargets.removeAll(keepingCapacity: true) }
        var brokenGuardID: Int?
        var contact: (id: Int, melee: Bool, point: Mark, mage: Bool)?
        for event in session.events {
            switch event {
            case .battle(.guardBreak, let id):
                brokenGuardID = id
            case .hit(let id, let x, let y, _, _) where id != knight.id:
                let melee = knight.swingTargets.contains(id) && swingTargets.insert(id).inserted
                let target = session.enemies.first { $0.id == id }
                let point = Mark(tick: session.tick, x: x, y: y + Self.hitHeight(target), facing: knight.facing)
                contact = (id, melee, point, target?.role == .mage)
                if melee && brokenGuardID == id { guardBreak = point }
                if melee && knight.action == .hit { impact = point }
            case .killed(let id, _, _, _):
                guard let contact, contact.id == id else { continue }
                if contact.melee && knight.action == .strike {
                    meleeKill = Mark(tick: session.tick, x: knight.x, y: knight.y,
                                     facing: knight.facing, frame: knight.visualFrame)
                } else if !contact.melee && contact.mage {
                    impact = contact.point
                }
            default: break
            }
        }
    }

    // Hit events already contain the creature's lift. Aim at the torso above
    // that pivot, using the cast height for embers and the scaled skeleton body.
    private static func hitHeight(_ target: Fighter?) -> Double {
        switch target?.role {
        case .mage: 41
        case .hound, .skull: 30
        default: 16 * (target?.visualScale ?? 2.3)
        }
    }
}
