import KnightScrollCore
import SwiftUI
import UIKit

@MainActor
struct MarchHUD: View {
    @ObservedObject var game: GameCoordinator

    var body: some View {
        if game.simpleControls {
            runner
        } else {
            manual
        }
    }

    private var runner: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                VStack(spacing: 0) {
                    HStack(spacing: 5) {
                        VitalityGauge(health: game.run.health, simple: true)
                            .frame(width: min(210, width * 0.21))
                            .overlay(alignment: .bottomLeading) {
                                if let total = game.run.stars { charge(total).offset(y: 21) }
                            }
                        Spacer(minLength: 0)
                        ForEach(game.run.buffs, id: \.kind) { buff in
                            BuffTile(buff: buff, compact: true)
                        }
                        pauseButton
                    }
                    .overlay {
                        VStack(spacing: 0) {
                            if game.isPractice {
                                Text(game.run.detail)
                                    .font(MarchStyle.font(15, relativeTo: .headline))
                                    .foregroundStyle(MarchStyle.bright)
                                    .lineLimit(2).minimumScaleFactor(0.7)
                                    .shadow(color: MarchStyle.void, radius: 1, y: 2)
                                    .frame(maxWidth: width * 0.40)
                                    .accessibilityIdentifier("practice-tip")
                            } else {
                                Text("\(game.run.meters)m")
                                    .font(MarchStyle.font(22, relativeTo: .headline))
                                    .foregroundStyle(MarchStyle.parchment)
                                    .lineLimit(1).minimumScaleFactor(0.55)
                                    .shadow(color: MarchStyle.void, radius: 1, y: 2)
                                    .frame(maxWidth: width * 0.30)
                                    .accessibilityLabel("March")
                                    .accessibilityValue("\(game.run.meters)m")
                                    .accessibilityIdentifier("hud-march")
                                fireTrack
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if game.run.crossings.isEmpty {
                        CombatControls(move: game.move, jump: game.jump, strike: game.strike,
                                       cooldownReady: game.run.cooldownReady, simple: true, demo: game.run.demo,
                                       cue: game.run.cue)
                            .frame(height: min(84, max(66, height * 0.18)))
                    }
                }
                .padding(.horizontal, min(32, max(14, width * 0.027)))
                .padding(.vertical, 8)

                // Replace the pad entirely at a fork. iOS keeps existing touches
                // on their original views, so lifting a thumb can't pick a route.
                ForEach(game.run.crossings, id: \.self) { option in
                    crossing(option, in: geometry)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    private var fireTrack: some View {
        let last = game.run.fires == 0 ? 0 : Journey.fireMeters(game.run.fires)
        let next = Journey.fireMeters(game.run.fires + 1)
        let fraction = CGFloat(max(0, game.run.meters - last)) / CGFloat(next - last)
        return HStack(spacing: 3) {
            ZStack(alignment: .leading) {
                Rectangle().fill(MarchStyle.iron).frame(width: 72)
                Rectangle().fill(MarchStyle.bright).frame(width: 72 * min(1, fraction))
            }
            .frame(height: 3)
            Image(systemName: "flame.fill").font(.system(size: 11)).foregroundStyle(MarchStyle.gilt)
        }
        .shadow(color: MarchStyle.void, radius: 1, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next watchfire at \(next) meters")
        .accessibilityIdentifier("hud-fire")
    }

    private func charge(_ total: Int) -> some View {
        let powered = game.run.buffs.contains { $0.kind == .damage }
        let filled = total > 0 && total.isMultiple(of: 3) && powered ? 3 : total % 3
        return HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < filled ? "star.fill" : "star")
                    .foregroundStyle(index < filled ? MarchStyle.bright : MarchStyle.parchment)
            }
            Image(systemName: "arrow.right").foregroundStyle(MarchStyle.gilt)
            Image("Hud-damage").resizable().interpolation(.none).frame(width: 17, height: 17)
        }
        .font(.system(size: 12, weight: .bold))
        .shadow(color: MarchStyle.void, radius: 1, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stars collected")
        .accessibilityValue("\(total)")
        .accessibilityHint("Jump for stars. Every three boost damage and restore up to six health.")
        .accessibilityIdentifier("hud-stars")
    }

    @ViewBuilder private func crossing(_ option: Crossing, in geometry: GeometryProxy) -> some View {
        let layout = CrossingLayout(option, post: game.scene.crossingPost,
                                    scale: game.scene.size.height / 560,
                                    safeArea: geometry.frame(in: .global))
        let panel = layout.panel
        let height = panel.height
        // Let either the sign or the actual boat/beam select the crossing.
        // VoiceOver should encounter a single button per route.
        if let marker = layout.landmark {
            Color.clear
                .frame(width: marker.width, height: marker.height)
                .contentShape(Rectangle())
                .onTapGesture { game.cross(option) }
                .accessibilityHidden(true)
                .position(x: marker.midX, y: marker.midY)
        }
        let bonus: PickupKind? = game.run.firstFork ? option.bonus : nil
        let bannerRoute = game.scene.bannerRoute == option
        Button { game.cross(option) } label: {
            HStack(spacing: 5) {
                switch option {
                case .bridge: ProjectIcon(project: .bridge, built: true, size: height * 0.57)
                case .ferry: ProjectIcon(project: .ferry, built: true, size: height * 0.64)
                case .street:
                    Image(systemName: "arrow.right").font(.system(size: 24, weight: .bold))
                }
                VStack(spacing: 1) {
                    Text(option.rawValue.uppercased())
                        .font(MarchStyle.font(16, relativeTo: .headline))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let bonus {
                        Image("Hud-" + bonus.rawValue).resizable().interpolation(.none)
                            .frame(width: 20, height: 20)
                    }
                }
            }
            .foregroundStyle(MarchStyle.bright)
            .padding(.horizontal, 9)
            .frame(width: panel.width, height: height)
            .background { MarchPanel() }
            .overlay(alignment: .topTrailing) {
                if bannerRoute {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(MarchStyle.bright)
                        .shadow(color: MarchStyle.void, radius: 1, y: 2)
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue.capitalized)
        .accessibilityValue(bannerRoute ? "Banner route" : "")
        .accessibilityHint(game.run.firstFork ? option.bonusHint : "")
        .accessibilityIdentifier("crossing-" + option.rawValue)
        .position(x: panel.midX, y: panel.midY)
    }

    private var pauseButton: some View {
        Button { game.pause() } label: {
            HStack(spacing: game.simpleControls ? 5 : 3) {
                Rectangle().frame(width: game.simpleControls ? 4 : 3, height: game.simpleControls ? 17 : 13)
                Rectangle().frame(width: game.simpleControls ? 4 : 3, height: game.simpleControls ? 17 : 13)
            }
            .foregroundStyle(MarchStyle.parchment)
            .frame(width: game.simpleControls ? 46 : 34, height: game.simpleControls ? 46 : 32)
            .background(MarchStyle.iron)
            .border(game.simpleControls ? MarchStyle.gilt : MarchStyle.deep)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause")
        .accessibilityIdentifier("pause")
        #if DEBUG
        .modifier(HUDProbe(didRepeatSwing: game.scene.didRepeatSwing))
        #endif
    }

    private var manual: some View {
        GeometryReader { geometry in
            let width = min(276, max(210, geometry.size.width * 0.27))
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 6) {
                    // One plate keeps the bridge, landing spots and enemy tells in view.
                    VStack(alignment: .leading, spacing: 4) {
                        stats
                        if let total = game.run.stars { charge(total) }
                        if !game.run.route.isEmpty {
                            divider
                            VStack(alignment: .leading, spacing: 3) {
                                Text(game.run.route).foregroundStyle(MarchStyle.bright)
                                if !game.run.detail.isEmpty {
                                    Text(game.run.detail).foregroundStyle(MarchStyle.parchment)
                                }
                            }
                            .font(MarchStyle.font(11, relativeTo: .caption))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("route-progress")
                        } else if let feat = game.featTitle {
                            divider
                            HStack(spacing: 7) {
                                Diamond()
                                    .fill(game.featCompleted ? MarchStyle.bright : MarchStyle.deep)
                                    .frame(width: 8, height: 8)
                                Text(feat)
                                    .font(MarchStyle.font(11, relativeTo: .caption))
                                    .foregroundStyle(game.featCompleted ? MarchStyle.bright : MarchStyle.dim)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Feat, " + feat + (game.featCompleted ? ", complete" : ""))
                        }
                    }
                    .padding(.horizontal, 13).padding(.vertical, 11)
                    .frame(width: width)
                    .background { MarchPanel() }
                    Spacer(minLength: 0)
                    ForEach(game.run.buffs, id: \.kind) { buff in BuffTile(buff: buff) }
                    pauseButton
                }
                Spacer(minLength: 0)
                CombatControls(move: game.move, jump: game.jump, strike: game.strike,
                               cooldownReady: game.run.cooldownReady)
                    .frame(height: geometry.size.height < 360 ? 48 : 54)
                    .overlay {
                        // Leave the contact point visible on short screens, including the ferry.
                        let gap = geometry.size.width - 2 * (CombatPad.maxClusterWidth + 15)
                        if game.run.strikeHint && !game.isPractice && gap >= 128 {
                            Text("Hold Strike to swing")
                                .font(MarchStyle.font(12, relativeTo: .caption))
                                .foregroundStyle(MarchStyle.bright)
                                .multilineTextAlignment(.center)
                                .lineLimit(2).minimumScaleFactor(0.8)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(MarchStyle.void.opacity(0.86))
                                .frame(maxWidth: gap)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    private var divider: some View {
        ZStack {
            Rectangle().fill(MarchStyle.deep).frame(height: 1)
            Diamond().fill(MarchStyle.gilt).frame(width: 7, height: 5)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var stats: some View {
        VitalityGauge(health: game.run.health)
        ViewThatFits(in: .horizontal) {
            counters(stacked: false)
            counters(stacked: true)
        }
    }

    private func counters(stacked: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            stat("Valor", value: "\(game.run.score)", color: MarchStyle.gilt, stacked: stacked, alignment: .leading)
            Spacer(minLength: 8)
            stat("March", value: "\(game.run.meters)m", color: MarchStyle.parchment, stacked: stacked, alignment: .trailing)
        }
    }

    private func stat(_ name: String, value: String, color: Color, stacked: Bool, alignment: HorizontalAlignment) -> some View {
        let arrangement = stacked
            ? AnyLayout(VStackLayout(alignment: alignment, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
        return arrangement {
            Text(name.uppercased())
                .font(MarchStyle.font(11, relativeTo: .caption)).foregroundStyle(MarchStyle.dim)
            Text(value)
                .font(MarchStyle.font(17, relativeTo: .headline)).foregroundStyle(color)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityIdentifier("hud-" + name.lowercased())
    }
}

#if DEBUG
private struct HUDProbe: ViewModifier {
    let didRepeatSwing: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("-ui-test-hold") {
            content.accessibilityValue(didRepeatSwing ? "Repeated" : "Waiting")
        } else if ProcessInfo.processInfo.arguments.contains("-ui-test-font") {
            content.accessibilityValue(UIFont(name: MarchStyle.fontName, size: 12)?.fontName ?? "unregistered")
        } else {
            content
        }
    }
}
#endif

private struct VitalityGauge: View {
    let health: Int
    var simple = false

    var body: some View {
        let ratio = CGFloat(min(100, max(0, health))) / 100
        let tint = health > 60 ? MarchStyle.goodHealth : (health > 30 ? MarchStyle.midHealth : MarchStyle.lowHealth)
        VStack(spacing: 3) {
            if !simple {
                // Keep the number off the changing fill so it stays legible at any health.
                HStack {
                    Text("VITALITY")
                        .font(MarchStyle.font(11, relativeTo: .caption))
                        .foregroundStyle(MarchStyle.bright)
                    Spacer(minLength: 4)
                    Text("\(health) / 100")
                        .font(MarchStyle.font(13, relativeTo: .caption))
                        .foregroundStyle(health <= 30 ? MarchStyle.rune : MarchStyle.parchment)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    MarchStyle.emptyHealth
                    Rectangle().fill(tint).frame(width: geometry.size.width * ratio)
                    Rectangle().fill(MarchStyle.bright).frame(height: 1)
                }
            }
            .frame(height: simple ? 12 : 8)
            .padding(simple ? 2 : 1)
            .background(simple ? MarchStyle.gilt : MarchStyle.deep)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vitality")
        .accessibilityValue("\(health) / 100")
        .accessibilityIdentifier("hud-vitality")
    }
}

private struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
        }
    }
}

private struct BuffTile: View {
    let buff: BuffDisplay
    var compact = false

    private var accent: Color {
        switch buff.kind {
        case .speed: MarchStyle.rgb(90, 220, 240)
        case .damage: MarchStyle.rgb(255, 130, 80)
        case .shield: MarchStyle.rgb(150, 200, 255)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image("Hud-" + buff.kind.rawValue).resizable().interpolation(.none)
                .frame(width: compact ? 22 : 27, height: compact ? 22 : 27)
            if !compact {
                Text("\(buff.seconds)s")
                    .font(MarchStyle.font(10, relativeTo: .caption2))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(MarchStyle.parchment)
                    .padding(.horizontal, 3)
                    .background(MarchStyle.void)
                    .border(MarchStyle.deep)
            }
            GeometryReader { geometry in
                Rectangle().fill(accent)
                    .frame(width: geometry.size.width * CGFloat(buff.fillSteps) / 48)
            }
            .frame(height: 2).padding(.horizontal, 4)
        }
        .padding(.vertical, 4)
        .frame(width: compact ? 32 : 47)
        .background { Image("BuffSlot").resizable().interpolation(.none) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(buff.kind.rawValue.capitalized)
        .accessibilityValue("\(buff.seconds) seconds left")
        .accessibilityIdentifier("hud-buff-" + buff.kind.rawValue)
    }
}
