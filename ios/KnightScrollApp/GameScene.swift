import KnightScrollCore
import SpriteKit
import UIKit

struct RunStatus: Equatable {
    let fire: FireOffer?
    let practiceComplete: Bool
    let route: String
    let detail: String
    let distanceMeters: Int
    let score: Int
    let health: Int
    let defeat: String?
    let buffs: [BuffDisplay]
    let strikeHint: Bool
    let cooldownReady: Bool
    let kills: Int
}

@MainActor
final class GameScene: SKScene {
    var onUpdate: ((RunStatus) -> Void)?
    var onEvent: ((GameEvent) -> Void)?
    var onProgress: (([KingdomEvent]) -> Void)?

    private let landmarks = RoadScenery()
    private let wardrobe = KnightEffects()
    private var outfit = Outfit()
    private var rank = 0
    var showEffects = true
    var charterWon: Bool { session.journey.charterWon }

    func dress(_ kingdom: Kingdom) {
        outfit = kingdom.equipped
        rank = kingdom.moonsteelRank
    }

    func announce(_ text: String) {
        showText(text, x: max(worldCamera.position.x - 85, session.player.x),
                 y: session.player.y + 169, color: 0xffdf92, size: 18)
    }

    private let worldCamera = SKCameraNode()
    private let scenery = SKNode()
    private let ground = SKNode()
    private let objects = SKNode()
    private let actors = SKNode()
    private let effects = SKNode()
    private let art = GameArt()

    private lazy var session = GameSession(seed: 0, frames: art.frames)
    private var clock = SimulationClock()
    private var movement = 0
    private var jumpPressed = false
    private var strikeHeld = false
    private var strikePressed = false
    private var hitStopTicks = 0
    #if DEBUG
    private var preparedTestDuel = false
    #endif
    private var playing = false
    private var defeatTicks = 0
    private var previousStatus: RunStatus?
    private var sectionNodes: [Int: SKNode] = [:]
    private var fighterNodes: [Int: FighterNode] = [:]
    private var chestNodes: [Int: ChestNode] = [:]
    private var pickupNodes: [Int: SKNode] = [:]
    private var layers: [ParallaxLayer] = []

    override func didMove(to view: SKView) {
        guard camera == nil else { return }
        backgroundColor = UIColor(red: 0.03, green: 0.07, blue: 0.12, alpha: 1)
        view.ignoresSiblingOrder = true
        camera = worldCamera
        addChild(worldCamera)
        addChild(scenery)
        addChild(ground)
        addChild(landmarks.node)
        addChild(objects)
        addChild(actors)
        addChild(effects)
        objects.zPosition = 3
        actors.zPosition = 5
        effects.zPosition = 15

        for (name, pace, depth) in [
            ("sky", 0.0, -20.0), ("parallax_far", 0.16, -19.0),
            ("parallax_mid", 0.34, -18.0), ("parallax_near", 0.61, -17.0)
        ] {
            if let texture = art.texture(named: name) {
                let layer = ParallaxLayer(texture: texture, pace: pace, depth: depth)
                layers.append(layer)
                scenery.addChild(layer.node)
            }
        }
        frameCamera(reset: true)
        drawSession()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        frameCamera(reset: true)
    }

    var hasRevived: Bool { session.hasRevived }

    @discardableResult
    func start(seed: UInt64, order: EncounterOrder, withShield: Bool = false, plan: RoadPlan? = nil) -> Bool {
        session = GameSession(seed: seed, order: order, frames: art.frames, plan: plan)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-ui-test-supplies") { session.prepareForUITestSupplies() }
        if arguments.contains("-ui-test-watchfire") && !preparedTestDuel {
            session.prepareForUITestWatchfire()
            preparedTestDuel = true
        }
        let lowVitality = arguments.contains("-ui-test-duel")
        if !preparedTestDuel && (lowVitality || arguments.contains("-ui-test-combat")) {
            session.prepareForUITestDuel(lowVitality: lowVitality)
            preparedTestDuel = true
        }
        #endif
        let grantedShield = withShield && session.equipStartingShield()
        previousStatus = nil
        hitStopTicks = 0
        defeatTicks = 0
        landmarks.reset()
        wardrobe.reset()
        sectionNodes.removeAll()
        fighterNodes.removeAll()
        chestNodes.removeAll()
        pickupNodes.removeAll()
        ground.removeAllChildren()
        objects.removeAllChildren()
        actors.removeAllChildren()
        effects.removeAllChildren()
        setPaused(false)
        frameCamera(reset: true)
        drawSession()
        publishStatus()
        return grantedShield
    }

