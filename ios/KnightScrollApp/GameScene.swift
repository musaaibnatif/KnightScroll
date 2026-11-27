import KnightScrollCore
import SpriteKit
import UIKit

struct RunStatus: Equatable {
    let seed: UInt64
    let distanceMeters: Int
    let score: Int
    let health: Int
    let defeat: String?
    let firstEncounterCleared: Bool
}

@MainActor
final class GameScene: SKScene {
    var onUpdate: ((RunStatus) -> Void)?
    var onEncounterStarted: ((Int) -> Void)?
    var onEncounterCleared: ((Int) -> Void)?

    private let worldCamera = SKCameraNode()
    private let scenery = SKNode()
    private let ground = SKNode()
    private let actors = SKNode()
    private let art = GameArt()

    private var session = GameSession(seed: 0)
    private var clock = SimulationClock()
    private var seed: UInt64 = 0
    private var movement = 0
    private var jumpPressed = false
    private var attackPressed = false
    private var playing = false
    private var previousStatus: RunStatus?
    private var reportedEncounterStart = false
    private var reportedEncounterClear = false
    private var sectionNodes: [Int: SKNode] = [:]
    private var fighterNodes: [Int: FighterNode] = [:]
    private var layers: [ParallaxLayer] = []

    override func didMove(to view: SKView) {
        guard camera == nil else { return }
        backgroundColor = UIColor(red: 0.03, green: 0.07, blue: 0.12, alpha: 1)
        view.ignoresSiblingOrder = true
        camera = worldCamera
        addChild(worldCamera)
        addChild(scenery)
        addChild(ground)
        addChild(actors)
        actors.zPosition = 5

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

    func start(seed: UInt64, opening: OpeningDifficulty) {
        self.seed = seed
        session = GameSession(seed: seed, opening: opening)
        previousStatus = nil
        reportedEncounterStart = false
        reportedEncounterClear = false
        sectionNodes.removeAll()
        fighterNodes.removeAll()
        ground.removeAllChildren()
        actors.removeAllChildren()
        setPaused(false)
        frameCamera(reset: true)
        drawSession()
        publishStatus()
    }

    func setPaused(_ paused: Bool) {
        playing = !paused
        movement = 0
        jumpPressed = false
        attackPressed = false
        clock.reset()
    }

    func setMovement(_ direction: Int) {
        movement = min(1, max(-1, direction))
    }

    func jump() { if playing { jumpPressed = true } }
    func attack() { if playing { attackPressed = true } }

    override func update(_ currentTime: TimeInterval) {
        guard playing else { return }
        let steps = clock.steps(at: currentTime)
        guard steps > 0 else { return }
        for _ in 0..<steps {
            session.step(GameInput(move: Double(movement), jump: jumpPressed, attack: attackPressed))
            jumpPressed = false
            attackPressed = false
            if session.endReason != nil {
                setPaused(true)
                break
            }
        }
        frameCamera()
        drawSession()
        publishStatus()
    }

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
                node = FighterNode(knight: fighter.id == session.player.id, boss: fighter.isBoss)
                fighterNodes[fighter.id] = node
                actors.addChild(node.root)
            }
            node.draw(fighter, tick: session.tick, art: art)
        }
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
        if section.index == 0 {
            let marker = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            marker.text = "↑  BATTLEMENTS"
            marker.fontSize = 15
            marker.fontColor = UIColor(hex: 0xe2bc80)
            marker.position = CGPoint(x: 385, y: 73)
            node.addChild(marker)
        }
        return node
    }

    private func publishStatus() {
        if session.firstEncounterStarted, !reportedEncounterStart {
            reportedEncounterStart = true
            onEncounterStarted?(0)
        }
        if session.firstEncounterCompleted, !reportedEncounterClear {
            reportedEncounterClear = true
            onEncounterCleared?(0)
        }

        let defeat: String? = switch session.endReason {
        case .defeated: "A skeleton’s strike ended your run."
        case .fell: "You fell into a gap."
        case nil: nil
        }
        let status = RunStatus(seed: seed, distanceMeters: Int(session.distance / 20), score: session.score,
                               health: session.player.health, defeat: defeat,
                               firstEncounterCleared: session.firstEncounterCompleted)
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
    private var textures: [String: SKTexture] = [:]

    init() {
        let directory = Bundle.main.resourceURL?.appendingPathComponent("GameAssets", isDirectory: true)
        guard let directory, let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "png" {
            guard let image = UIImage(contentsOfFile: file.path) else { continue }
            let texture = SKTexture(image: image)
            texture.filteringMode = .nearest
            textures[file.deletingPathExtension().lastPathComponent] = texture
        }
        SKTexture.preload(Array(textures.values)) {}
    }

    func texture(named name: String) -> SKTexture? { textures[name] }

    func fighter(knight: Bool, action: FighterAction, age: Int, tick: Int) -> SKTexture? {
        let pose: String
        let frame: Int
        switch action {
        case .idle: (pose, frame) = ("idle", tick / 10 % 4)
        case .run: (pose, frame) = ("run", tick / 4 % 6)
        case .jump: (pose, frame) = ("jump", min(age / 7, 1))
        case .windup: (pose, frame) = ("windup", min(age / 5, 2))
        case .strike: (pose, frame) = ("strike", min(age / 2, 2))
        case .recover: (pose, frame) = ("recover", min(age / 5, 2))
        case .hit: (pose, frame) = ("hit", min(age / 4, 1))
        case .dead: (pose, frame) = ("dead", min(age / 4, 3))
        }
        return texture(named: "\(knight ? "knight" : "skeleton")_\(pose)_\(frame)")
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
    private let boss: Bool

    init(knight: Bool, boss: Bool) {
        self.knight = knight
        self.boss = boss
        let scale: CGFloat = boss ? 1.8 : 1.6
        sprite.size = CGSize(width: 144 * scale, height: 96 * scale)
        sprite.anchorPoint = CGPoint(x: 0.5, y: 10.0 / 96)
        health.color = boss ? UIColor(hex: 0xf1c17d) : UIColor(hex: 0xc2d5bd)
        fallback.fillColor = knight ? UIColor(hex: 0xc4c4d3) : UIColor(hex: 0xf0d8a6)
        fallback.strokeColor = .clear
        bar.position = CGPoint(x: 0, y: boss ? 83 : 72)
        health.position.x = -23
        health.anchorPoint.x = 0
        tell.text = "!"
        tell.fontSize = 27
        tell.fontColor = UIColor(hex: 0xffd493)
        tell.position.y = boss ? 90 : 79
        bar.addChild(health)
        for child in [fallback, sprite, bar, tell] { root.addChild(child) }
    }

    func draw(_ fighter: Fighter, tick: Int, art: GameArt) {
        root.position = CGPoint(x: fighter.x, y: fighter.y)
        root.zPosition = knight ? 3 : 2
        sprite.texture = art.fighter(knight: knight, action: fighter.action, age: fighter.actionTicks, tick: tick)
        sprite.xScale = CGFloat(fighter.facing)
        sprite.isHidden = sprite.texture == nil
        fallback.isHidden = !sprite.isHidden
        fallback.alpha = fighter.health == 0 ? 0.35 : 1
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
