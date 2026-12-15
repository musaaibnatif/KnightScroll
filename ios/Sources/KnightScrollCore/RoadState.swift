public enum Crossing: String, Sendable {
    case street, bridge, ferry

    /// Possible reward for the first fork. The second dock is a separate job.
    public var bonus: PickupKind {
        switch self {
        case .bridge: .speed
        case .street: .damage
        case .ferry: .shield
        }
    }

    public var bonusHint: String {
        switch self {
        case .bridge: "Stay on the bridge to earn Speed"
        case .street: "Beat both guards to boost damage"
        case .ferry: "Clear the deck to earn a shield"
        }
    }
}

extension GameSession {
    /// Freeze on a real fork only. The simulation and the scene read the same
    /// options, so a late tap, duplicate tap or unavailable route does nothing.
    public var crossingOptions: [Crossing] {
        guard let plan, plan.simpleControls, !plan.practice, endReason == nil, fire == nil else { return [] }
        return road.options(at: player.x, plan: plan)
    }

    /// The banner belongs to the first district only. After a missed deck,
    /// leave the return ferry available without promising a lost objective.
    public var bannerRoute: Crossing? {
        guard journey.fires < 3, let charter = plan?.charter else { return nil }
        let lane: Crossing
        switch charter {
        case .highRoad:
            guard road.crossing == nil else { return nil }
            lane = .bridge
        case .riverGuard:
            guard road.crossing == nil || journey.firstDeck else { return nil }
            lane = .ferry
        }
        return crossingOptions.contains(lane) ? lane : nil
    }

    @discardableResult
    public mutating func selectCrossing(_ choice: Crossing) -> Bool {
        guard crossingOptions.contains(choice) else { return false }
        road.choose(choice, player: &player)
        return true
    }
}

/// Only the current district's moving objects are retained. The static section
/// geometry can be regenerated at any point without respawning a spent ferry.
public struct RoadState: Sendable {
    public static let sectionsPerDistrict = 16
    public static let districtWidth = Double(sectionsPerDistrict) * WorldGenerator.sectionWidth
    public static let firstPost = 1_760.0
    public static let secondPost = 11_100.0
    public static let postRadius = 175.0
    public static let crossingExit = 3_600.0
    private static let secondExit = 13_100.0
    private static let deckWidth = 480.0
    private static let deckHeight = -36.0
    private static let sailSpeed = 4.5

    public private(set) var deck: Surface?
    public private(set) var exit: Surface?
    public private(set) var lastDeck: Int?
    public private(set) var completedTrips = 0
    public private(set) var cleanBridge = false
    public var onFerry: Bool { trip != nil }
    public private(set) var crossing: Crossing?

    private var district = 0
    private var origin: Double { Double(district) * Self.districtWidth }
    private var climbedBridge = false
    private var failedBridge = false
    // The requested lane is separate from the earned exit. Choosing a boat
    // starts a trip, it never clears the enemies or awards the cargo.
    private var chosenLane: Crossing?
    private var resolvedPost = 0
    private var trip: Int?
    private var boardingX: Double?
    private var leftEdgeGrace = 0
    private var queuedJump = 0
    private var safeX = GameSession.startX
    private var safeY = 0.0

    public init() {}

    // Reserved spawn slots never collide with the room's static formation.
    public func isDeckEnemy(_ id: Int) -> Bool {
        switch id % 128 {
        case 14, 62, 63: true
        default: false
        }
    }

    func canInteract(with id: Int) -> Bool {
        if crossing == nil {
            // The street pair and bridge guard occupy overlapping x ranges.
            // An airborne strike on one route must not reach the other.
            if chosenLane == .bridge && (8...9).contains(id % 128) { return false }
            if chosenLane == .street && id % 128 == 10 { return false }
        }
        return isDeckEnemy(id) == onFerry
    }

    fileprivate func options(at position: Double, plan: RoadPlan) -> [Crossing] {
        guard !onFerry else { return [] }
        let x = position - origin
        if resolvedPost == 0, crossing == nil, (Self.firstPost...Self.firstPost + Self.postRadius).contains(x) {
            var paths: [Crossing] = [.street]
            if plan.projects.contains(.bridge) { paths.insert(.bridge, at: 0) }
            if plan.projects.contains(.ferry) { paths.append(.ferry) }
            return paths.count > 1 ? paths : []
        }
        if resolvedPost < 2, (Self.secondPost...Self.secondPost + Self.postRadius).contains(x),
           plan.hasSecondFerry { return [.street, .ferry] }
        return []
    }

