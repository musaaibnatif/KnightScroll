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

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let floor = size.height * 0.735
            let unit = min(1.6, size.height / 395)
            ZStack {
                backdrop
                Rectangle().fill(MarchStyle.iron)
                    .overlay(alignment: .top) {
                        Rectangle().fill(MarchStyle.dim.opacity(0.48)).frame(height: 3)
                    }
                    .frame(height: size.height - floor)
                    .position(x: size.width / 2, y: (floor + size.height) / 2)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
                heading
                    .frame(width: size.width * 0.73)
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

    private var backdrop: some View {
        GeometryReader { proxy in
            ZStack {
                MarchStyle.iron
                ForEach(["sky", "parallax_far", "parallax_mid", "parallax_near"], id: \.self) { layer in
                    if let image = TownPixels.image(layer, crop: nil) {
                        Image(uiImage: image).resizable().interpolation(.none)
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
                    }
                }
            }
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder private var heading: some View {
        VStack(spacing: 7) {
            if isDrill {
                Text(game.run.defeat == nil ? "Nice!" : "Practice")
                    .font(MarchStyle.font(40, relativeTo: .largeTitle))
            } else {
                Text(isTitle ? "KnightScroll" : "\(game.run.meters)m")
                    .font(MarchStyle.font(52, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                if !isTitle {
                    if game.gainedSeals > 0 {
                        Label("+\(game.gainedSeals)", systemImage: "seal.fill")
                            .accessibilityLabel("Earned \(game.gainedSeals) seals")
                    } else if game.gainedSupplies > 0 {
                        HStack {
                            TownSprite(name: "chest_closed").frame(width: 41, height: 32)
                            Text("+\(game.gainedSupplies)")
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Earned \(game.gainedSupplies) supplies")
                    }
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .font(MarchStyle.font(25)).foregroundStyle(MarchStyle.bright)
        .shadow(color: MarchStyle.void, radius: 1, y: 4)
    }

    private func foregroundActors(unit: CGFloat, width: CGFloat, floor: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            if game.kingdom.crewRescued {
                ResidentSprite(project: .bridge)
            } else {
                TownSprite(name: "torch").frame(width: 26, height: 82)
            }
            KnightPreview(outfit: game.showEffects ? game.kingdom.equipped : Outfit(),
                          rank: game.kingdom.moonsteelRank)
            if game.kingdom.crewRescued {
                ResidentSprite(project: .ferry)
            } else {
                TownSprite(name: "torch").frame(width: 26, height: 82)
            }
        }
        .frame(height: 104, alignment: .bottom)
        .scaleEffect(unit * 1.13, anchor: .bottom)
        .position(x: width / 2, y: floor - 52)
        .accessibilityHidden(true)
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
                        }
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

    var body: some View {
        VStack(spacing: 7) {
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
            }
            .padding(.vertical, 10).padding(.horizontal, 22)
            .frame(maxWidth: 360)
            .background { MarchPanel() }
            Button("Done", action: dismiss).buttonStyle(MenuAction(prominent: true))
                .accessibilityIdentifier("settings-done")
        }
    }
}
