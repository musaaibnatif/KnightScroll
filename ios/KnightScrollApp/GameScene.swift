import KnightScrollCore
import SpriteKit
import UIKit
import AVFAudio
import os

/// Opt in from the Profile scheme. Signposts contain no player or save data.
private let roadLog: OSLog = ProcessInfo.processInfo.arguments.contains("-profile-road")
    ? OSLog(subsystem: "com.knightscroll.game", category: .pointsOfInterest) : .disabled

struct RunStatus: Equatable {
    let fire: FireOffer?
    let practiceComplete: Bool
    let route: String
    let detail: String
    let distanceMeters: Int
    let score: Int
    let stars: Int?
    let cue: RunnerLesson?
    let firstFork: Bool
    let fires: Int
    let health: Int
    let defeat: String?
    let buffs: [BuffDisplay]
    let strikeHint: Bool
    let cooldownReady: Bool
    let kills: Int
    let demo: RunnerLesson?
    let lessonComplete: Bool
    let crossings: [Crossing]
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
    var bannerRoute: Crossing? { session.bannerRoute }
    var wonBanner: Banner? {
        guard charterWon, let plan = session.plan, let charter = plan.charter else { return nil }
        return Banner(district: plan.district, charter: charter)
    }

    func dress(_ kingdom: Kingdom) {
        outfit = kingdom.equipped
        rank = kingdom.moonsteelRank
    }