    func resolveFire(_ technique: Technique?, replacing: Technique?, heal: Bool, shield: Bool) -> Bool {
        guard session.chooseFire(technique, replacing: replacing, heal: heal, shield: shield) else { return false }
        for event in session.events { show(event) }
        previousStatus = nil
        return true
    }

    func revive() -> Bool {
        guard session.revive() else { return false }
        defeatTicks = 0
        hitStopTicks = 0
        effects.removeAllChildren()
        setPaused(false)
        drawSession()
        publishStatus()
        return true
    }

    func setPaused(_ paused: Bool) {
        playing = !paused
        movement = 0
        jumpPressed = false
        strikeHeld = false
        strikePressed = false
        effects.isPaused = paused
        clock.reset()
    }

    func setMovement(_ direction: Int) {
        movement = min(1, max(-1, direction))
    }

    func jump() { if playing { jumpPressed = true } }
    func setStrike(_ held: Bool) {
        if playing && held && !strikeHeld { strikePressed = true }
        strikeHeld = playing && held
    }

    override func update(_ currentTime: TimeInterval) {
        guard playing else { return }
        let steps = clock.steps(at: currentTime)
        guard steps > 0 else { return }
        for _ in 0..<steps {
            if session.fire != nil || session.journey.practiceComplete { break }
            if session.endReason != nil {
                defeatTicks += 1
                if defeatTicks >= Self.defeatDuration {
                    setPaused(true)
                    break
                }
                continue
            }
            if hitStopTicks > 0 {
                hitStopTicks -= 1
                continue
            }
            session.step(GameInput(move: Double(movement), jump: jumpPressed, attack: strikeHeld || strikePressed))
            strikePressed = false
            jumpPressed = false
            var rewards: [KingdomEvent] = []
            for event in session.events {
                if case .progress(let reward) = event { rewards.append(reward) }
                show(event)
                onEvent?(event)
            }
            if !rewards.isEmpty { onProgress?(rewards) }
        }
        frameCamera()
        drawSession()
        publishStatus()
    }

    private static let defeatDuration = 36

    private func frameCamera(reset: Bool = false) {
        guard size.height > 0 else { return }
        let scale = 560 / size.height
        let width = size.width * scale
        let playerX = CGFloat(session.player.x)
        worldCamera.setScale(scale)

        var x = worldCamera.position.x
        if reset { x = playerX + width * 0.15 }
        // Keep the camera steady during small retreats and leave room to read incoming threats.
        x = min(max(x, playerX + width * 0.06), playerX + width * 0.22)
        let targetY: CGFloat = session.plan == nil ? 194 : (session.road.onFerry ? 108 : 149)
        let centerY = reset || UIAccessibility.isReduceMotionEnabled ? targetY :
            worldCamera.position.y + (targetY - worldCamera.position.y) * 0.14
        worldCamera.position = CGPoint(x: max(width / 2, x), y: centerY)
        for layer in layers {
            layer.layout(centerX: worldCamera.position.x, width: width, bottom: worldCamera.position.y - 280)
        }
    }

    private func drawSession() {
        landmarks.draw(session, art: art)
        let sections = Set(session.sections.map(\.index))
        for index in Array(sectionNodes.keys) where !sections.contains(index) {
            sectionNodes.removeValue(forKey: index)?.removeFromParent()
        }
        for section in session.sections where sectionNodes[section.index] == nil {
            let node = makeSection(section)
            sectionNodes[section.index] = node
            ground.addChild(node)
        }

        let fighters = [session.player] + session.enemies
        let ids = Set(fighters.map(\.id))
        for id in Array(fighterNodes.keys) where !ids.contains(id) {
            fighterNodes.removeValue(forKey: id)?.root.removeFromParent()
        }
        for fighter in fighters {
            let node: FighterNode
            if let existing = fighterNodes[fighter.id] {
                node = existing
            } else {
                node = FighterNode(knight: fighter.id == session.player.id, elite: fighter.isElite, tier: fighter.tier)
                fighterNodes[fighter.id] = node
                actors.addChild(node.root)
            }
            let deathFrame: Int? = fighter.id == session.player.id && session.endReason != nil ? defeatTicks / 4 : nil
            node.draw(fighter, deathFrame: deathFrame, art: art)
            let distant = session.road.onFerry && fighter.id != session.player.id && !session.road.isDeckEnemy(fighter.id)
            node.root.alpha = distant ? 0.18 : 1
            if fighter.id == session.player.id {
                wardrobe.draw(parent: node.root, fighter: fighter, tick: session.tick,
                              outfit: showEffects ? outfit : Outfit(), rank: rank, art: art)
            }
        }
        drawItems()
    }

