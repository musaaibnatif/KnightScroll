import KnightScrollCore
import SwiftUI
import UIKit

/// Both the SpriteKit player and the Armory preview use these same frames.
/// The blade sequence uses individual images. Mantles and steps are horizontal strips.
enum WardrobeArt {
    static func frameCount(_ item: Cosmetic) -> Int {
        switch item.slot {
        case .blade: return 6
        case .mantle: return 7
        case .steps: return 9
        }
    }

    static func texture(_ item: Cosmetic, frame: Int) -> String? {
        switch item.slot {
        case .blade: return "arc0\(max(0, frame) % frameCount(item) + 1)"
        case .mantle: return "spark"
        case .steps: return "glint"
        }
    }

    static func frameRect(_ item: Cosmetic, frame: Int) -> CGRect {
        if item.slot == .blade { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let count = frameCount(item)
        return CGRect(x: CGFloat(max(0, frame) % count) / CGFloat(count), y: 0,
                      width: 1 / CGFloat(count), height: 1)
    }

    static func tint(_ item: Cosmetic) -> UIColor? {
        switch item {
        case .moonsteel, .wisp: return nil
        case .ember: return UIColor(red: 1, green: 0.33, blue: 0.10, alpha: 1)
        case .amethyst: return UIColor(red: 0.80, green: 0.44, blue: 1, alpha: 1)
        case .silver: return UIColor(red: 0.96, green: 0.97, blue: 1, alpha: 1)
        case .cinder: return UIColor(red: 1, green: 0.57, blue: 0.15, alpha: 1)
        case .twilight: return UIColor(red: 0.91, green: 0.38, blue: 0.93, alpha: 1)
        case .ashfall: return UIColor(red: 0.8, green: 0.74, blue: 0.69, alpha: 1)
        case .frostwake: return UIColor(red: 0.43, green: 0.94, blue: 1, alpha: 1)
        case .blaze: return UIColor(red: 1, green: 0.42, blue: 0.18, alpha: 1)
        case .star: return UIColor(red: 0.94, green: 0.64, blue: 1, alpha: 1)
        case .cloud: return UIColor(red: 0.80, green: 0.85, blue: 0.93, alpha: 1)
        case .jade: return UIColor(red: 0.12, green: 0.95, blue: 0.60, alpha: 1)
        case .ivy: return UIColor(red: 0.38, green: 0.92, blue: 0.44, alpha: 1)
        case .leaf: return UIColor(red: 0.66, green: 1, blue: 0.39, alpha: 1)
        case .solar: return UIColor(red: 1, green: 0.88, blue: 0.13, alpha: 1)
        case .halo: return UIColor(red: 1, green: 0.95, blue: 0.56, alpha: 1)
        case .gold: return UIColor(red: 1, green: 0.79, blue: 0.14, alpha: 1)
        }
    }
}

@MainActor
enum TownPixels {
    // Keep UI asset decoding off the animation's hot path after the first presentation.
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String, crop: CGRect?) -> UIImage? {
        let key = (name + (crop.map { NSCoder.string(for: $0) } ?? "")) as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let path = Bundle.main.path(forResource: name, ofType: "png", inDirectory: "GameAssets"),
              let source = UIImage(contentsOfFile: path) else { return nil }
        let result: UIImage
        if let crop {
            guard let tile = source.cgImage?.cropping(to: crop) else { return nil }
            result = UIImage(cgImage: tile)
        } else {
            result = source
        }
        cache.setObject(result, forKey: key)
        return result
    }
}

struct TownSprite: View {
    let name: String
    var crop: CGRect?
    var tint: UIColor?

    var body: some View {
        if let image = TownPixels.image(name, crop: crop) {
            Image(uiImage: image)
                .renderingMode(tint == nil ? .original : .template)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .foregroundStyle(Color(uiColor: tint ?? .white))
                .accessibilityHidden(true)
        }
    }
}

struct ProjectIcon: View {
    let project: Project
    let built: Bool
    let size: CGFloat

    private var tile: TownSprite {
        switch project {
        case .bridge:
            return TownSprite(name: "Bridge", crop: CGRect(x: 0, y: 0, width: 32, height: 43))
        case .ferry:
            return TownSprite(name: "CyanShip", crop: CGRect(x: 0, y: 0, width: 32, height: 32))
        case .market:
            return TownSprite(name: "CyanMarket", crop: CGRect(x: 0, y: 32, width: 16, height: 16))
        case .forge:
            return TownSprite(name: "CyanWorkshops", crop: CGRect(x: 0, y: 0, width: 16, height: 16))
        case .keep:
            return TownSprite(name: "CyanKeep", crop: CGRect(x: 0, y: 0, width: 32, height: 32))
        }
    }

    var body: some View {
        tile.frame(width: size, height: size)
            .saturation(built ? 1 : 0)
            .opacity(built ? 1 : 0.5)
    }
}

struct ResidentSprite: View {
    let project: Project

    var body: some View {
        TownSprite(name: project.resident.lowercased())
            .frame(width: 48, height: 72)
    }
}

struct CharterBanner: View {
    let banner: Banner

    private var row: CGFloat {
        switch banner.district {
        case .wall: 192
        case .gatehouse: 256
        case .crypt: 320
        }
    }

    var body: some View {
        TownSprite(name: "castle", crop: CGRect(x: banner.charter == .highRoad ? 0 : 128,
                                                y: row, width: 128, height: 48))
            .frame(width: 40, height: 15)
    }
}

/// A compact snapshot of the town for the existing title panel.
struct GatePanorama: View {
    let kingdom: Kingdom

