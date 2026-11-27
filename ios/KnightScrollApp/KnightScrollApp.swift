import SpriteKit
import SwiftUI
import UIKit

@main
@MainActor
struct KnightScrollApp: App {
    @StateObject private var game = GameCoordinator()

    var body: some Scene {
        WindowGroup { GameScreen(game: game) }
    }
}

extension Color {
    static let iron = Color(red: 0.07, green: 0.085, blue: 0.10)
    static let ivory = Color(red: 0.96, green: 0.93, blue: 0.85)
    static let brass = Color(red: 0.97, green: 0.76, blue: 0.43)
}

private struct MenuAction: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(minHeight: 44)
            .padding(.horizontal, 18)
            .foregroundStyle(prominent ? Color.iron : .ivory)
            .background(prominent ? Color.brass : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.70 : 1)
    }
}

@MainActor
private struct GameScreen: View {
    @ObservedObject var game: GameCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.iron.ignoresSafeArea()
            GameCanvas(scene: game.scene)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            switch game.phase {
            case .title:
                TitleBackdrop().ignoresSafeArea().accessibilityHidden(true)
                menuPanel {
                    Text("KnightScroll").font(.system(.largeTitle, design: .serif).weight(.bold))
                    Text("Cross the ruins. Jump the gaps and watch for a skeleton’s raised blade.")
                        .font(.body).foregroundStyle(Color.ivory)
                    bests
                    HStack {
                        Button("Start run") { game.start() }.buttonStyle(MenuAction(prominent: true))
                            .accessibilityIdentifier("start-run")
                        Button("Settings") { showSettings = true }.buttonStyle(MenuAction())
                    }
                }
            case .playing:
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        metric("\(game.run.health)", icon: "heart.fill", name: "Health")
                        metric("\(game.run.meters) m", icon: "flag.fill", name: "Distance")
                        metric("\(game.run.score)", icon: "star.fill", name: "Score")
                        Spacer()
                        Button { game.pause() } label: {
                            Image(systemName: "pause.fill").frame(width: 44, height: 44)
                                .background(.black.opacity(0.75), in: Circle())
                        }
                        .accessibilityLabel("Pause")
                        .accessibilityIdentifier("pause")
                    }
                    Spacer()
                    CombatControls(move: game.move, jump: game.jump, attack: game.attack)
                        .frame(height: 60)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            case .paused:
                Color.iron.opacity(0.90).ignoresSafeArea()
                menuPanel {
                    Text("Paused").font(.largeTitle.bold())
                    Text("Distance \(game.run.meters) m   ·   Score \(game.run.score)")
                    HStack {
                        Button("Resume") { game.resume() }.buttonStyle(MenuAction(prominent: true))
                            .accessibilityIdentifier("resume")
                        Button("End run") { game.returnToTitle() }.buttonStyle(MenuAction())
                    }
                }
            case .result:
                Color.iron.opacity(0.92).ignoresSafeArea()
                menuPanel {
                    Text("Run ended").font(.system(.title, design: .serif).bold())
                    if let reason = game.run.defeat { Text(reason).foregroundStyle(Color.brass) }
                    Text("\(game.run.meters) m   ·   \(game.run.score) points").font(.title3.weight(.semibold))
                    bests
                    if game.improvedBest { Text("New personal best").foregroundStyle(Color.brass) }
                    ViewThatFits(in: .horizontal) {
                        HStack { resultButtons }
                        VStack(alignment: .leading) { resultButtons }
                    }
                    if game.playtestEnabled {
                        if game.feedbackGiven {
                            Text("Feedback saved.").font(.footnote)
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) { feedbackPrompt }
                                VStack(alignment: .leading) { feedbackPrompt }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(Color.ivory)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .onChange(of: scenePhase) { _, next in game.handle(next) }
        .sheet(isPresented: $showSettings) { PlaytestSettings(game: game) }
    }

    private var bests: some View {
        Text("Personal bests   \(game.bestMeters) m   ·   \(game.bestScore) points")
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.brass)
    }

    @ViewBuilder private var resultButtons: some View {
        Button("Retry same route") { game.start(reuseRoute: true) }.buttonStyle(MenuAction(prominent: true))
        Button("New route") { game.start() }.buttonStyle(MenuAction())
        Button("Menu") { game.returnToTitle() }.buttonStyle(MenuAction())
    }

    @ViewBuilder private var feedbackPrompt: some View {
        Text("Was it clear what ended your run?").font(.subheadline)
        HStack(spacing: 8) {
            Button("Yes") { game.feedback(understood: true) }.buttonStyle(MenuAction())
            Button("No") { game.feedback(understood: false) }.buttonStyle(MenuAction())
        }
    }

    private func metric(_ value: String, icon: String, name: String) -> some View {
        Label(value, systemImage: icon)
            .font(.subheadline.bold().monospacedDigit())
            .padding(.horizontal, 10).frame(minHeight: 34)
            .background(.black.opacity(0.75), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityIdentifier("hud-" + name.lowercased())
    }

    private func menuPanel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let menuContent = content()
        return GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { menuContent }
                    .frame(maxWidth: 570, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .leading)
            }
            .scrollIndicators(.hidden)
        }
    }
}

@MainActor
private struct GameCanvas: UIViewRepresentable {
    let scene: GameScene

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.backgroundColor = UIColor(Color.iron)
        view.preferredFramesPerSecond = 60
        view.isUserInteractionEnabled = false
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ view: SKView, context: Context) {}
}

private struct TitleBackdrop: View {
    private static let layers: [UIImage] = ["sky", "parallax_far", "parallax_mid", "parallax_near"].compactMap {
        guard let url = Bundle.main.url(forResource: $0, withExtension: "png", subdirectory: "GameAssets") else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.iron
                ForEach(Self.layers.indices, id: \.self) { index in
                    Image(uiImage: Self.layers[index])
                        .resizable().interpolation(.none)
                        .scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped()
                }
                LinearGradient(colors: [.iron.opacity(0.97), .iron.opacity(0.90), .iron.opacity(0.32)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}

@MainActor
private struct PlaytestSettings: View {
    @ObservedObject var game: GameCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var export: String?
    @State private var showExportError = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Join the local playtest", isOn: Binding(
                        get: { game.playtestEnabled },
                        set: { game.setPlaytest($0); export = nil }
                    ))
                } footer: {
                    Text("Try one of two opening encounters. Run, replay, return and feedback counts stay on this device unless you share them. Turning this off erases the playtest data.")
                }
                if game.playtestEnabled {
                    Section {
                        if let export {
                            ShareLink(item: export) { Label("Share playtest summary", systemImage: "square.and.arrow.up") }
                        } else {
                            Button("Prepare playtest summary") {
                                do { export = try game.exportPlaytest() }
                                catch { showExportError = true }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Couldn’t prepare the summary", isPresented: $showExportError) { Button("OK") {} }
        }
        .preferredColorScheme(.dark)
    }
}
