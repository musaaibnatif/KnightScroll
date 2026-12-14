import KnightScrollCore
import SpriteKit
import UIKit

/// Landmarks share the simulation's section lifetime. Only the boat moves
/// every tick. A fire, rescue or opened vault invalidates its own room.
@MainActor
final class RoadScenery {
    let node = SKNode()
    private var sections: [Int: (state: State, node: SKNode)] = [:]
    private var textures: [Tile: SKTexture] = [:]
    private var art: GameArt?
    private var signsVisible = true
    private var boat: SKNode?
    private var motion = MotionTrack()

    /// Offset from the simulated deck for effects anchored to its planks.
    @discardableResult
    func presentBoat(at fraction: Double) -> CGFloat {
        guard let boat, let current = motion.current else { return 0 }
        boat.position = motion.sample(fraction)
        return boat.position.x - current.x
    }
    private var sail: SKSpriteNode?

    private struct State: Equatable {
        var fire: Int?
        var lit = false
        var convoy = false
        var stranded = false
        var docked = false
        var crossingOpen = false
        var exit: Surface?
    }

    func reset() {
        node.removeAllChildren()
        sections.removeAll(keepingCapacity: true)
        boat = nil
        sail = nil
    }

    func draw(_ session: GameSession, art: GameArt, continuous: Bool) {
        guard let plan = session.plan else { return }
        signsVisible = !plan.simpleControls
        if self.art !== art {
            reset()
            textures.removeAll()
            self.art = art
        }
        for index in sections.keys where !session.sections.contains(where: { $0.index == index }) {
            sections.removeValue(forKey: index)?.node.removeFromParent()
        }
        for section in session.sections {
            let index = section.index
            let state = state(at: index, session: session, plan: plan)
            if sections[index]?.state == state { continue }
            sections[index]?.node.removeFromParent()
            let group = SKNode()
            group.position.x = CGFloat(Double(index) * WorldGenerator.sectionWidth)
            decorate(section, in: group, plan: plan, state: state)
            sections[index] = (state, group)
            node.addChild(group)
        }
        drawBoat(session.road.deck, tick: session.tick, continuous: continuous)
    }

    private func state(at index: Int, session: GameSession, plan: RoadPlan) -> State {
        var result = State()
        guard !plan.practice else { return result }
        let district = index / RoadState.sectionsPerDistrict
        let slot = index % RoadState.sectionsPerDistrict
        switch slot {
        case 0 where index == 0:
            result.stranded = !plan.crewRescued && !session.journey.rescued
        case 0, 4, 10:
            let number = district * 3 + (slot == 0 ? 0 : slot == 4 ? 1 : 2)
            result.fire = number
            result.lit = session.journey.fires >= number
            result.convoy = slot == 4 && session.journey.crewSafe
        case 1, 7:
            result.crossingOpen = slot == 1 && session.road.crossing == nil && !session.road.onFerry
            if let deck = session.road.deck, !session.road.onFerry {
                let post = Double(district) * RoadState.districtWidth
                    + (slot == 1 ? RoadState.firstPost : RoadState.secondPost)
                result.docked = deck.startX <= post && post <= deck.endX
            }
        case 5:
            if let exit = session.road.exit, Int(exit.startX / WorldGenerator.sectionWidth) == index {
                result.exit = exit
            }
        default: break
        }
        return result
    }

    private func decorate(_ section: WorldSection, in group: SKNode, plan: RoadPlan, state: State) {
        if plan.practice {
            if section.index == 0 {
                gate(group, x: 965)
                standard(group, x: 965, color: .cyan)
                resident(.forge, group, x: 905, lookingLeft: true)
                let drill = switch plan.reserved {
                case .falcon: "Strike on the way down"
                case .reaper: "Catch both in one swing"
                case .ironOath: "Dodge, then counter"
                case nil: "Watch the captain's stance"
                }
                if plan.opponent == nil { sign(drill, group, x: 565, y: 218) }
            }
            return
        }

        let district = section.index / RoadState.sectionsPerDistrict
        let slot = section.index % RoadState.sectionsPerDistrict
        let area = plan.district(at: district)
        let start = Double(section.index) * WorldGenerator.sectionWidth
        backdrop(group, district: area, slot: slot)
        if let roof = section.ceiling {
            course(.masonry, group, from: roof.startX - start, to: roof.endX - start,
                   bottom: roof.y, height: 72, z: -4)
        }
        if let number = state.fire {
            let fireX = GameSession.startX + Double(Journey.fireMeters(number)) * GameSession.pointsPerMeter - start
            watchfire(group, x: fireX, number: number, lit: state.lit)
            if state.convoy {
                caravan(group, x: fireX + 185)
            } else if slot == 10 && plan.projects.contains(.market) {
                resident(.market, group, x: fireX + 145, lookingLeft: true)
                sprite(.asset("cart"), group, fireX + 230, 0, 108, 108, z: -3)
            }
        }
        if section.index == 0 && plan.learnControls {
            sprite(.asset("cart"), group, GameSession.lessonCartX, 0, 90, 90, z: -3)
        }
        if state.stranded {
            let cartX = GameSession.startX + 25 * GameSession.pointsPerMeter
            if plan.learnControls {
                resident(.bridge, group, x: cartX - 42)
                resident(.ferry, group, x: cartX + 42, lookingLeft: true)
            } else {
                caravan(group, x: cartX)
            }
            sign("Mara + Ivo", group, x: cartX, y: 122)
        }
        let firstSpan = (slot == 1 || slot == 2) && plan.projects.contains(.bridge)
        let returnSpan = (slot == 7 || slot == 8) && plan.hasSecondFerry
        if firstSpan || returnSpan {
            for step in section.surfaces where step.oneWay {
                walkway(step, in: group, start: start)
            }
        }
        if slot == 1 || (slot == 7 && plan.hasSecondFerry) {
            let x = (slot == 1 ? RoadState.firstPost : RoadState.secondPost)
                - Double(slot) * WorldGenerator.sectionWidth
            crossing(group, x: x, bridge: plan.projects.contains(.bridge), state: state)
        } else if slot == 5 && plan.isRestored(at: district) {
            if let exit = state.exit {
                walkway(exit, in: group, start: start)
            } else {
                sideQuest(group, district: area)
            }
        } else if slot == 15 {
            standard(group, x: 1_220, color: .crimson)
            sign(plan.charter == .highRoad ? "Captain above" : "Captain below", group, x: 380, y: 260)
        }
    }