    fileprivate mutating func choose(_ choice: Crossing, player: inout Fighter) {
        let number = player.x - origin >= Self.secondPost ? 2 : 1
        resolvedPost = number
        if number == 1 { chosenLane = choice }
        queuedJump = 0
        leftEdgeGrace = 0
        deck = nil
        guard choice != .street else { return }
        // Also handle arriving mid-jump or mid-swing. Starting the arc here
        // makes boarding independent of frame rate and movement speed.
        player.velocityY = 11
        player.grounded = false
        if choice == .ferry {
            let post = number == 1 ? Self.firstPost : Self.secondPost
            deck = ferry(at: origin + post - 300)
            trip = number
            boardingX = player.x
        }
    }

    mutating func unlockExit(districtIndex: Int) {
        guard district == districtIndex else { return }
        exit = Surface(startX: origin + 8_100, endX: origin + 8_530, y: 54, oneWay: true)
    }

    mutating func finishCrossing(player: Fighter) -> Crossing? {
        guard crossing == nil, !onFerry, player.x >= origin + Self.crossingExit else { return nil }
        if lastDeck == 1 {
            crossing = .ferry
        } else if climbedBridge && player.y >= 108 {
            crossing = .bridge
            cleanBridge = !failedBridge
        } else {
            crossing = .street
        }
        return crossing
    }

    mutating func revive(_ player: inout Fighter) {
        if onFerry, let deck {
            // The moving deck is the only supported location on the water.
            player.x = min(deck.endX - 25, max(deck.startX + 25, player.x))
            player.y = deck.y
        } else {
            player.x = safeX
            player.y = safeY
        }
        player.grounded = true
        player.velocityY = 0
        queuedJump = 0
        leftEdgeGrace = 0
    }

    /// Called after the horizontal move but before streaming and combat.
    mutating func advance(plan: RoadPlan, player: inout Fighter, enemies: inout [Fighter],
                          sections: [WorldSection], input: GameInput) {
        lastDeck = nil
        let nextDistrict = Int(player.x / Self.districtWidth)
        if nextDistrict > district {
            district = nextDistrict
            resolvedPost = 0
            chosenLane = nil
            crossing = nil
            deck = nil
            exit = nil
            climbedBridge = false
            failedBridge = false
            cleanBridge = false
        }

        // Accept a jump tapped just before landing, or a few frames after
        // stepping off the lip. Don't jump again on a real airborne press.
        if input.jump && player.velocityY <= 0 { queuedJump = 6 }
        if player.velocityY > 0 {
            leftEdgeGrace = 0
            queuedJump = 0
        } else if queuedJump > 0 && (player.grounded || leftEdgeGrace > 0) &&
                    (player.canMove || player.visualPose == .attack) {
            player.velocityY = 11
            leftEdgeGrace = 0
            queuedJump = 0
        }
        queuedJump = max(0, queuedJump - 1)
        leftEdgeGrace = max(0, leftEdgeGrace - 1)

        if !onFerry { prepareDeck(plan: plan, player: player, input: input) }
        if let trip, let deck {
            let abandon = !plan.simpleControls && input.jump && input.move > 0
            sail(trip: trip, deck: deck, player: &player, enemies: &enemies, abandon: abandon)
        } else {
            if plan.simpleControls { assistJump(&player, plan: plan) }
            moveOnRoad(&player, sections: sections)
        }

        if player.grounded {
            safeX = player.x
            safeY = player.y
            leftEdgeGrace = 6
            if crossing == nil && !onFerry && plan.projects.contains(.bridge) {
                let x = player.x - origin
                if x >= 1_845 && x < Self.crossingExit && player.y >= 54 { climbedBridge = true }
                if climbedBridge && player.y == 0 {
                    failedBridge = true
                    if chosenLane == .bridge { chosenLane = .street }
                }
            }
        }
    }

    private func assistJump(_ player: inout Fighter, plan: RoadPlan) {
        guard player.grounded, player.velocityY == 0, player.canMove || player.visualPose == .attack else { return }
        let x = player.x - origin
        // Aim at the broad landing areas in RoadRooms. A manual jump still
        // wins, and missing a span leaves the street underneath intact.
        if chosenLane == .bridge && crossing == nil {
            if (2_100...2_310).contains(x) && player.y == 54 ||
               (2_620...2_755).contains(x) && player.y >= 108 { player.velocityY = 11 }
        }
        // In the High Road charter the captain is on the upper lane too.
        if plan.charter == .highRoad {
            if (22_655...22_740).contains(x) && player.y == 0 ||
               (22_920...23_020).contains(x) && player.y == 54 { player.velocityY = 11 }
        }
    }

