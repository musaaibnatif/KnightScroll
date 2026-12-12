import KnightScrollCore
import SwiftUI
import UIKit

@MainActor
struct MarchHUD: View {
    @ObservedObject var game: GameCoordinator

    var body: some View {
        GeometryReader { geometry in
            let width = min(290, max(204, geometry.size.width * 0.30))
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        stats
                        if !game.run.route.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(game.run.route).foregroundStyle(MarchStyle.bright)
                                if !game.run.detail.isEmpty {
                                    Text(game.run.detail).foregroundStyle(MarchStyle.parchment)
                                }
                            }
                            .font(MarchStyle.font(10, relativeTo: .caption))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background { MarchPanel() }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("route-progress")
                        } else if let feat = game.featTitle {
                            HStack(spacing: 7) {
                                Diamond()
                                    .fill(game.featCompleted ? MarchStyle.bright : MarchStyle.deep)
                                    .frame(width: 8, height: 8)
                                Text(feat)
                                    .font(MarchStyle.font(11, relativeTo: .caption))
                                    .foregroundStyle(game.featCompleted ? MarchStyle.bright : MarchStyle.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background { MarchPanel() }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Feat, " + feat + (game.featCompleted ? ", complete" : ""))
                        }
                    }
                    .frame(width: width)
                    Spacer(minLength: 0)
                    ForEach(game.run.buffs, id: \.kind) { buff in BuffTile(buff: buff) }
                    Button { game.pause() } label: {
                        HStack(spacing: 3) {
                            Rectangle().frame(width: 3, height: 13)
                            Rectangle().frame(width: 3, height: 13)
                        }
                        .foregroundStyle(MarchStyle.parchment)
                        .frame(width: 34, height: 32)
                        .background(MarchStyle.iron)
                        .border(MarchStyle.deep)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pause")
                    .accessibilityIdentifier("pause")
                    #if DEBUG
                    .modifier(FontProbe())
                    #endif
                }
                Spacer(minLength: 0)
                if game.run.strikeHint {
                    Text("Watch the raised blade. Hold Strike to swing.")
                        .font(MarchStyle.font(12, relativeTo: .caption))
                        .foregroundStyle(MarchStyle.bright)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(MarchStyle.void.opacity(0.86))
                        .allowsHitTesting(false)
                }
                CombatControls(move: game.move, jump: game.jump, strike: game.strike,
                               cooldownReady: game.run.cooldownReady)
                    .frame(height: geometry.size.height < 360 ? 48 : 54)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
        }
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("VITALITY")
                .font(MarchStyle.font(11, relativeTo: .caption))
                .foregroundStyle(MarchStyle.bright)
                .accessibilityHidden(true)
            VitalityGauge(health: game.run.health)
            ZStack {
                Rectangle().fill(MarchStyle.deep).frame(height: 1)
                Diamond().fill(MarchStyle.gilt).frame(width: 7, height: 5)
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            HStack(alignment: .top) {
                stat("Valor", value: "\(game.run.score)", alignment: .leading, color: MarchStyle.gilt, size: 22)
                Spacer(minLength: 4)
                stat("March", value: "\(game.run.meters)m", alignment: .trailing, color: MarchStyle.parchment, size: 17)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .background { MarchPanel() }
    }

    private func stat(_ name: String, value: String, alignment: HorizontalAlignment, color: Color, size: CGFloat) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name.uppercased())
                .font(MarchStyle.font(10, relativeTo: .caption2)).foregroundStyle(MarchStyle.quiet)
            Text(value).font(MarchStyle.font(size, relativeTo: .headline)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityIdentifier("hud-" + name.lowercased())
    }
}

#if DEBUG
private struct FontProbe: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("-ui-test-font") {
            content.accessibilityValue(UIFont(name: MarchStyle.fontName, size: 12)?.fontName ?? "unregistered")
        } else {
            content
        }
    }
}
#endif

private struct VitalityGauge: View {
    let health: Int
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 15

    var body: some View {
        let ratio = CGFloat(min(100, max(0, health))) / 100
        let tint = health > 60 ? MarchStyle.goodHealth : (health > 30 ? MarchStyle.midHealth : MarchStyle.lowHealth)
        ZStack {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    MarchStyle.emptyHealth
                    Rectangle().fill(tint).frame(width: geometry.size.width * ratio)
                    Rectangle().fill(MarchStyle.bright).frame(height: 1)
                }
            }
            Text("\(health) / 100")
                .font(MarchStyle.font(11, relativeTo: .caption))
                .foregroundStyle(MarchStyle.parchment)
                .shadow(color: MarchStyle.void, radius: 0, x: 1, y: 1)
        }
        .frame(height: height)
        .padding(1).background(MarchStyle.deep)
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
                .frame(width: 27, height: 27)
            Text("\(buff.seconds)s")
                .font(MarchStyle.font(10, relativeTo: .caption2))
                .foregroundStyle(MarchStyle.parchment)
                .padding(.horizontal, 3)
                .background(MarchStyle.void)
                .border(MarchStyle.deep)
            GeometryReader { geometry in
                Rectangle().fill(accent)
                    .frame(width: geometry.size.width * CGFloat(buff.fillSteps) / 48)
            }
            .frame(height: 2).padding(.horizontal, 4)
        }
        .padding(.vertical, 4)
        .frame(width: 47)
        .background { Image("BuffSlot").resizable().interpolation(.none) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(buff.kind.rawValue.capitalized)
        .accessibilityValue("\(buff.seconds) seconds left")
        .accessibilityIdentifier("hud-buff-" + buff.kind.rawValue)
    }
}