    private func drawItems() {
        let chests = Set(session.chests.map(\.id))
        for id in Array(chestNodes.keys) where !chests.contains(id) {
            chestNodes.removeValue(forKey: id)?.root.removeFromParent()
        }
        for chest in session.chests {
            let node: ChestNode
            if let existing = chestNodes[chest.id] {
                node = existing
            } else {
                node = ChestNode(art: art)
                chestNodes[chest.id] = node
                objects.addChild(node.root)
            }
            node.draw(chest)
        }

        let pickups = Set(session.pickups.map(\.id))
        for id in Array(pickupNodes.keys) where !pickups.contains(id) {
            pickupNodes.removeValue(forKey: id)?.removeFromParent()
        }
        let bob = UIAccessibility.isReduceMotionEnabled ? 0 : sin(Double(session.tick) / 15) * 6
        for pickup in session.pickups {
            let node: SKNode
            if let existing = pickupNodes[pickup.id] {
                node = existing
            } else {
                let sprite = SKSpriteNode(texture: art.texture(named: "pickup_\(pickup.kind.rawValue)"))
                pickupNodes[pickup.id] = sprite
                objects.addChild(sprite)
                node = sprite
            }
            node.position = CGPoint(x: pickup.x, y: pickup.y + 32 + bob)
        }
    }

    private func show(_ event: GameEvent) {
        switch event {
        case .hit(let target, let x, let y, let damage, let critical):
            let playerHit = target == session.player.id
            hitStopTicks = max(hitStopTicks, playerHit || critical ? 4 : 2)
            let color: UInt32 = playerHit ? 0xff5050 : (critical ? 0xff8c1e : 0xffe650)
            showText(critical ? "\(damage)!" : String(damage), x: x, y: y + 78, color: color,
                     size: playerHit || critical ? 28 : 20)
        case .killed(_, let x, let y, let valor):
            if session.plan?.practice != true { showText("+\(valor) VALOR", x: x, y: y + 110, color: 0xdcae58) }
            wardrobe.finished(at: session.tick)
        case .pickup(let kind, let x):
            let (name, color): (String, UInt32) = switch kind {
            case .speed: ("SPEED UP", 0x5adcf0)
            case .damage: ("DAMAGE UP", 0xff8250)
            case .shield: ("SHIELD", 0x96c8ff)
            }
            showText(name, x: x, y: session.player.y + 89, color: color)
        case .healed(let amount, let x):
            showText("+\(amount)", x: x, y: session.player.y + 122, color: 0x82c387)
        case .cleave:
            showText("CLEAVE", x: session.player.x, y: session.player.y + 112, color: 0xffdc82)
        case .duelStarted, .duelKilled, .duelBypassed, .chestOpened, .speedPass:
            break
        case .progress: break
        case .announcement(let message): announce(message)
        case .battle(let cue, let id):
            if cue == .airJump && id == session.player.id { return }
            if cue == .guardBreak { wardrobe.contact(at: session.tick) }
            let message: String = switch cue {
            case .guardBreak: "GUARD BREAK"
            case .counter: "COUNTER"
            case .rebound: "FALCON"
            case .block: "OATH"
            case .cleaveHeal: "REAPER"
            case .airJump: "JUMP READY"
            case .braced: "STRIKE FROM ABOVE"
            }
            showText(message, x: session.player.x, y: session.player.y + 146, color: 0x9fe9ff, size: 16)
        }
    }