    private func backdrop(_ group: SKNode, district: District, slot: Int) {
        let x = slot.isMultiple(of: 2) ? 1_105.0 : 412.0
        switch district {
        case .wall:
            if slot != 1 && slot != 7 { standard(group, x: x, color: .cyan) }
        case .gatehouse:
            gate(group, x: x)
            gate(group, x: x + (x > 750 ? -685 : 685))
            standard(group, x: x, color: .amber)
        case .crypt:
            // Deep stone piers with recessed windows leave gaps for the
            // original parallax. Solid overhead masonry is reserved for roofs.
            for column in stride(from: 160.0, to: WorldGenerator.sectionWidth, by: 375) {
                for row in 0..<3 {
                    sprite(.masonry, group, column, Double(row) * 92, 184, 92, z: -14, opacity: 0.45)
                }
                sprite(.arch, group, column, 120, 66, 132, z: -13, opacity: 0.8)
                sprite(.asset("torch"), group, column, 65, 26, 82, z: -12, opacity: 0.65)
            }
        }
    }

    private func gate(_ group: SKNode, x: Double) {
        sprite(.gate, group, x, 0, 204, 272, z: -14, opacity: 0.62)
        for offset in [-103.0, 103.0] {
            sprite(.asset("torch"), group, x + offset, 82, 26, 82, z: -11, opacity: 0.65)
        }
    }

    private func standard(_ group: SKNode, x: Double, color: Tile) {
        for offset in [-68.0, 68.0] {
            sprite(.pole, group, x + offset, 0, 17, 272, z: -10, opacity: 0.66)
        }
        sprite(color, group, x, 185, 256, 96, z: -9, opacity: 0.85)
    }

    private func resident(_ project: Project, _ group: SKNode, x: Double, y: Double = 0, lookingLeft: Bool = false) {
        let npc = sprite(.asset(project.resident.lowercased()), group, x, y, 76, 114, z: -2)
        if lookingLeft { npc?.xScale = -1 }
    }

    private func caravan(_ group: SKNode, x: Double) {
        sprite(.asset("cart"), group, x, 0, 120, 120, z: -3)
        resident(.bridge, group, x: x - 72)
        resident(.ferry, group, x: x + 72, lookingLeft: true)
    }

    private func watchfire(_ group: SKNode, x: Double, number: Int, lit: Bool) {
        sprite(.pole, group, x, 0, 23, 98, z: -6)
        sprite(.asset(lit ? "torch" : "torch2"), group, x, 60, 52, 164, z: -5)
        sign("Watchfire \(Journey.fireMeters(number))m", group, x: x, y: 240,
             color: lit ? 0xffd375 : 0xfff5de)
    }

    private func sideQuest(_ group: SKNode, district: District) {
        let clue: String
        switch district {
        case .wall:
            resident(.keep, group, x: 379, y: 108)
            clue = "Clear the sentry"
        case .gatehouse:
            resident(.forge, group, x: 253)
            resident(.market, group, x: 313)
            clue = "Counter the rush"
        case .crypt:
            resident(.keep, group, x: 314)
            sprite(.asset("torch"), group, 340, 26, 26, 82, z: -1)
            clue = "Break the guard"
        }
        sign(clue, group, x: 395, y: 239)
    }