    // One short, world-anchored signal for progress. Its meaning survives muted audio.
    func showReward(_ asset: String) {
        guard let texture = art.texture(named: asset) else { return }
        effects.childNode(withName: "reward")?.removeFromParent()
        let sprite = SKSpriteNode(texture: texture)
        sprite.name = "reward"
        sprite.position = CGPoint(x: session.player.x + 64, y: session.player.y + 160)
        if asset == "arc03" { sprite.setScale(0.8) }
        effects.addChild(sprite)
        sprite.run(.sequence([.wait(forDuration: 0.54), .fadeOut(withDuration: 0.22), .removeFromParent()]))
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
    private var cameraTrack = RoadCamera()
    private var interpolate: Bool { view?.preferredFramesPerSecond == 120 }
    private var samplingMotion = false
    private var movement = 0
    private var jumpPressed = false
    private var strikeHeld = false
    private var strikeBuffer = 0
    private let feedback = MarchFeedback()
    var soundEnabled = true {
        didSet { feedback.sound = soundEnabled }
    }
    var hapticsEnabled = true {
        didSet { feedback.haptics = hapticsEnabled }
    }
    private var hitStopTicks = 0
    #if DEBUG
    private var preparedTestDuel = false
    // Stop only the screenshot fixtures at a real sim state. A slow
    // accessibility query must not let the knight die during inspection.
    private var inspectAfterTick: Int?
    private var holdFixture = false
    private var starFixture = false
    private(set) var didRepeatSwing = false
    var onRepeatSwing: (() -> Void)?
    #endif
    private var playing = false
    private var simple: Bool { session.plan?.simpleControls == true }
    private var guidance = RunnerGuidance()
    private var practiceFocus = PracticeFocus()
    private var demo: RunnerLesson? { guidance.demo }

    var crossingPost: CGPoint {
        guard view != nil else { return .zero }
        let local = session.player.x.truncatingRemainder(dividingBy: RoadState.districtWidth)
        let post = local >= RoadState.secondPost ? RoadState.secondPost : RoadState.firstPost
        return convertPoint(toView: CGPoint(x: session.player.x - local + post, y: 0))
    }

    func cross(_ choice: Crossing) {
        guard playing, session.selectCrossing(choice) else { return }
        resetInput()
        clock.reset()
        samplingMotion = false
        drawSession()
        publishStatus()
    }

    private func resetInput() {
        movement = 0
        jumpPressed = false
        strikeHeld = false
        strikeBuffer = 0
    }

    private var defeatTicks = 0
    private var previousStatus: RunStatus?
    private var sectionNodes: [Int: SKNode] = [:]
    private var fighterNodes: [Int: FighterNode] = [:]
    private var chestNodes: [Int: ChestNode] = [:]
    private var pickupNodes: [Int: SKNode] = [:]
    private var layers: [ParallaxLayer] = []
    private var starNodes: [Int: SKSpriteNode] = [:]
    private let actionCue = SKSpriteNode()
    private var displayedCue: RunnerCue?
    private var personalBest = 0
    private var recordMarker: SKNode?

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
    func start(seed: UInt64, order: EncounterOrder, withShield: Bool = false, plan: RoadPlan? = nil,
               previousBest: Int = 0) -> Bool {
        os_signpost(.begin, log: roadLog, name: "Prepare march")
        defer { os_signpost(.end, log: roadLog, name: "Prepare march") }
        session = GameSession(seed: seed, order: order, frames: art.frames, plan: plan)
        guidance = RunnerGuidance()
        practiceFocus = PracticeFocus()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        inspectAfterTick = arguments.contains("-ui-test-bestiary") && plan?.practice == true ? 60 : nil
        didRepeatSwing = false
        holdFixture = arguments.contains("-ui-test-hold") && arguments.contains("-ui-test-watchfire") && !preparedTestDuel
        starFixture = arguments.contains("-ui-test-stars")
        if starFixture { session.prepareForUITestStars() }
        if arguments.contains("-ui-test-crossing") { session.prepareForUITestCrossing() }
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
        starNodes.removeAll(keepingCapacity: true)
        actionCue.removeFromParent()
        personalBest = simple && plan?.practice == false ? previousBest : 0
        recordMarker = nil
        ground.removeAllChildren()
        objects.removeAllChildren()
        actors.removeAllChildren()
        effects.removeAllChildren()
        setPaused(false)
        // On the first Play the host attaches this scene after the title
        // changes. didMove performs the initial draw at the real screen size.
        if view != nil {
            frameCamera(reset: true)
            drawSession()
        }
        publishStatus()
        return grantedShield
    }

    func resolveFire(_ technique: Technique?, replacing: Technique?, heal: Bool, shield: Bool) -> Bool {
        guard session.chooseFire(technique, replacing: replacing, heal: heal, shield: shield) else { return false }
        for event in session.events { show(event) }
        #if DEBUG
        if simple && !holdFixture && ProcessInfo.processInfo.arguments.contains("-ui-test-watchfire") {
            inspectAfterTick = session.tick
        }
        #endif
        previousStatus = nil
        return true
    }

    func revive() -> Bool {
        guard session.revive() else { return false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-test-reward-success") {
            inspectAfterTick = session.tick
        }
        #endif
        wardrobe.reset()
        defeatTicks = 0
        hitStopTicks = 0
        effects.removeAllChildren()
        setPaused(false)
        frameCamera(reset: true)
        drawSession()
        publishStatus()
        return true
    }

    func setPaused(_ paused: Bool) {
        playing = !paused
        if samplingMotion { presentMotion(at: 1) }
        samplingMotion = false
        resetInput()
        if paused {
            if session.fire == nil { feedback.silence() }
        } else {
            feedback.prepare()
        }
        effects.isPaused = paused
        clock.reset()
    }

    func setMovement(_ direction: Int) {
        movement = min(1, max(-1, direction))
    }

    func jump() {
        guard playing, session.crossingOptions.isEmpty else { return }
        os_signpost(.event, log: roadLog, name: "Jump pressed")
        jumpPressed = true
    }
    func setStrike(_ held: Bool) {
        guard session.crossingOptions.isEmpty else { return }
        if playing && held && !strikeHeld {
            os_signpost(.event, log: roadLog, name: "Hit pressed")
            strikeBuffer = session.plan == nil ? 1 : 6
        }
        strikeHeld = playing && held
    }

    override func update(_ currentTime: TimeInterval) {
        guard playing else { return }
        #if DEBUG
        if starFixture && ((session.tick == 0 && !jumpPressed) || session.starsCollected >= 3) {
            clock.reset()
            return
        }
        if holdFixture && (didRepeatSwing || (session.tick == 0 && !strikeHeld)) {
            clock.reset()
            return
        }
        if let tick = inspectAfterTick, session.tick >= tick {
            guard jumpPressed || strikeBuffer > 0 || strikeHeld || movement != 0 else {
                publishStatus()
                return
            }
            inspectAfterTick = nil
            clock.reset()
        }
        #endif
        guard session.crossingOptions.isEmpty else { return }
        os_signpost(.begin, log: roadLog, name: "Road update")
        defer { os_signpost(.end, log: roadLog, name: "Road update") }
        let slow = simple && session.plan?.practice == true && practiceFocus.slowMotion(
            at: currentTime, cue: displayedCue?.action, acting: jumpPressed || strikeHeld || strikeBuffer > 0,
            hurt: session.player.action == .hit
        )
        let samplePositions = interpolate || slow
        let steps = clock.steps(at: currentTime, slowMotion: slow)
        guard steps > 0 else {
            if samplingMotion { presentMotion(at: samplePositions ? clock.fraction : 1) }
            return
        }
        let startTick = session.tick
        for _ in 0..<steps {
            if session.fire != nil || session.journey.practiceComplete || !session.crossingOptions.isEmpty { break }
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
            // A quick tap just before recovery ends should fire on the first legal tick.
            let input = GameInput(move: Double(movement), jump: jumpPressed, attack: strikeHeld || strikeBuffer > 0)
            guidance.step(session.lesson, input: input)
            let oldAction = session.player.action
            let wasGrounded = session.player.grounded
            session.step(input)
            frameCamera()
            wardrobe.record(session, wasGrounded: wasGrounded)
            let beganSwing = session.player.action == .windup && oldAction != .windup
            if beganSwing { os_signpost(.event, log: roadLog, name: "Swing started") }
            if input.jump && (wasGrounded && !session.player.grounded || session.events.contains(.battle(.airJump, targetID: session.player.id))) {
                os_signpost(.event, log: roadLog, name: "Jump started")
            }
            #if DEBUG
            if holdFixture && beganSwing && session.journey.fires > 0 && session.fire == nil {
                didRepeatSwing = true
                onRepeatSwing?()
            }
            #endif
            strikeBuffer = beganSwing ? 0 : max(0, strikeBuffer - 1)
            feedback.play(session.events, swung: beganSwing)
            battleLine = 0
            jumpPressed = false
            var rewards: [KingdomEvent] = []
            for event in session.events {
                if case .progress(let reward) = event { rewards.append(reward) }
                show(event)
                onEvent?(event)
            }
            if !rewards.isEmpty { onProgress?(rewards) }
        }
        let atFork = !session.crossingOptions.isEmpty
        if atFork { resetInput() }
        // Keep animation frames and gameplay events on the 60 Hz clock. Only
        // positions are sampled between successive ordinary simulation ticks.
        samplingMotion = samplePositions && playing && steps == 1 && session.tick == startTick + 1
            && !atFork && session.endReason == nil && session.fire == nil && !session.journey.practiceComplete
        drawSession()
        if samplingMotion { presentMotion(at: clock.fraction) }
        publishStatus()
    }

    private static let defeatDuration = 36

    private func frameCamera(reset: Bool = false) {
        guard size.height > 0 else { return }
        let scale = 560 / size.height
        if reset {
            samplingMotion = false
            worldCamera.setScale(scale)
        }
        cameraTrack.follow(playerX: session.player.x, width: size.width * scale,
                           leadingInset: (view?.safeAreaInsets.left ?? 0) * scale,
                           simple: simple, classicRoad: session.plan == nil, aboard: session.road.onFerry,
                           reduced: UIAccessibility.isReduceMotionEnabled, reset: reset)
        if reset { presentCamera(at: 1) }
    }

    private func presentCamera(at fraction: Double) {
        guard size.height > 0 else { return }
        let width = size.width * 560 / size.height
        let center = cameraTrack.motion.sample(fraction)
        worldCamera.position = center
        for layer in layers {
            layer.layout(centerX: center.x, width: width, bottom: center.y - 280)
        }
    }

    private func presentMotion(at fraction: Double) {
        presentCamera(at: fraction)
        let deckOffset = landmarks.presentBoat(at: fraction)
        for fighter in fighterNodes.values { fighter.present(at: fraction) }
        if let player = fighterNodes[session.player.id] {
            wardrobe.alignMarks(to: player.root.position, deckOffset: session.road.onFerry ? deckOffset : 0)
        }
        if !pickupNodes.isEmpty {
            let bob = UIAccessibility.isReduceMotionEnabled ? 0 : sin((Double(session.tick) - 1 + fraction) / 15) * 6
            for pickup in session.pickups {
                pickupNodes[pickup.id]?.position.y = pickup.y + 32 + bob
            }
        }
    }

    private func drawSession() {
        if !samplingMotion { presentCamera(at: 1) }
        landmarks.draw(session, art: art, continuous: samplingMotion)
        for index in sectionNodes.keys where !session.sections.contains(where: { $0.index == index }) {
            sectionNodes.removeValue(forKey: index)?.removeFromParent()
        }
        for section in session.sections where sectionNodes[section.index] == nil {
            let node = makeSection(section)
            sectionNodes[section.index] = node
            ground.addChild(node)
        }

        let appearance = wardrobe.sample(session, outfit: showEffects ? outfit : Outfit(), rank: rank)
        for id in fighterNodes.keys where id != session.player.id && !session.enemies.contains(where: { $0.id == id }) {
            fighterNodes.removeValue(forKey: id)?.root.removeFromParent()
        }
        let nearestThreat = simple ? session.enemies.lazy.filter {
            $0.action == .windup && $0.health > 0
        }.min { abs($0.x - session.player.x) < abs($1.x - session.player.x) }?.id : nil
        for index in -1..<session.enemies.count {
            let fighter = index == -1 ? session.player : session.enemies[index]
            let node: FighterNode
            if let existing = fighterNodes[fighter.id] {
                node = existing
            } else {
                node = FighterNode(knight: fighter.id == session.player.id, elite: fighter.isElite, tier: fighter.tier)
                fighterNodes[fighter.id] = node
                actors.addChild(node.root)
            }
            let deathFrame: Int? = fighter.id == session.player.id && session.endReason != nil ? defeatTicks / 4 : nil
            node.draw(fighter, deathFrame: deathFrame, tick: session.tick, art: art,
                      simple: simple, warn: nearestThreat == fighter.id,
                      demo: fighter.visualPose == .attack ? nil : demo, demoTick: guidance.demoTick,
                      blade: demo == .hit && showEffects ? outfit.blade : appearance.blade,
                      continuous: samplingMotion)
            let distant = session.road.onFerry && fighter.id != session.player.id && !session.road.isDeckEnemy(fighter.id)
            node.root.alpha = distant ? 0.18 : 1
            if fighter.id == session.player.id {
                wardrobe.draw(parent: node.root, appearance: appearance, art: art)
            }
        }
        drawItems()
        drawTrail()
        drawRecord()
        drawCue()
    }

    // One shared cue follows its fighter through both 60 and 120 Hz samples.
    // Never play a demonstration pose in combat or mask a dangerous windup.
    private func drawCue() {
        displayedCue = session.runnerCue
        guard let cue = displayedCue, let target = fighterNodes[cue.targetID] else {
            actionCue.removeFromParent()
            return
        }
        if actionCue.parent !== target.root {
            actionCue.removeFromParent()
            target.root.addChild(actionCue)
        }
        actionCue.texture = cue.action == .jump ? RoadIcons.jump : RoadIcons.hit
        actionCue.size = CGSize(width: 32, height: 32)
        actionCue.position = CGPoint(x: 0, y: target.cueHeight)
        actionCue.zPosition = 6
    }

    private func drawTrail() {
        let stars = session.roadStars
        for id in starNodes.keys where !stars.contains(where: { $0.id == id }) {
            starNodes.removeValue(forKey: id)?.removeFromParent()
        }
        for star in stars where starNodes[star.id] == nil {
            let node = SKSpriteNode(texture: RoadIcons.star)
            node.size = CGSize(width: 34, height: 34)
            node.position = CGPoint(x: star.x, y: star.y)
            node.zPosition = 1
            objects.addChild(node)
            starNodes[star.id] = node
        }
    }

    private func drawRecord() {
        guard personalBest > 0 else { return }
        let x = GameSession.startX + Double(personalBest) * GameSession.pointsPerMeter
        // Keep the mark fixed to the pre-run record even if a fire saves a new best.
        if session.distance >= Double(personalBest) * GameSession.pointsPerMeter + GameSession.pointsPerMeter {
            recordMarker?.removeFromParent()
            recordMarker = nil
            personalBest = 0
        } else if recordMarker == nil && x - session.player.x < 1_200 {
            let marker = outlinedLabel("\(personalBest)m", size: 21, color: 0xffdc82)
            marker.position = CGPoint(x: x, y: 274)
            let crown = SKSpriteNode(texture: RoadIcons.crown)
            crown.position.y = 37
            crown.size = CGSize(width: 36, height: 32)
            marker.addChild(crown)
            objects.addChild(marker)
            recordMarker = marker
        }
    }

    private func drawItems() {
        for id in chestNodes.keys where !session.chests.contains(where: { $0.id == id }) {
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
            node.draw(chest, simple: simple)
        }

        for id in pickupNodes.keys where !session.pickups.contains(where: { $0.id == id }) {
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

    private var battleLine = 0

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
        case .star(let star, let charged):
            guard showEffects, !UIAccessibility.isReduceMotionEnabled else { break }
            let glint = SKSpriteNode(texture: art.particle(.gold, frame: 3))
            let side: CGFloat = charged ? 84 : 56
            glint.size = CGSize(width: side, height: side)
            glint.position = CGPoint(x: star.x, y: star.y)
            effects.addChild(glint)
            glint.run(.sequence([.group([.moveBy(x: 0, y: 26, duration: 0.24),
                                         .fadeOut(withDuration: 0.24)]), .removeFromParent()]))
        case .pickup(let kind, let x):
            if simple {
                showReward("pickup_\(kind.rawValue)")
                return
            }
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
            let message: String = switch cue {
            case .guardBreak: "GUARD BREAK"
            case .counter: "COUNTER"
            case .rebound: "FALCON"
            case .block: "OATH"
            case .cleaveHeal: "REAPER"
            case .airJump: "JUMP READY"
            case .braced: "STRIKE FROM ABOVE"
            case .reflect: "REFLECT"
            case .cast: ""
            }
            guard !message.isEmpty else { return }
            showText(message, x: session.player.x, y: session.player.y + 146 + Double(battleLine * 22),
                     color: 0x9fe9ff, size: 16)
            battleLine += 1
        }
    }

    private func showText(_ text: String, x: Double, y: Double, color: UInt32, size: CGFloat = 20) {
        guard !simple else { return }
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
            // Continue the stonework behind the starting boundary and below
            // the ferry camera. The walkable collision surfaces stay unchanged.
            let start = surface.startX == 0 && !surface.oneWay ? -400.0 : surface.startX
            let width = CGFloat(surface.endX - start)
            let depth: CGFloat = surface.oneWay ? 19 : 180
            let stone = SKShapeNode(rect: CGRect(x: 0, y: -depth, width: width, height: depth))
            stone.position = CGPoint(x: start, y: surface.y)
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
        var defeat: String?
        if defeatTicks >= Self.defeatDuration {
            let enemy = session.defeatedBy ?? .skeleton
            let name = enemy == .skeleton && session.defeatedByElite ? "Elite skeleton" : enemy.title
            defeat = name + "  /  " + enemy.advice
        }
        let buffs = PickupKind.allCases.compactMap { kind -> BuffDisplay? in
            guard let remaining = session.buffTicks[kind], remaining > 0 else { return nil }
            return BuffDisplay(kind: kind, remainingTicks: remaining)
        }
        let status = RunStatus(fire: session.fire, practiceComplete: session.journey.practiceComplete,
                               route: simple ? "" : session.routeTitle,
                               detail: simple && session.plan?.practice != true ? "" : session.routeDetail,
                               distanceMeters: Int(session.distance / GameSession.pointsPerMeter), score: session.score,
                               stars: session.starsCollected > 0 || session.roadStars.contains(where: {
                                   (0...600).contains($0.x - session.player.x)
                               }) ? session.starsCollected : nil,
                               cue: displayedCue?.action,
                               firstFork: session.road.crossing == nil, fires: session.journey.fires,
                               health: session.player.health, defeat: defeat, buffs: buffs,
                               strikeHint: !simple && session.strikeHint,
                               cooldownReady: session.player.cooldownTicks == 0 && [.idle, .run, .jump].contains(session.player.action),
                               kills: session.kills, demo: demo, lessonComplete: session.lessonComplete,
                               crossings: session.crossingOptions)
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
        os_signpost(.begin, log: roadLog, name: "Load game art")
        defer { os_signpost(.end, log: roadLog, name: "Load game art") }
        guard let url = Bundle.main.url(forResource: "ActorFrames", withExtension: "json",
                                        subdirectory: "GameAssets"),
              let data = try? Data(contentsOf: url),
              let original = try? ActorFrames(data: data) else {
            os_log(.error, "KnightScroll could not read GameAssets/ActorFrames.json. Using fallback masks.")
            frames = .fallback
            return
        }
        frames = original
    }

    // Opening a run only needs a small subset of the artwork. Reuse the
    // decoded title images and cache each other texture on first use.
    func texture(named name: String) -> SKTexture? {
        cachedTexture(name) { TownPixels.image(name, crop: nil) }
    }

    // Cache subtextures. Every actor shares the original nearest-filtered source sheets.
    func cell(_ name: String, index: Int, count: Int) -> SKTexture? {
        let key = "\(name)#\(index)"
        if let cached = textures[key] { return cached }
        guard let sheet = texture(named: name), count > 0 else { return nil }
        let part = CGRect(x: CGFloat(index) / CGFloat(count), y: 0, width: 1 / CGFloat(count), height: 1)
        let texture = SKTexture(rect: part, in: sheet)
        texture.filteringMode = .nearest
        textures[key] = texture
        return texture
    }

    func particle(_ item: Cosmetic, frame: Int) -> SKTexture? {
        cachedTexture(TownPixels.particleKey(item, frame: frame)) {
            TownPixels.particle(item, frame: frame)
        }
    }

    func sweep(_ blade: Cosmetic, frame: Int, echo: Bool = false) -> SKTexture? {
        cachedTexture(TownPixels.sweepKey(blade, frame: frame, echo: echo)) {
            TownPixels.sweep(blade, frame: frame, echo: echo)
        }
    }

    private func cachedTexture(_ key: String, image makeImage: () -> UIImage?) -> SKTexture? {
        if let existing = textures[key] { return existing }
        guard let image = makeImage() else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .nearest
        textures[key] = texture
        return texture
    }

    func draw(_ sprite: SKSpriteNode, at placement: ActorPlacement, deathFrame: Int?, blade: Cosmetic? = nil) {
        let frame = frames.frame(actor: placement.actor, pose: deathFrame == nil ? placement.pose : .death,
                                 index: deathFrame ?? placement.index)
        let name = String(frame.texture.dropLast(".png".count))
        let strip = frame.strip
        let width = Double(strip?.width ?? frames.width)
        let height = Double(strip?.height ?? frames.height)
        if let strip {
            sprite.texture = cell(name, index: strip.index, count: strip.count)
        } else if placement.actor == .knight, placement.pose == .attack, deathFrame == nil,
                  let blade, let colored = sweep(blade, frame: placement.index) {
            sprite.texture = colored
        } else {
            sprite.texture = texture(named: name)
        }
        sprite.anchorPoint = CGPoint(x: Double(strip?.anchorX ?? frames.anchorX) / width,
                                     y: 1 - Double(strip?.anchorY ?? frames.anchorY) / height)
        sprite.size = CGSize(width: width * placement.scale, height: height * placement.scale)
        sprite.xScale = CGFloat(placement.facing) * (strip == nil ? 1 : -1)
    }
}

/// Reuse the controls' symbols and sword. Rasterize system symbols once at
/// sprite resolution so their silhouettes stay legible against light stone.
@MainActor
private enum RoadIcons {
    static let star = symbol("star.fill", color: 0xffd75b)
    static let crown = symbol("crown.fill", color: 0xffd75b)
    static let jump = symbol("arrow.up", color: 0xffedaa)
    static let hit: SKTexture? = UIImage(named: "Hud-damage").map {
        let texture = SKTexture(image: $0)
        texture.filteringMode = .nearest
        return texture
    }