    private func showText(_ text: String, x: Double, y: Double, color: UInt32, size: CGFloat = 20) {
        let node = outlinedLabel(text, size: size, color: color)
        node.position = CGPoint(x: x, y: y)
        effects.addChild(node)

        let fade = SKAction.sequence([.wait(forDuration: 25.0 / 60), .fadeOut(withDuration: 25.0 / 60)])
        let rise = SKAction.moveBy(x: 0, y: 32, duration: 28.0 / 60)
        rise.timingMode = .easeOut
        let settle = SKAction.moveBy(x: 0, y: -18, duration: 22.0 / 60)
        settle.timingMode = .easeIn
        let float = SKAction.sequence([rise, settle])
        let show = UIAccessibility.isReduceMotionEnabled ? fade : SKAction.group([fade, float])
        node.run(.sequence([show, .removeFromParent()]))
    }

    private func makeSection(_ section: WorldSection) -> SKNode {
        let node = SKNode()
        for surface in section.surfaces {
            let width = CGFloat(surface.endX - surface.startX)
            let depth: CGFloat = surface.oneWay ? 19 : 101
            let stone = SKShapeNode(rect: CGRect(x: 0, y: -depth, width: width, height: depth))
            stone.position = CGPoint(x: surface.startX, y: surface.y)
            stone.fillColor = surface.oneWay ? UIColor(hex: 0x363846) : UIColor(hex: 0x181b28)
            stone.strokeColor = .clear
            node.addChild(stone)

            let lip = SKShapeNode(rect: CGRect(x: 0, y: -4, width: width, height: 4))
            lip.fillColor = surface.oneWay ? UIColor(hex: 0xa18562) : UIColor(hex: 0x596468)
            lip.strokeColor = .clear
            lip.zPosition = 1
            stone.addChild(lip)

            let mortar = CGMutablePath()
            let spacing: CGFloat = surface.oneWay ? 48 : 86
            let row: CGFloat = surface.oneWay ? -10 : -20
            mortar.move(to: CGPoint(x: 0, y: row))
            mortar.addLine(to: CGPoint(x: width, y: row))
            for x in stride(from: spacing, to: width, by: spacing) {
                mortar.move(to: CGPoint(x: x, y: -5))
                mortar.addLine(to: CGPoint(x: x, y: row))
                if !surface.oneWay {
                    mortar.move(to: CGPoint(x: x - 32, y: row))
                    mortar.addLine(to: CGPoint(x: x - 32, y: row - 13))
                }
            }
            let stonework = SKShapeNode(path: mortar)
            stonework.strokeColor = UIColor(hex: 0x565468).withAlphaComponent(0.5)
            stonework.lineWidth = 2
            stonework.zPosition = 1
            stone.addChild(stonework)
        }
        return node
    }

    private func publishStatus() {
        let defeat = defeatTicks >= Self.defeatDuration
            ? (session.defeatedByElite ? "An elite skeleton ended your march." : "A skeleton ended your march.")
            : nil
        let buffs = PickupKind.allCases.compactMap { kind -> BuffDisplay? in
            guard let remaining = session.buffTicks[kind], remaining > 0 else { return nil }
            return BuffDisplay(kind: kind, remainingTicks: remaining)
        }
        let status = RunStatus(fire: session.fire, practiceComplete: session.journey.practiceComplete,
                               route: session.routeTitle, detail: session.routeDetail,
                               distanceMeters: Int(session.distance / GameSession.pointsPerMeter), score: session.score,
                               health: session.player.health, defeat: defeat, buffs: buffs,
                               strikeHint: session.strikeHint, cooldownReady: session.player.cooldownTicks == 0 && [.idle, .run, .jump].contains(session.player.action),
                               kills: session.kills)
        if status != previousStatus {
            previousStatus = status
            onUpdate?(status)
        }
    }
}

@MainActor
private final class ParallaxLayer {
    let node = SKNode()
    private let tiles: [SKSpriteNode]
    private let pace: CGFloat

    init(texture: SKTexture, pace: CGFloat, depth: CGFloat) {
        self.pace = pace
        tiles = (0..<2).map { _ in SKSpriteNode(texture: texture) }
        node.zPosition = depth
        for tile in tiles {
            tile.anchorPoint = .zero
            node.addChild(tile)
        }
    }

    func layout(centerX: CGFloat, width: CGFloat, bottom: CGFloat) {
        let tileWidth = max(1_536, width)
        let offset = (centerX * pace).truncatingRemainder(dividingBy: tileWidth)
        let left = centerX - width / 2 - offset
        for (index, tile) in tiles.enumerated() {
            tile.size = CGSize(width: tileWidth, height: 576)
            tile.position = CGPoint(x: left + CGFloat(index) * tileWidth, y: bottom)
        }
    }
}

