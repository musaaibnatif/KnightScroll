import KnightScrollCore
import SwiftUI
import UIKit

/// Standalone arc images are item icons. Active swings use the knight's own frames.
/// Mantles and steps are horizontal strips shared by both renderers.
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

    static func sweepKey(_ blade: Cosmetic, frame: Int, echo: Bool) -> String {
        "sweep-\(blade.rawValue)-\(frame)-\(echo)"
    }

    /// Decode once at original resolution. Both renderers consume the same full
    /// actor image, so scaling and mirroring cannot separate the two silhouettes.
    static func sweep(_ blade: Cosmetic, frame: Int, echo: Bool = false) -> UIImage? {
        let key = sweepKey(blade, frame: frame, echo: echo) as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let width = SweepTint.width
        let height = SweepTint.height
        guard !SweepMask.spans(for: frame).isEmpty,
              let source = image("knight_attack_\(frame)", crop: nil)?.cgImage,
              source.width == width, source.height == height,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let decoded = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: format) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard decoded, SweepTint.apply(to: &pixels, blade: blade, frame: frame, echo: echo),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: format),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let colored = UIImage(cgImage: cg)
        cache.setObject(colored, forKey: key)
        return colored
    }

    static func particleKey(_ item: Cosmetic, frame: Int) -> String {
        "particle-\(item.rawValue)-\(frame)"
    }

    /// SpriteKit's colorBlendFactor multiplies the original hues. Bake the same
    /// alpha-only tint once for both views so blue sparks can turn fully gold.
    static func particle(_ item: Cosmetic, frame: Int) -> UIImage? {
        let key = particleKey(item, frame: frame) as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let crop = CGRect(x: frame * 32, y: 0, width: 32, height: 32)
        guard item.slot != .blade, let name = WardrobeArt.texture(item, frame: frame),
              let cell = image(name, crop: crop) else { return nil }
        guard let tint = WardrobeArt.tint(item) else { return cell }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let result = UIGraphicsImageRenderer(size: cell.size, format: format).image { renderer in
            cell.draw(at: .zero)
            renderer.cgContext.setBlendMode(.sourceIn)
            renderer.cgContext.setFillColor(tint.cgColor)
            renderer.cgContext.fill(CGRect(origin: .zero, size: cell.size))
        }
        cache.setObject(result, forKey: key)
        return result
    }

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
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { time in
            let tick = Int(time.date.timeIntervalSinceReferenceDate / GameSession.tickDuration)
            KnightPortrait(appearance: .preview(tick: tick, outfit: outfit, rank: rank, reduced: reduceMotion))
        }
        .frame(width: 148, height: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Knight preview")
        .accessibilityValue(CosmeticSlot.allCases.compactMap { outfit[$0]?.title }.joined(separator: ", "))
    }
}

struct KnightPortrait: View {
    let appearance: KnightAppearance
    static let pointsPerPixel = 1.375
    static let baseline = 90.25
    static func footX(_ facing: Int) -> Double { facing == 1 ? 55 : 93 }

    private var scale: Double { Self.pointsPerPixel / appearance.actor.scale }
    private var originX: Double { Self.footX(appearance.actor.facing) }

    @ViewBuilder
    private func actorImage(_ image: UIImage, x: Double, y: Double, facing: Int) -> some View {
        Image(uiImage: image).resizable().interpolation(.none)
            .frame(width: 144 * Self.pointsPerPixel, height: 96 * Self.pointsPerPixel)
            .scaleEffect(x: CGFloat(facing), y: 1)
            .position(x: originX + x * scale, y: Self.baseline - y * scale - 38 * Self.pointsPerPixel)
    }

    @ViewBuilder
    private func layer(_ effect: KnightAppearance.Effect) -> some View {
        if effect.layer == .echo {
            if let image = TownPixels.sweep(effect.item, frame: effect.frame, echo: true) {
                actorImage(image, x: effect.x, y: effect.y, facing: effect.facing)
            }
        } else if let image = TownPixels.particle(effect.item, frame: effect.frame) {
            Image(uiImage: image).resizable().interpolation(.none)
                .frame(width: effect.height * scale, height: effect.height * scale)
                .scaleEffect(x: CGFloat(effect.facing), y: 1)
                .position(x: originX + effect.x * scale, y: Self.baseline - effect.y * scale)
        }
    }

    var body: some View {
        let actor = appearance.actor
        let name = "knight_\(actor.pose.rawValue)_\(actor.index)"
        let colored = appearance.blade.flatMap { TownPixels.sweep($0, frame: actor.index) }
        ZStack {
            if let image = colored ?? TownPixels.image(name, crop: nil) {
                actorImage(image, x: actor.x, y: actor.y, facing: actor.facing)
            }
            ForEach(appearance.effects, id: \.layer) { effect in
                layer(effect).opacity(effect.opacity).zIndex(effect.layer.depth)
            }
        }
        .frame(width: 148, height: 104).clipped()
    }
}

#if DEBUG
extension KnightPortrait {
    static func snapshot(frame: Int, facing: Int, theme: CosmeticTheme) -> KnightAppearance {
        let tick = KnightAppearance.previewStrike + (frame == 2 ? 5 : 0)
            + (facing < 0 ? KnightAppearance.previewHalfCycle : 0)
        return .preview(tick: tick, outfit: theme.outfit, rank: 1, reduced: false)
    }
}

struct AlignmentPreview: View {
    let frame: Int
    let facing: Int
    let theme: CosmeticTheme

    var body: some View {
        KnightPortrait(appearance: KnightPortrait.snapshot(frame: frame, facing: facing, theme: theme))
    }
}
#endif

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
