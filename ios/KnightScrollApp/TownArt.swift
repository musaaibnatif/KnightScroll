import KnightScrollCore
import SwiftUI
import UIKit
import os.log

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
        let result: UIImage
        if let crop {
            // Reuse the same sheet as SpriteKit, even on a cell's first frame.
            guard let tile = image(name, crop: nil)?.cgImage?.cropping(to: crop) else { return nil }
            result = UIImage(cgImage: tile)
        } else {
            guard let path = Bundle.main.path(forResource: name, ofType: "png", inDirectory: "GameAssets"),
                  let source = UIImage(contentsOfFile: path) else {
                os_log(.error, "KnightScroll could not read GameAssets/%{public}@.png", name)
                return nil
            }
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
    let banner: Banner?
    var width: CGFloat = 40
    var muted = false

    // The blue and crimson ribbons on the original sheet are very dark.
    // Keep their shading visible on iron panels and on the wooden gates.
    private var lift: Double {
        guard !muted, let banner else { return 0 }
        if banner.charter == .highRoad {
            if banner.district == .crypt { return 0.34 }
            if banner.district == .wall { return 0.24 }
        }
        return 0.10
    }

    private var row: CGFloat {
        switch banner?.district {
        case .wall: 192
        case .gatehouse, nil: 256
        case .crypt: 320
        }
    }

    var body: some View {
        TownSprite(name: "castle", crop: CGRect(x: banner?.charter == .highRoad ? 0 : 128,
                                                y: row, width: 128, height: 48),
                   tint: muted ? UIColor(MarchStyle.dim) : nil)
            .frame(width: width, height: width * 48 / 128)
            .brightness(lift)
            .opacity(muted ? 0.75 : 1)
    }
}

/// Each crossing raises a gate. The Market and Forge bring their residents
/// to the stage independently, even when the other crossing is built first.
struct TownBackdrop: View {
    let kingdom: Kingdom
    static let floorFraction: CGFloat = 0.735

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let floor = size.height * Self.floorFraction
            let width = min(size.width * 0.13, size.height * 0.27)
            let height = width * 4 / 3
            HStack(spacing: 0) {
                gate(.bridge, litBy: .market, width: width, height: height)
                Spacer(minLength: 0)
                gate(.ferry, litBy: .forge, width: width, height: height)
            }
            .padding(.horizontal, proxy.size.width * 0.045)
            .frame(width: proxy.size.width, height: height)
            .position(x: size.width / 2, y: floor - height / 2)
        }
        .background {
            GeometryReader { stage in
                let top = stage.frame(in: .global).minY + stage.size.height * Self.floorFraction
                backdrop(floorY: top).ignoresSafeArea()
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Size the floor in the same full-screen coordinate space as the sky.
    /// The feet and controls stay in the safe area, including after rotation.
    private func backdrop(floorY: CGFloat) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            let top = floorY - proxy.frame(in: .global).minY
            // The moon in the original 960 x 360 sky is centred on column 651.
            // Slide the crop within the image so it clears the title on phones.
            let skyWidth = max(size.width, size.height * 960 / 360)
            let shift = min((skyWidth - size.width) / 2,
                            max(0, size.width * 0.38 - skyWidth * 171 / 960))
            ZStack(alignment: .bottom) {
                MarchStyle.iron
                ForEach(["sky", "parallax_far", "parallax_mid", "parallax_near"], id: \.self) { layer in
                    if let image = TownPixels.image(layer, crop: nil) {
                        Image(uiImage: image).resizable().interpolation(.none)
                            .scaledToFill()
                            .frame(width: size.width, height: size.height)
                            .offset(x: layer == "sky" ? shift : 0)
                    }
                }
                Rectangle().fill(MarchStyle.iron)
                    .overlay(alignment: .top) {
                        Rectangle().fill(MarchStyle.dim.opacity(0.48)).frame(height: 3)
                    }
                    .frame(height: max(0, size.height - top))
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }

    private func gate(_ crossing: Project, litBy workshop: Project, width: CGFloat, height: CGFloat) -> some View {
        let left = crossing == .bridge
        let charter: Charter = left ? .highRoad : .riverGuard
        let latest = kingdom.latestBanner
        let flag = latest?.charter == charter ? latest : District.allCases
            .map { Banner(district: $0, charter: charter) }.first(where: kingdom.banners.contains)
        return ZStack(alignment: .bottom) {
            if kingdom.projects.contains(crossing) {
                TownSprite(name: "castle", crop: CGRect(x: 96, y: 32, width: 96, height: 128))
                    .frame(width: width, height: height).opacity(0.62)
                if kingdom.projects.contains(.keep), let flag {
                    CharterBanner(banner: flag, width: width * 1.4)
                        .offset(y: -height * 0.59)
                }
            }
            if kingdom.projects.contains(workshop) {
                TownSprite(name: "torch", crop: CGRect(x: 0, y: 0, width: 13, height: 40))
                    .frame(width: width * 0.16, height: height * 0.37)
                    .offset(x: width * (left ? 0.5 : -0.5))
                TownSprite(name: workshop.resident.lowercased())
                    .frame(width: height * 0.40, height: height * 0.60)
                    .scaleEffect(x: left ? 1 : -1, y: 1)
            }
        }
        .frame(width: width, height: height, alignment: .bottom)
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
    var featured: Cosmetic?
    var onStage = false
    var still = false
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Start on the chosen piece's most legible frame. Show the landing
    // at its widest, the mantle behind an idle knight, or the high swing.
    private var firstTick: Int {
        if onStage { return 0 }
        let item = featured ?? outfit.blade ?? outfit.mantle ?? outfit.steps
        switch item?.slot {
        case .steps: return 62
        case .mantle: return 120
        case .blade: return KnightAppearance.previewStrike
        case nil: return 0
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || still)) { time in
            let elapsed = max(0, time.date.timeIntervalSince(start) - (onStage ? 0 : 0.75))
            let tick = firstTick + (still || reduceMotion ? 0 : Int(elapsed / GameSession.tickDuration))
            let pose = KnightAppearance.preview(tick: onStage ? tick : tick % KnightAppearance.previewHalfCycle,
                                                outfit: outfit, rank: rank,
                                                reduced: reduceMotion && !onStage && featured == nil)
            // A compact card needs room for the blade in front of the knight.
            // On the wider stage anchor both facings at the same foot position.
            KnightPortrait(appearance: pose)
                .offset(x: onStage ? 74 - KnightPortrait.footX(pose.actor.facing) : 0)
        }
        .frame(width: 148, height: 104)
        .frame(width: onStage ? 186 : 148, height: onStage ? KnightPortrait.baseline : 104, alignment: .top)
        .onChange(of: outfit) { _, _ in start = Date() }
        .onChange(of: featured) { _, _ in start = Date() }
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
                TownSprite(name: "wizard", crop: CGRect(x: (tick % 5) * 81, y: 0, width: 81, height: 66))
            default:
                EmptyView()
            }
        }
        .frame(width: 100, height: 64)
        .accessibilityHidden(true)
    }
}