    @ViewBuilder private func visitors(_ project: Project) -> some View {
        switch project {
        case .bridge where kingdom.jobs.contains(.bridge):
            TownSprite(name: "orren").frame(width: 17, height: 26)
                .scaleEffect(x: -1, y: 1).offset(x: -16)
        case .ferry where kingdom.jobs.contains(.ferry):
            TownSprite(name: "nell").frame(width: 18, height: 27)
                .scaleEffect(x: -1, y: 1).offset(x: -16)
        case .market where kingdom.parcelDelivered:
            TownSprite(name: "cart").frame(width: 24, height: 24).offset(x: -14)
            TownSprite(name: "ivo").frame(width: 19, height: 29)
                .scaleEffect(x: -1, y: 1).offset(x: -21)
        case .market where kingdom.jobs.contains(.ferry):
            TownSprite(name: "cart").frame(width: 24, height: 24).offset(x: -14)
        case .keep:
            if let banner = kingdom.latestBanner {
                CharterBanner(banner: banner).offset(y: -28)
            }
        default:
            EmptyView()
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach([Project.bridge, .ferry, .keep, .market, .forge], id: \.self) { project in
                let built = kingdom.projects.contains(project)
                ZStack(alignment: .bottom) {
                    ProjectIcon(project: project, built: built, size: project == .keep ? 42 : 34)
                    if built { visitors(project) }
                    if built || (kingdom.crewRescued && (project == .bridge || project == .ferry)) {
                        TownSprite(name: project.resident.lowercased())
                            .frame(width: 21, height: 32).offset(x: 17)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: 390)
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Greywatch, \(kingdom.projects.count) of five projects built")
    }
}

struct KnightPreview: View {
    let outfit: Outfit
    let rank: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: reduceMotion)) { time in
            let tick = reduceMotion ? 18 : Int(time.date.timeIntervalSinceReferenceDate * 12) % 64
            pose(tick % 32)
                .frame(width: 148, height: 104)
                .scaleEffect(x: tick < 32 ? 1 : -1, y: 1)
                .clipped()
        }
        .frame(width: 148, height: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Knight preview")
        .accessibilityValue(CosmeticSlot.allCases.compactMap { outfit[$0]?.title }.joined(separator: ", "))
    }

    private func frameName(_ tick: Int) -> String {
        switch tick {
        case 4...6: return "knight_run_\((tick - 4) * 3)"
        case 7...10: return "knight_jump_\(min(2, tick - 7))"
        case 15...22: return "knight_attack_\((tick - 15) / 2)"
        default: return "knight_idle_\(tick % 10)"
        }
    }

    @ViewBuilder
    private func effect(_ item: Cosmetic, _ frame: Int, size: CGFloat) -> some View {
        if let name = WardrobeArt.texture(item, frame: frame) {
            let crop: CGRect? = item.slot == .blade ? nil :
                CGRect(x: CGFloat(frame % WardrobeArt.frameCount(item)) * 32, y: 0, width: 32, height: 32)
            TownSprite(name: name, crop: crop, tint: WardrobeArt.tint(item))
                .frame(width: size, height: size)
        }
    }

    private func pose(_ tick: Int) -> some View {
        let rise: CGFloat = [7, 10].contains(tick) ? -8 : ([8, 9].contains(tick) ? -18 : 0)
        return ZStack {
            if let mantle = outfit.mantle {
                effect(mantle, reduceMotion ? 3 : tick, size: 68).offset(x: -25, y: rise + 8)
            }
            // 144 x 96 source with the knight's pivot at (72, 86), leaving room for the blade.
            TownSprite(name: frameName(tick))
                .frame(width: 198, height: 132).offset(x: -19, y: rise - 14)
            if let steps = outfit.steps, reduceMotion || (11...19).contains(tick) {
                effect(steps, reduceMotion ? 3 : tick - 11, size: 57).offset(x: -20, y: 34)
            }
            if let blade = outfit.blade {
                if (16...21).contains(tick) {
                    effect(blade, tick - 16, size: 86).offset(x: 38, y: 0)
                }
                if outfit.matchedTheme != nil, let steps = outfit.steps, (16...24).contains(tick) {
                    effect(steps, reduceMotion ? 3 : tick - 16, size: 50).offset(x: 46, y: -22)
                }
                if blade == .moonsteel, rank >= 2, (17...22).contains(tick) {
                    effect(.wisp, reduceMotion ? 3 : tick - 16, size: 36).offset(x: 55, y: 3)
                }
                if blade == .moonsteel, rank >= 3, !reduceMotion, (19...24).contains(tick) {
                    effect(blade, tick - 19, size: 84).offset(x: 34, y: 3).opacity(0.48)
                }
            }
        }
    }
}

/// The field guide uses the same animation cells as the live encounter.
struct CreaturePortrait: View {
    let role: EnemyRole
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion)) { timeline in
            let tick = reduceMotion ? 0 : Int(timeline.date.timeIntervalSinceReferenceDate * 10)
            switch role {
            case .hound:
                TownSprite(name: "hell-hound-idle",
                           crop: CGRect(x: (tick % 6) * 64, y: 0, width: 64, height: 32))
            case .skull:
                TownSprite(name: "fire-skull",
                           crop: CGRect(x: (tick % 8) * 96, y: 0, width: 96, height: 112))
            case .mage:
                TownSprite(name: "wizard", crop: CGRect(x: (tick % 11) * 81, y: 0, width: 81, height: 66))
            default:
                EmptyView()
            }
        }
        .frame(width: 100, height: 64)
        .accessibilityHidden(true)
    }
}
