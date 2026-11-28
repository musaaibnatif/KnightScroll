import KnightScrollCore
import SpriteKit
import UIKit

struct RunStatus: Equatable {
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

    func start(seed: UInt64, order: EncounterOrder) {
        session = GameSession(seed: seed, order: order, frames: art.frames)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let lowVitality = arguments.contains("-ui-test-duel")
        if !preparedTestDuel && (lowVitality || arguments.contains("-ui-test-combat")) {
            session.prepareForUITestDuel(lowVitality: lowVitality)
            preparedTestDuel = true
        }
        #endif
        previousStatus = nil
        hitStopTicks = 0
        defeatTicks = 0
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
            for event in session.events {
                show(event)
                onEvent?(event)
            }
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
        worldCamera.position = CGPoint(x: max(width / 2, x), y: 194)
        for layer in layers {
            layer.layout(centerX: worldCamera.position.x, width: width, bottom: worldCamera.position.y - 280)
        }
    }

    private func drawSession() {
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
                node = FighterNode(knight: fighter.id == session.player.id, elite: fighter.isElite)
                fighterNodes[fighter.id] = node
                actors.addChild(node.root)
            }
            let deathFrame: Int? = fighter.id == session.player.id && session.endReason != nil ? defeatTicks / 4 : nil
            node.draw(fighter, deathFrame: deathFrame, art: art)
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
            node.position = CGPoint(x: pickup.x, y: 32 + bob)
        }
    }

    private func show(_ event: GameEvent) {
        switch event {
        case .hit(let target, let x, let y, let damage, let critical):
            hitStopTicks = max(hitStopTicks, target == session.player.id || critical ? 4 : 2)
            let color: UInt32 = target == session.player.id ? 0xff9086 : (critical ? 0xffce73 : 0xfff1d5)
            showText(critical ? "CRIT \(damage)" : String(damage), x: x, y: y + 78, color: color)
        case .killed(_, let x, let y, let valor):
            showText("+\(valor) VALOR", x: x, y: y + 110, color: 0xffcf75)
        case .pickup(let kind, let x):
            let name: String = switch kind {
            case .speed: "SPEED UP"
            case .damage: "DAMAGE UP"
            case .shield: "SHIELD"
            }
            showText(name, x: x, y: 89, color: 0xcde5d5)
        case .healed(let amount, let x):
            showText("+\(amount) HP", x: x, y: 122, color: 0xadf4bc)
        case .cleave:
            showText("CLEAVE", x: session.player.x, y: session.player.y + 112, color: 0xffcf75)
        case .duelStarted, .duelKilled, .duelBypassed, .chestOpened, .speedPass:
            break
        }
    }

    private func showText(_ text: String, x: Double, y: Double, color: UInt32) {
        let node = SKNode()
        node.position = CGPoint(x: x, y: y)
        let shadow = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        shadow.text = text
        shadow.fontSize = 22
        shadow.fontColor = UIColor(hex: 0x090d13)
        shadow.position = CGPoint(x: 1, y: -2)
        node.addChild(shadow)
        let face = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        face.text = text
        face.fontSize = 22
        face.fontColor = UIColor(hex: color)
        face.zPosition = 1
        node.addChild(face)
        effects.addChild(node)

        let fade = SKAction.sequence([.wait(forDuration: 0.30), .fadeOut(withDuration: 0.45)])
        let float = SKAction.moveBy(x: 0, y: 31, duration: 0.75)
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
            return BuffDisplay(kind: kind, seconds: (remaining + 59) / 60)
        }
        let status = RunStatus(distanceMeters: Int(session.distance / GameSession.pointsPerMeter), score: session.score,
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
private final class GameArt {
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
    private let lock = SKLabelNode(fontNamed: "AvenirNext-DemiBold")

    init(art: GameArt) {
        closed = SKSpriteNode(texture: art.texture(named: "chest_closed"))
        open = SKSpriteNode(texture: art.texture(named: "chest_open"))
        for sprite in [closed, open] {
            sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
            sprite.position.y = -2
            root.addChild(sprite)
        }
        lock.text = "GUARDED"
        lock.fontSize = 13
        lock.fontColor = UIColor(hex: 0xf5cd85)
        lock.position.y = 47
        root.addChild(lock)
    }

    func draw(_ chest: MarchChest) {
        root.position = CGPoint(x: chest.x, y: 0)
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
    private let bar = SKSpriteNode(color: UIColor(hex: 0x212331), size: CGSize(width: 48, height: 4))
    private let health = SKSpriteNode(color: UIColor(hex: 0xf1c17d), size: CGSize(width: 46, height: 2))
    private let tell = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let knight: Bool
    init(knight: Bool, elite: Bool) {
        self.knight = knight
        health.color = elite ? UIColor(hex: 0xf1c17d) : UIColor(hex: 0xc2d5bd)
        fallback.fillColor = knight ? UIColor(hex: 0xc4c4d3) : UIColor(hex: 0xf0d8a6)
        fallback.strokeColor = .clear
        health.position.x = -23
        health.anchorPoint.x = 0
        tell.text = "!"
        tell.fontSize = 27
        tell.fontColor = UIColor(hex: 0xffd493)
        bar.addChild(health)
        for child in [fallback, sprite, bar, tell] { root.addChild(child) }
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
        tell.position.y = bar.position.y + 8
        bar.isHidden = knight || fighter.health == 0
        health.size.width = 46 * CGFloat(fighter.health) / CGFloat(fighter.maxHealth)
        tell.isHidden = knight || fighter.action != .windup
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