@MainActor
final class GameArt {
    let frames: ActorFrames
    private var textures: [String: SKTexture] = [:]

    init() {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("GameAssets", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            frames = .fallback
            return
        }
        let manifestURL = directory.appendingPathComponent("ActorFrames.json")
        let manifest = try? Data(contentsOf: manifestURL)
        frames = manifest.flatMap { try? ActorFrames(data: $0) } ?? .fallback
        for file in files where file.pathExtension == "png" {
            guard let image = UIImage(contentsOfFile: file.path) else { continue }
            let texture = SKTexture(image: image)
            texture.filteringMode = .nearest
            textures[file.deletingPathExtension().lastPathComponent] = texture
        }
        SKTexture.preload(Array(textures.values)) {}
    }

    func texture(named name: String) -> SKTexture? { textures[name] }

    func fighter(for placement: ActorPlacement, deathFrame: Int?) -> SKTexture? {
        let frame = frames.frame(actor: placement.actor, pose: deathFrame == nil ? placement.pose : .death,
                                 index: deathFrame ?? placement.index)
        let name = String(frame.texture.dropLast(".png".count))
        return texture(named: name)
    }
}

@MainActor
private final class ChestNode {
    let root = SKNode()
    private let closed: SKSpriteNode
    private let open: SKSpriteNode
    private let lock = outlinedLabel("GUARDED", size: 13, color: 0xffdc82)

    init(art: GameArt) {
        closed = SKSpriteNode(texture: art.texture(named: "chest_closed"))
        open = SKSpriteNode(texture: art.texture(named: "chest_open"))
        for sprite in [closed, open] {
            sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
            sprite.position.y = -2
            root.addChild(sprite)
        }
        lock.position.y = 47
        root.addChild(lock)
    }

    func draw(_ chest: MarchChest) {
        root.position = CGPoint(x: chest.x, y: chest.y)
        closed.isHidden = chest.isOpen
        open.isHidden = !chest.isOpen
        lock.isHidden = !chest.isLocked || chest.isOpen
    }
}

@MainActor
private final class FighterNode {
    let root = SKNode()
    private let sprite = SKSpriteNode()
    private let fallback = SKShapeNode(rect: CGRect(x: -14, y: 0, width: 28, height: 47), cornerRadius: 5)
    private let bar = SKSpriteNode(color: .black, size: .zero)
    private let health = SKSpriteNode(color: .clear, size: .zero)
    private let cooldownTrack = SKSpriteNode(color: .clear, size: .zero)
    private let cooldownFill = SKSpriteNode(color: .clear, size: .zero)
    private let tell = outlinedLabel("!", size: 24, color: 0xffdc82)
    private let eliteLabel = outlinedLabel("ELITE", size: 13, color: 0xffc850)
    private var stance: SKNode?
    private var previousStance = ""
    private let tierPips = SKNode()
    private let knight: Bool
    private let barWidth: CGFloat
    private let cooldownWidth: CGFloat

    init(knight: Bool, elite: Bool, tier: Int) {
        self.knight = knight
        barWidth = elite ? 80 : 56
        cooldownWidth = knight ? 46 : barWidth
        let colors: [UInt32] = [0x78aaff, 0x78ffa0, 0xffd25a, 0xff8246, 0x820a12]
        let shownPips = min(max(tier, 0), colors.count)
        let tierColor = shownPips > 0 ? colors[shownPips - 1] : 0xffc850

        bar.size = CGSize(width: barWidth + 2, height: 6)
        let healthWell = SKSpriteNode(color: UIColor(hex: 0x320f0f), size: CGSize(width: barWidth, height: 4))
        healthWell.zPosition = 1
        bar.addChild(healthWell)
        health.color = UIColor(hex: elite ? tierColor : 0x50dc64)
        health.size = CGSize(width: barWidth, height: 4)
        health.position.x = -barWidth / 2
        health.anchorPoint.x = 0
        health.zPosition = 2
        bar.addChild(health)

        let trackColor: UInt32 = knight ? 0x464650 : 0x372d3c
        cooldownTrack.color = UIColor(hex: trackColor)
        cooldownTrack.size = CGSize(width: cooldownWidth, height: 2)
        cooldownFill.color = UIColor(hex: knight ? 0xb4d2ff : 0xc864c8)
        cooldownFill.size = cooldownTrack.size
        cooldownFill.position.x = -cooldownWidth / 2
        cooldownFill.anchorPoint.x = 0
        cooldownFill.zPosition = 1
        cooldownTrack.addChild(cooldownFill)

        if !knight && !elite {
            for index in 0..<shownPips {
                let pip = SKShapeNode(circleOfRadius: 4)
                pip.fillColor = UIColor(hex: tierColor)
                pip.strokeColor = .black
                pip.lineWidth = 2
                pip.position.x = (CGFloat(index) - CGFloat(shownPips - 1) / 2) * 10
                tierPips.addChild(pip)
            }
        }
        eliteLabel.isHidden = !elite
        fallback.fillColor = knight ? UIColor(hex: 0xc4c4d3) : UIColor(hex: 0xf0d8a6)
        fallback.strokeColor = .clear
        fallback.zPosition = 0
        sprite.zPosition = 0
        for child in [bar, cooldownTrack, tierPips, tell, eliteLabel] { child.zPosition = 3 }
        for child in [fallback, sprite, bar, cooldownTrack, tierPips, tell, eliteLabel] { root.addChild(child) }
    }