    private func crossing(_ group: SKNode, x: Double, bridge: Bool, state: State) {
        sprite(.pole, group, x, 0, 25, 145, z: -6)
        sprite(.asset("torch"), group, x, 110, 26, 82, z: -5)
        if state.docked {
            let ferryX = state.crossingOpen ? x - 167 : x
            sign("Jump left / Ferry", group, x: ferryX, y: 218, color: 0x8deafa)
            sign(state.crossingOpen ? "Clear deck for Shield" : "Fight the pair", group,
                 x: ferryX, y: 194, color: 0xeffaff, size: 17)
        }
        if state.crossingOpen {
            if bridge {
                sign("Jump right / Bridge", group, x: x + 172, y: 218)
                sign("Cross for Speed", group, x: x + 172, y: 194, color: 0xfff5de, size: 17)
            }
            let streetY = (state.docked || bridge) ? 279.0 : 218.0
            sign("Walk right / Street", group, x: x, y: streetY, color: 0xffae82)
            sign("Beat pair for Damage", group, x: x, y: streetY - 24, color: 0xfff5de, size: 17)
        }
    }

    private func walkway(_ step: Surface, in group: SKNode, start: Double) {
        let left = step.startX - start
        let right = step.endX - start
        for x in [left + 20, right - 20] {
            sprite(.pole, group, x, 0, 16, step.y - 14, z: -7, opacity: 0.72)
        }
        course(.beam, group, from: left, to: right, bottom: step.y - 19, height: 19, z: 1.25)
    }

    private func drawBoat(_ deck: Surface?, tick: Int, continuous: Bool) {
        guard let deck else {
            boat?.removeFromParent()
            boat = nil
            sail = nil
            return
        }
        if boat == nil {
            motion = MotionTrack()
            let hull = SKNode()
            let width = deck.endX - deck.startX
            course(.beam, hull, from: 0, to: width, bottom: -34, height: 34, z: 1.5)
            sail = sprite(.ship(0), hull, 42, -12, 92, 92, z: 1.75)
            node.addChild(hull)
            boat = hull
        }
        motion.move(to: CGPoint(x: deck.startX, y: deck.y), continuous: continuous)
        presentBoat(at: 1)
        let index = UIAccessibility.isReduceMotionEnabled ? 0 : tick / 12 % 3
        if let frame = texture(.ship(index)), sail?.texture !== frame {
            sail?.texture = frame
        }
    }

    private func course(_ tile: Tile, _ group: SKNode, from: Double, to: Double,
                        bottom: Double, height: Double, z: Double) {
        let count = max(1, Int(((to - from) / 152).rounded()))
        let width = (to - from) / Double(count)
        for part in 0..<count {
            sprite(tile, group, from + (Double(part) + 0.5) * width, bottom, width, height, z: z)
        }
    }

    private func sign(_ text: String, _ group: SKNode, x: Double, y: Double,
                      color: UInt32 = 0xffd375, size: CGFloat = 21) {
        guard signsVisible else { return }
        let label = outlinedLabel(text, size: size, color: color)
        label.position = CGPoint(x: x, y: y)
        label.zPosition = -1.5
        group.addChild(label)
    }

    @discardableResult
    private func sprite(_ tile: Tile, _ group: SKNode, _ x: Double, _ y: Double,
                        _ width: Double, _ height: Double, z: Double, opacity: Double = 1) -> SKSpriteNode? {
        guard let image = texture(tile) else { return nil }
        let sprite = SKSpriteNode(texture: image)
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
        sprite.position = CGPoint(x: x, y: y)
        sprite.size = CGSize(width: width, height: height)
        sprite.alpha = opacity
        sprite.zPosition = z
        group.addChild(sprite)
        return sprite
    }

    private enum Tile: Hashable {
        case asset(String), ship(Int), beam, pole, gate, arch, masonry, cyan, amber, crimson
    }

    private func texture(_ tile: Tile) -> SKTexture? {
        if let image = textures[tile] { return image }
        let name: String
        let rect: CGRect
        switch tile {
        case .asset(let asset): return art?.texture(named: asset)
        case .ship(let frame):
            name = "CyanShip"
            rect = CGRect(x: CGFloat(frame) / 3, y: 0, width: 1.0 / 3, height: 1)
        default:
            name = "castle"
            let pixels: CGRect = switch tile {
            case .beam: CGRect(x: 352, y: 0, width: 128, height: 32)
            case .pole: CGRect(x: 480, y: 0, width: 32, height: 128)
            case .gate: CGRect(x: 96, y: 32, width: 96, height: 128)
            case .arch: CGRect(x: 0, y: 0, width: 32, height: 64)
            case .masonry: CGRect(x: 352, y: 224, width: 128, height: 64)
            case .cyan: CGRect(x: 128, y: 256, width: 128, height: 48)
            case .amber: CGRect(x: 128, y: 192, width: 128, height: 48)
            case .crimson: CGRect(x: 0, y: 192, width: 128, height: 48)
            default: .zero
            }
            // Source sheets use a top-left origin, SpriteKit uses bottom-left.
            rect = CGRect(x: pixels.minX / 512, y: 1 - pixels.maxY / 384,
                          width: pixels.width / 512, height: pixels.height / 384)
        }
        guard let sheet = art?.texture(named: name) else { return nil }
        let image = SKTexture(rect: rect, in: sheet)
        image.filteringMode = .nearest
        textures[tile] = image
        return image
    }
}
