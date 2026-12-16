import KnightScrollCore
import SwiftUI

/// The same composition welcomes the player back after a run. The knight and
/// the two builders, rather than a quest log, show what has changed.
@MainActor
struct SimpleLanding: View {
    @ObservedObject var game: GameCoordinator
    let settings: () -> Void

    private var isTitle: Bool { game.phase == .title }
    private var isDrill: Bool { game.phase == .practiceResult }
    private var hasTown: Bool { game.kingdom.crewRescued || !isTitle }
    private var freezeStage: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-ui-test-stage")
        #else
        return false
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let floor = size.height * TownBackdrop.floorFraction
            let unit = min(1.6, size.height / 395)
            ZStack {
                TownBackdrop(kingdom: game.kingdom)
                if isTitle && game.bestMeters > 0 {
                    Label("\(game.bestMeters)m", systemImage: "crown.fill")
                        .font(MarchStyle.font(15, relativeTo: .caption))
                        .foregroundStyle(MarchStyle.bright)
                        .shadow(color: MarchStyle.void, radius: 1, y: 2)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(width: size.width * 0.21, alignment: .leading)
                        .position(x: 15 + size.width * 0.105, y: 29)
                        .accessibilityLabel("Best distance, \(game.bestMeters) meters")
                        .accessibilityIdentifier("best-distance")
                }
                heading
                    .frame(width: size.width * (isTitle ? 0.55 : 0.73), height: size.height * 0.36)
                    .position(x: size.width * 0.5, y: size.height * 0.21)
                foregroundActors(unit: unit, width: size.width, floor: floor)
                actions(unit: unit)
                    .position(x: size.width / 2, y: (floor + size.height) / 2)
                Button(action: settings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 23, weight: .bold))
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("settings")
                .position(x: size.width - 35, y: 34)
                .opacity(isTitle ? 1 : 0)
                .allowsHitTesting(isTitle)
                .accessibilityHidden(!isTitle)
            }
            .frame(width: size.width, height: size.height)
            .background(MarchStyle.iron.ignoresSafeArea())
        }
    }

    @ViewBuilder private var heading: some View {
        VStack(spacing: 7) {
            if isDrill {
                Text(game.run.defeat == nil ? "Nice!" : "Practice")
                    .font(MarchStyle.font(40, relativeTo: .largeTitle))
            } else {
                HStack(spacing: 9) {
                    if !isTitle && game.beatDistance {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 30, weight: .bold))
                            .accessibilityLabel("New distance record")
                            .accessibilityIdentifier("result-best")
                    }
                    Text(isTitle ? "KnightScroll" : "\(game.run.meters)m")
                }
                    .font(MarchStyle.font(52, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                if !isTitle {
                    HStack(spacing: 20) {
                        if let banner = game.scene.wonBanner {
                            CharterBanner(banner: banner, width: 75)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Won the " + banner.district.title + " " + banner.charter.title + " banner")
                                .accessibilityIdentifier("result-banner")
                        }
                        if game.gainedStars > 0 {
                            Label("+\(game.gainedStars)", systemImage: "star.fill")
                                .accessibilityLabel(game.gainedStars == 1 ? "Collected 1 star" : "Collected \(game.gainedStars) stars")
                                .accessibilityIdentifier("result-stars")
                        }
                        if game.gainedSeals > 0 {
                            Label("+\(game.gainedSeals)", systemImage: "seal.fill")
                                .accessibilityLabel(game.gainedSeals == 1 ? "Earned 1 seal" : "Earned \(game.gainedSeals) seals")
                                .accessibilityIdentifier("result-seals")
                        }
                        if game.gainedSupplies > 0 {
                            HStack {
                                TownSprite(name: "chest_closed").frame(width: 41, height: 32)
                                Text("+\(game.gainedSupplies)")
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(game.gainedSupplies == 1 ? "Earned 1 supply" : "Earned \(game.gainedSupplies) supplies")
                            .accessibilityIdentifier("result-supplies")
                        }
                    }
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.35)
        .font(MarchStyle.font(25)).foregroundStyle(MarchStyle.bright)
        .shadow(color: MarchStyle.void, radius: 1, y: 4)
    }

    private func foregroundActors(unit: CGFloat, width: CGFloat, floor: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            stageCompanion(.bridge)
            KnightPreview(outfit: game.showEffects ? game.kingdom.equipped : Outfit(),
                          rank: game.kingdom.moonsteelRank, onStage: true, still: freezeStage)
            stageCompanion(.ferry)
        }
        .frame(height: 104, alignment: .bottom)
        .scaleEffect(unit * 1.13, anchor: .bottom)
        .position(x: width / 2, y: floor - 52)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func stageCompanion(_ project: Project) -> some View {
        if game.kingdom.crewRescued {
            ResidentSprite(project: project)
        } else {
            // Skip the transparent final row so the torch base sits on the ground.
            TownSprite(name: "torch", crop: CGRect(x: 0, y: 0, width: 13, height: 40))
                .frame(width: 26, height: 80)
        }
    }

    private func actions(unit: CGFloat) -> some View {
        ZStack {
            Button {
                if isDrill { game.repeatPractice() } else { game.start() }
            } label: {
                Label(isTitle ? "Play" : "Again", systemImage: isTitle ? "play.fill" : "arrow.clockwise")
                    .font(MarchStyle.font(25, relativeTo: .title2))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: max(142, 165 * unit), height: max(48, 55 * unit))
            }
            .buttonStyle(MenuAction(prominent: true))
            .accessibilityIdentifier(isTitle ? "play" : "again")
            HStack {
                if hasTown {
                    Button { game.visitTown() } label: {
                        VStack(spacing: 2) {
                            ProjectIcon(project: .keep, built: true, size: 30)
                            Text("Town").font(MarchStyle.font(13))
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: 84, maxHeight: 66)
                        .overlay(alignment: .topTrailing) {
                            if game.kingdom.seals > 0 {
                                Image(systemName: "gift.fill").foregroundStyle(MarchStyle.bright)
                                    .offset(x: 10, y: -4)
                            }
                        }
                    }
                    .buttonStyle(MenuAction())
                    .accessibilityLabel(game.kingdom.seals > 0 ? "Town, gift ready" : "Town")
                    .accessibilityIdentifier("kingdom")
                }
                Spacer()
                if !isTitle {
                    Button(action: game.returnToTitle) {
                        Image(systemName: "house.fill").font(.title3)
                    }
                    .buttonStyle(MenuAction())
                    .accessibilityLabel("Home")
                    .accessibilityIdentifier("home")
                }
            }
            .padding(.horizontal, 14)
        }
    }
}

@MainActor
struct SimplePause: View {
    @ObservedObject var game: GameCoordinator
    @State private var settings = false

    var body: some View {
        if settings {
            SimpleSettings(game: game) { settings = false }
        } else {
            VStack(spacing: 14) {
                Button(action: game.resume) {
                    Label("Resume", systemImage: "play.fill").font(MarchStyle.font(22))
                        .frame(minWidth: 185, minHeight: 52)
                }
                .buttonStyle(MenuAction(prominent: true))
                .accessibilityIdentifier("resume")
                HStack(spacing: 12) {
                    Button(action: game.returnToTitle) {
                        Label("Home", systemImage: "house.fill")
                    }
                    .buttonStyle(MenuAction()).accessibilityIdentifier("home")
                    Button { settings = true } label: {
                        Image(systemName: "gearshape.fill").font(.title3)
                    }
                    .buttonStyle(MenuAction()).accessibilityLabel("Settings")
                    .accessibilityIdentifier("settings")
                }
            }
        }
    }
}

@MainActor
struct SimpleSettings: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void

    private var controls: some View {
        VStack(spacing: 2) {
            if game.canSwitchControls {
                Toggle("Auto-run", isOn: Binding(get: { game.simpleControls }, set: { game.setSimpleControls($0) }))
                    .frame(minHeight: 44).accessibilityIdentifier("simple-controls")
            }
            Toggle("Sounds", isOn: $game.soundEnabled)
                .frame(minHeight: 44).accessibilityIdentifier("game-sounds")
            Toggle("Haptics", isOn: $game.hapticsEnabled)
                .frame(minHeight: 44).accessibilityIdentifier("game-haptics")
            Toggle("Knight effects", isOn: $game.showEffects)
                .frame(minHeight: 44).accessibilityIdentifier("game-effects")
            if game.supportsHighRefresh {
                Toggle("120 FPS", isOn: $game.highRefreshEnabled)
                    .frame(minHeight: 44).accessibilityIdentifier("game-high-refresh")
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 10).padding(.horizontal, 22)
    }

    var body: some View {
        VStack(spacing: 7) {
            ViewThatFits(in: .vertical) {
                controls.fixedSize(horizontal: false, vertical: true)
                ScrollView { controls }
            }
            .frame(maxWidth: 360)
            .background { MarchPanel() }
            Button("Done", action: dismiss).buttonStyle(MenuAction(prominent: true))
                .accessibilityIdentifier("settings-done")
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
    }
}