    func draw(_ fighter: Fighter, deathFrame: Int?, art: GameArt) {
        let placement = fighter.placement
        let width = Double(art.frames.width)
        let height = Double(art.frames.height)
        root.position = CGPoint(x: placement.x, y: placement.y)
        root.zPosition = knight ? 3 : 2
        sprite.texture = art.fighter(for: placement, deathFrame: deathFrame)
        sprite.anchorPoint = CGPoint(x: Double(art.frames.anchorX) / width,
                                     y: Double(art.frames.height - art.frames.anchorY) / height)
        sprite.size = CGSize(width: width * placement.scale, height: height * placement.scale)
        sprite.xScale = CGFloat(placement.facing)
        sprite.isHidden = sprite.texture == nil
        fallback.isHidden = !sprite.isHidden
        fallback.alpha = fighter.health == 0 ? 0.35 : 1
        bar.position.y = 40 * CGFloat(placement.scale) + 5
        cooldownTrack.position.y = bar.position.y + 8
        tierPips.position.y = bar.position.y + 15
        eliteLabel.position.y = bar.position.y + 14
        tell.position.y = bar.position.y + (fighter.isElite ? 29 : 21)
        bar.isHidden = knight || fighter.health == 0
        health.size.width = barWidth * CGFloat(fighter.health) / CGFloat(fighter.maxHealth)
        cooldownTrack.isHidden = fighter.health == 0 || fighter.cooldownTicks == 0
        cooldownFill.size.width = cooldownWidth * CGFloat(fighter.cooldownTicks) / CGFloat(fighter.cooldownMax)
        tierPips.isHidden = fighter.health == 0
        eliteLabel.isHidden = !fighter.isElite || fighter.health == 0 || fighter.role == .captain
        tell.isHidden = knight || fighter.action != .windup
        if !knight, fighter.role != .skeleton {
            let cue = fighter.health == 0 ? "" : fighter.vulnerable ? "COUNTER" :
                      fighter.rushing ? "RUSH!" : fighter.braced ? "GUARD" :
                      fighter.role == .captain ? "CAPTAIN" : fighter.role == .rusher ? "RUSHER" : "SENTRY"
            if cue != previousStance {
                stance?.removeFromParent()
                previousStance = cue
                if !cue.isEmpty {
                    let color: UInt32 = fighter.rushing ? 0xff784b : fighter.vulnerable ? 0xa8efb0 : 0xffdc82
                    let label = outlinedLabel(cue, size: 13, color: color)
                    label.position.y = bar.position.y + 19
                    label.zPosition = 3
                    root.addChild(label)
                    stance = label
                }
            }
            tell.position.y = bar.position.y + 35
            tierPips.isHidden = true
        }
    }
}

@MainActor
func outlinedLabel(_ text: String, size: CGFloat, color: UInt32) -> SKNode {
    let node = SKNode()
    for offset in [CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: -1),
                   CGPoint(x: 0, y: 1), .zero] {
        let label = SKLabelNode(fontNamed: MarchStyle.fontName)
        label.text = text
        label.fontSize = size
        label.position = offset
        label.fontColor = offset == .zero ? UIColor(hex: color) : .black
        label.zPosition = offset == .zero ? 1 : 0
        node.addChild(label)
    }
    return node
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