    private func moveOnRoad(_ player: inout Fighter, sections: [WorldSection]) {
        let previous = player.y
        player.velocityY -= 0.75
        var next = previous + player.velocityY
        var floor = 0.0
        for section in sections {
            if let roof = section.ceiling, roof.contains(player.x), next > roof.y - 92 {
                next = roof.y - 92
                player.velocityY = min(0, player.velocityY)
            }
            // Catch a platform from above only, including a landing during a
            // strike. The lower route remains continuous under every span.
            if player.velocityY <= 0 {
                for surface in section.surfaces where surface.contains(player.x) && surface.y <= previous {
                    if chosenLane == .street && crossing == nil && surface.oneWay { continue }
                    floor = max(floor, surface.y)
                }
            }
        }
        if let exit, player.velocityY <= 0, exit.contains(player.x), exit.y <= previous {
            floor = max(floor, exit.y)
        }
        player.grounded = next <= floor
        player.y = max(floor, next)
        if player.grounded { player.velocityY = 0 }
    }

    private func ferry(at start: Double) -> Surface {
        Surface(startX: start, endX: start + Self.deckWidth, y: Self.deckHeight, oneWay: true)
    }

    private mutating func prepareDeck(plan: RoadPlan, player: Fighter, input: GameInput) {
        deck = nil
        guard !plan.practice, plan.projects.contains(.ferry) else { return }
        let x = player.x - origin
        let number = x < 6_000 ? 1 : 2
        guard number > resolvedPost, number == 1 ? crossing == nil : plan.hasSecondFerry else { return }
        let post = number == 1 ? Self.firstPost : Self.secondPost
        guard abs(x - post) < 900 else { return }
        deck = ferry(at: origin + post - 300)
        // Accept Left just after takeoff as well as simultaneous Left + Jump.
        // Merely backing up on the street never boards a ferry.
        guard !plan.simpleControls, abs(x - post) <= Self.postRadius, input.move < 0, player.velocityY >= 5,
              player.y < 65 else { return }
        trip = number
        resolvedPost = number
        boardingX = player.x
    }

    private mutating func sail(trip number: Int, deck current: Surface, player: inout Fighter,
                               enemies: inout [Fighter], abandon: Bool) {
        let speed = boardingX != nil ? 0 : Self.sailSpeed
        let next = ferry(at: current.startX + speed)
        deck = next
        if let approach = boardingX {
            // Guide the existing jump onto the moored vessel even if the
            // movement key was released as soon as the player took off.
            let landing = current.startX + 105
            player.x = max(landing, approach - 13)
            boardingX = player.x
        } else {
            player.x += speed
            for index in enemies.indices where isDeckEnemy(enemies[index].id) {
                enemies[index].x += speed
            }
            // A deliberate leap from the bow abandons the cargo. Walking or
            // holding a direction during a fight cannot eject the knight.
            if abandon && player.velocityY > 0 && player.x >= next.endX - 36 {
                leaveDeck(player: &player, enemies: &enemies)
                return
            }
        }
        player.x = min(next.endX - 25, max(next.startX + 25, player.x))
        player.velocityY -= 0.75
        player.y = max(next.y, player.y + player.velocityY)
        player.grounded = player.y == next.y
        if player.grounded {
            player.velocityY = 0
            if boardingX != nil {
                boardingX = nil
                player.facing = 1
                let ids = number == 1 ? [14] : [62, 63]
                for (offset, localID) in ids.enumerated() {
                    let x = next.startX + 335 + Double(offset) * 36
                    var enemy = Fighter(id: district * 128 + localID, x: x, tier: WorldGenerator.tier(atX: x),
                                        role: number == 1 ? .rusher : .skeleton)
                    enemy.y = next.y
                    enemies.append(enemy)
                }
            }
        }
        let destination = origin + (number == 1 ? Self.crossingExit : Self.secondExit)
        if player.x >= destination {
            lastDeck = number
            completedTrips += 1
            leaveDeck(player: &player, enemies: &enemies)
        }
    }

    private mutating func leaveDeck(player: inout Fighter, enemies: inout [Fighter]) {
        trip = nil
        deck = nil
        boardingX = nil
        enemies.removeAll { isDeckEnemy($0.id) }
        player.y = max(0, player.y)
        if player.y == 0 && player.velocityY <= 0 {
            player.velocityY = 0
            player.grounded = true
        } else {
            player.grounded = false
        }
        // Even if the crossing ends mid-jump, the old deck is no longer valid.
        safeX = player.x
        safeY = 0
    }

    /// Keep each enemy on its authored lane, including during a rush.
    func constrain(_ fighter: inout Fighter, sections: [WorldSection]) {
        if isDeckEnemy(fighter.id), let deck {
            fighter.x = min(deck.endX - 20, max(deck.startX + 20, fighter.x))
            fighter.y = deck.y
            return
        }
        guard fighter.y > 0 else { return }
        for section in sections {
            for surface in section.surfaces where surface.y == fighter.y && surface.contains(fighter.spawnX) {
                fighter.x = min(surface.endX - 12, max(surface.startX + 12, fighter.x))
                return
            }
        }
    }
}

private extension Surface {
    func contains(_ x: Double) -> Bool { startX <= x && x <= endX }
}