    private static func symbol(_ name: String, color: UInt32) -> SKTexture? {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .heavy)
        guard let image = UIImage(systemName: name, withConfiguration: config) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 24, height: 24)
        let bitmap = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let scale = 20 / max(image.size.width, image.size.height)
            let width = (image.size.width * scale).rounded()
            let height = (image.size.height * scale).rounded()
            let rect = CGRect(x: floor((24 - width) / 2), y: floor((24 - height) / 2),
                              width: width, height: height)
            image.withTintColor(UIColor(hex: 0x291828), renderingMode: .alwaysOriginal)
                .draw(in: rect.insetBy(dx: -2, dy: -2))
            image.withTintColor(UIColor(hex: color), renderingMode: .alwaysOriginal).draw(in: rect)
        }
        let texture = SKTexture(image: bitmap)
        texture.filteringMode = .nearest
        return texture
    }
}

@MainActor
private final class ChestNode {
    let root = SKNode()
    private let closed: SKSpriteNode
    private let open: SKSpriteNode
    private let lock = outlinedLabel("GUARDED", size: 13, color: 0xffdc82)
    private static let lockTexture: SKTexture? = UIImage(systemName: "lock.fill").map { symbol in
        SKTexture(image: symbol.withTintColor(UIColor(hex: 0xffdc82), renderingMode: .alwaysOriginal))
    }
    private let lockBadge = SKSpriteNode(color: UIColor(hex: 0x18161e), size: CGSize(width: 30, height: 32))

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
        if let texture = Self.lockTexture {
            let icon = SKSpriteNode(texture: texture)
            icon.size = CGSize(width: 17, height: 22)
            icon.zPosition = 1
            lockBadge.addChild(icon)
            lockBadge.position.y = 58
            lockBadge.zPosition = 1
            root.addChild(lockBadge)
        }
    }

    func draw(_ chest: MarchChest, simple: Bool) {
        root.position = CGPoint(x: chest.x, y: chest.y)
        closed.isHidden = chest.isOpen
        open.isHidden = !chest.isOpen
        lock.isHidden = (simple && lockBadge.parent != nil) || !chest.isLocked || chest.isOpen
        lockBadge.isHidden = !simple || !chest.isLocked || chest.isOpen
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
    private var fireball: SKSpriteNode?
    private var motion = MotionTrack()
    private var projectile = MotionTrack()

    func present(at fraction: Double) {
        root.position = motion.sample(fraction)
        if let fireball, !fireball.isHidden {
            let position = projectile.sample(fraction)
            fireball.position = CGPoint(x: position.x - root.position.x, y: position.y - root.position.y)
        }
    }

    var cueHeight: CGFloat { bar.position.y + (tell.isHidden ? 26 : 66) }

    private var warming = false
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

    func draw(_ fighter: Fighter, deathFrame: Int?, tick: Int, art: GameArt,
              simple: Bool, warn: Bool, demo: RunnerLesson?, demoTick: Int, blade: Cosmetic?, continuous: Bool) {
        var placement = fighter.placement
        if knight, let demo {
            // Only pose the sprite. A hint never moves the player, hits a foe, or consumes a tap.
            let reduced = UIAccessibility.isReduceMotionEnabled
            let progress = reduced ? 0.48 : Double(demoTick) / 42
            let lift = demo == .jump ? 4 * progress * (1 - progress) * 88 : 0
            placement = ActorPlacement(actor: .knight, pose: demo == .jump ? .jump : .attack,
                                       index: Int(progress * (demo == .jump ? 3 : 4)),
                                       x: placement.x, y: placement.y + lift,
                                       facing: 1, scale: placement.scale)
        }
        root.position = CGPoint(x: placement.x, y: placement.y)
        motion.move(to: root.position, continuous: continuous)
        root.zPosition = knight ? 3 : 2
        art.draw(sprite, at: placement, deathFrame: deathFrame, blade: blade)
        if let ember = fighter.ember {
            let node: SKSpriteNode
            if let fireball {
                node = fireball
            } else {
                node = SKSpriteNode(color: .white, size: CGSize(width: 36, height: 36))
                node.zPosition = 4
                root.addChild(node)
                fireball = node
            }
            node.texture = art.cell("fireball", index: (tick / 4) % 3, count: 3)
            projectile.move(to: CGPoint(x: ember.x, y: ember.y), continuous: continuous && !node.isHidden)
            node.position = CGPoint(x: ember.x - placement.x, y: ember.y - placement.y)
            node.xScale = ember.speed > 0 ? -1 : 1
            node.color = UIColor(hex: 0x96eaff)
            node.colorBlendFactor = ember.reflected ? 0.6 : 0
            node.isHidden = node.texture == nil
        } else {
            fireball?.isHidden = true
        }
        sprite.color = .white
        sprite.colorBlendFactor = fighter.action == .hit && fighter.actionTicks < 5 &&
            !UIAccessibility.isReduceMotionEnabled ? 0.33 : 0
        sprite.isHidden = sprite.texture == nil
        fallback.isHidden = !sprite.isHidden
        fallback.alpha = fighter.health == 0 ? 0.35 : 1
        let top: CGFloat = switch fighter.role {
        case .hound: 67
        case .skull: 77
        case .mage: 115
        default: 40 * CGFloat(placement.scale)
        }
        bar.position.y = top + 5
        cooldownTrack.position.y = bar.position.y + 8
        tierPips.position.y = bar.position.y + 15
        eliteLabel.position.y = bar.position.y + 14
        tell.position.y = bar.position.y + (fighter.isElite ? 29 : 21)
        bar.isHidden = knight || fighter.health == 0
        health.size.width = barWidth * CGFloat(fighter.health) / CGFloat(fighter.maxHealth)
        let charging = !knight && fighter.action == .windup
        cooldownTrack.isHidden = fighter.health == 0 || (!charging && fighter.cooldownTicks == 0)
        if warming != charging {
            warming = charging
            cooldownFill.color = UIColor(hex: charging ? 0xffb151 : 0xc864c8)
            cooldownTrack.size.height = charging ? 4 : 2
            cooldownFill.size.height = cooldownTrack.size.height
        }
        let fraction = charging ? fighter.windupProgress : Double(fighter.cooldownTicks) / Double(fighter.cooldownMax)
        cooldownFill.size.width = cooldownWidth * CGFloat(fraction)
        tierPips.isHidden = fighter.health == 0
        eliteLabel.isHidden = !fighter.isElite || fighter.health == 0 || fighter.role == .captain
        tell.isHidden = knight || fighter.action != .windup
        if simple {
            tierPips.isHidden = true
            eliteLabel.isHidden = true
            tell.isHidden = !warn
            cooldownTrack.isHidden = !warn
            bar.isHidden = knight || fighter.health == 0 || fighter.health == fighter.maxHealth
            return
        }
        if !knight, fighter.role != .skeleton {
            let cue: String
            if fighter.health == 0 { cue = "" }
            else if fighter.role == .mage && fighter.ember != nil { cue = fighter.ember?.reflected == true ? "" : "REFLECT" }
            else if fighter.vulnerable { cue = "COUNTER" }
            else if fighter.rushing { cue = "RUSH!" }
            else if fighter.braced { cue = "GUARD" }
            else if fighter.role.isCreature && (charging || fighter.action == .strike) {
                switch fighter.role {
                case .hound: cue = "LEAP!"
                case .skull: cue = "DIVE!"
                default: cue = "CAST!"
                }
            } else { cue = fighter.role.title.uppercased() }
            if cue != previousStance {
                stance?.removeFromParent()
                previousStance = cue
                if !cue.isEmpty {
                    let color: UInt32 = fighter.rushing || (charging && fighter.role.isCreature) ? 0xff784b : fighter.vulnerable ? 0xa8efb0 : 0xffdc82
                    let label = outlinedLabel(cue, size: 13, color: color)
                    label.position.y = bar.position.y + 19
                    label.zPosition = 3
                    root.addChild(label)
                    stance = label
                }
            }
            tell.isHidden = !charging || fighter.role.isCreature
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

/// Short, optional cues. One player per sample bounds mixing and keeps a
/// two-enemy cleave from playing a stack of identical sounds in the same tick.
@MainActor
private final class MarchFeedback {
    var sound = true {
        didSet { if !sound { silence() } }
    }
    var haptics = true
    private var samples: [String: AVAudioPlayer] = [:]
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let heavy = UIImpactFeedbackGenerator(style: .medium)

    func prepare() {
        if haptics { light.prepare() }
        guard sound, samples.isEmpty else { return }
        // Respect the silent switch and allow background music to continue.
        do { try AVAudioSession.sharedInstance().setCategory(.ambient) } catch { return }
        let volumes: [String: Float] = ["swish": 0.14, "hit": 0.24, "hurt": 0.40, "guard": 0.42,
                                        "loot": 0.21, "watchfire": 0.22, "magic": 0.13]
        for (name, volume) in volumes {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "GameAssets"),
                  let player = try? AVAudioPlayer(contentsOf: url) else {
                os_log(.error, "KnightScroll could not read GameAssets/%{public}@.wav", name)
                continue
            }
            player.volume = volume
            player.prepareToPlay()
            samples[name] = player
        }
    }

    func silence() {
        for sample in samples.values where sample.isPlaying { sample.stop() }
    }

    private func play(_ cue: String) {
        guard sound, let sample = samples[cue] else { return }
        sample.currentTime = 0
        sample.play()
    }

    func play(_ events: [GameEvent], swung: Bool) {
        guard sound || haptics else { return }
        if swung { play("swish") }
        var hurt = false, hit = false, clash = false, loot = false, cast = false, lit = false
        var star = false, charged = false
        for event in events {
            switch event {
            case .hit(let target, _, _, _, _):
                if target == -1 { hurt = true } else { hit = true }
            case .battle(.cast, _): cast = true
            case .battle(.guardBreak, _), .battle(.counter, _), .battle(.reflect, _),
                 .battle(.block, _), .battle(.braced, _): clash = true
            case .star(_, let complete):
                star = true
                charged = charged || complete
            case .pickup, .chestOpened: loot = true
            case .progress(.fire): lit = true
            default: break
            }
        }
        if hurt {
            play("hurt")
            if haptics { heavy.impactOccurred(intensity: 0.8) }
        } else if clash || hit {
            play(clash ? "guard" : "hit")
            if haptics { light.impactOccurred(intensity: clash ? 0.75 : 0.4) }
        }
        if lit || charged {
            play("watchfire")
            if charged && haptics && !hurt && !clash && !hit { light.impactOccurred(intensity: 0.55) }
        } else if loot || star {
            play("loot")
        } else if cast { play("magic") }
    }
}
