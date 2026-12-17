import KnightScrollCore
import SpriteKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
@MainActor
struct KnightScrollApp: App {
    @StateObject private var game = GameCoordinator()

    #if DEBUG
    init() {
        if CommandLine.arguments.contains("-profile-launch") { LaunchClock.begin() }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-test-alignment") {
                AlignmentSheet()
            } else {
                GameScreen(game: game)
            }
            #else
            GameScreen(game: game)
            #endif
        }
    }
}

#if DEBUG
/// Opt-in diagnostics only. Measure the app itself on a monotonic clock,
/// independently of simulator boot, debugger attachment and screenshot tools.
@MainActor
private final class LaunchClock: NSObject {
    private static var pending: LaunchClock?
    private let start = ContinuousClock.now
    private var refreshes = 0

    static func begin() {
        let clock = LaunchClock()
        pending = clock
        clock.mark("App init")
    }

    static func titleAppeared() {
        guard let clock = pending else { return }
        pending = nil
        clock.mark("Title onAppear")
        // The display link retains its target until the second callback.
        let link = CADisplayLink(target: clock, selector: #selector(LaunchClock.refreshed(_:)))
        link.add(to: .main, forMode: .common)
    }

    @objc private func refreshed(_ link: CADisplayLink) {
        refreshes += 1
        guard refreshes == 2 else { return }
        link.invalidate()
        mark("Second display callback")
    }

    private func mark(_ stage: String) {
        let elapsed = start.duration(to: .now)
        let message = "KnightScroll clock | \(stage) | \(elapsed) | \(Date().timeIntervalSince1970)\n"
        try? FileHandle.standardOutput.write(contentsOf: Data(message.utf8))
    }
}

/// Each pair has the same 148 × 104 viewport and fixed pose. No timeline or camera drift.
@MainActor
private struct AlignmentSheet: View {
    @State private var rendered = Set<Int>()

    var body: some View {
        VStack(spacing: 8) {
            Text("Swing alignment")
                .font(MarchStyle.font(15))
                .accessibilityIdentifier(rendered.count == 4 ? "alignment-ready" : "alignment-loading")
            row(theme: .frost, facing: 1)
            row(theme: .sun, facing: -1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
    }

    private func row(theme: CosmeticTheme, facing: Int) -> some View {
        HStack(spacing: 16) {
            ForEach(1...2, id: \.self) { frame in
                VStack(spacing: 3) {
                    Text("\(theme.title) / \(frame == 1 ? "High" : "Low") / Gameplay / Armory")
                        .font(.system(size: 13, weight: .medium))
                    HStack(spacing: 0) {
                        AlignmentCanvas(frame: frame, facing: facing, theme: theme) {
                            rendered.insert(frame * facing)
                        }
                        .frame(width: 148, height: 104)
                        AlignmentPreview(frame: frame, facing: facing, theme: theme)
                            .frame(width: 148, height: 104)
                            .background(Color(red: 0.05, green: 0.08, blue: 0.13))
                    }
                }
            }
        }
    }
}

@MainActor
private struct AlignmentCanvas: UIViewRepresentable {
    let frame: Int
    let facing: Int
    let theme: CosmeticTheme
    let didRender: () -> Void

    func makeUIView(context: Context) -> SKView {
        let view = SKView(frame: CGRect(x: 0, y: 0, width: 148, height: 104))
        view.ignoresSiblingOrder = true
        let scene = alignmentScene(frame: frame, facing: facing, theme: theme)
        // Advance on SpriteKit's own clock so an attached but still blank SKView is never ready.
        scene.run(.sequence([.wait(forDuration: 0.1), .run(didRender)]))
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ view: SKView, context: Context) {}
}
#endif

// Keep the original square, gilt-edged keys. Invert the main action for contrast.
struct MenuAction: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let face = prominent
            ? (configuration.isPressed ? MarchStyle.gilt : MarchStyle.bright)
            : (configuration.isPressed ? MarchStyle.stone : MarchStyle.iron)
        return configuration.label
            .font(MarchStyle.font(14, relativeTo: .headline))
            .foregroundStyle(prominent ? MarchStyle.void : MarchStyle.parchment)
            .padding(.horizontal, 13).padding(.vertical, 4)
            .frame(minWidth: 44, minHeight: 44)
            .background(face)
            .overlay { Rectangle().strokeBorder(prominent ? MarchStyle.gilt : MarchStyle.deep) }
            .overlay(alignment: .top) {
                Rectangle().fill(prominent ? MarchStyle.parchment : MarchStyle.gilt)
                    .frame(height: 1).padding(.horizontal, 2).padding(.top, 1)
            }
            .opacity(enabled ? 1 : 0.6)
            .contentShape(Rectangle())
    }
}

private struct CenteredMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 10) { content }
                    .frame(maxWidth: 610)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

@MainActor
private struct GameScreen: View {
    @ObservedObject var game: GameCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    var body: some View {
        ZStack {
            MarchStyle.void.ignoresSafeArea()
            GameCanvas(game: game, scene: game.loadedScene,
                       active: scenePhase == .active && game.phase == .playing
                       && game.run.crossings.isEmpty && !game.adBusy, highRefresh: game.highRefreshEnabled)
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            if game.phase == .title && (showSettings || !game.simpleControls) {
                TownBackdrop(kingdom: game.kingdom)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }

            if showSettings && game.phase == .title {
                MarchStyle.void.opacity(0.72).ignoresSafeArea()
                if !game.simpleControls && game.hasStudySettings {
                    PlaytestSettings(game: game) { showSettings = false }
                } else {
                    SimpleSettings(game: game) { showSettings = false }
                }
            } else if game.simpleControls {
                simpleScreen
            } else {
                classicScreen
            }
        }
        .font(MarchStyle.font(14))
        .multilineTextAlignment(.center)
        .foregroundStyle(MarchStyle.parchment)
        .tint(MarchStyle.bright)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .onAppear {
            #if DEBUG
            if game.phase == .title { LaunchClock.titleAppeared() }
            #endif
            game.enableAdChoices()
        }
        .onChange(of: scenePhase) { _, next in game.handle(next) }
    }

    @ViewBuilder private var simpleScreen: some View {
        switch game.phase {
        case .title, .practiceResult, .result:
            SimpleLanding(game: game) { showSettings = true }
        case .playing:
            MarchHUD(game: game)
        case .paused:
            MarchStyle.void.opacity(0.66).ignoresSafeArea()
            SimplePause(game: game)
        case .town:
            SimpleTown(game: game, dismiss: game.leaveTown)
        case .watchfire:
            // Automatic resolution normally happens in the same tick.
            WatchfireView(game: game)
        }
    }

    @ViewBuilder private var classicScreen: some View {
        switch game.phase {
        case .title:
            MarchStyle.void.opacity(0.42).ignoresSafeArea()
            CenteredMenu { titlePanel }
                .onAppear { game.enableAdChoices() }
        case .town:
            GreywatchView(game: game, dismiss: game.leaveTown)
        case .watchfire:
            WatchfireView(game: game)
        case .practiceResult:
            MarchStyle.void.opacity(0.78).ignoresSafeArea()
            CenteredMenu {
                Text(game.run.defeat == nil ? "DRILL COMPLETE" : "TRY THE DRILL AGAIN")
                    .font(MarchStyle.font(25, relativeTo: .title))
                Text("Practice leaves your scores, supplies and fires unchanged.")
                    .foregroundStyle(MarchStyle.dim)
                HStack {
                    Button("Again") { game.repeatPractice() }.buttonStyle(MenuAction())
                    Button("Kingdom") { game.visitTown() }.buttonStyle(MenuAction(prominent: true))
                    Button("Menu") { game.returnToTitle() }.buttonStyle(MenuAction())
                }
            }
        case .playing:
            MarchHUD(game: game)
        case .paused:
            MarchHUD(game: game).allowsHitTesting(false).accessibilityHidden(true)
            MarchStyle.void.opacity(160.0 / 255).ignoresSafeArea()
            CenteredMenu { pausePanel }
        case .result:
            MarchStyle.void.opacity(200.0 / 255).ignoresSafeArea()
            VStack(spacing: 0) {
                CenteredMenu {
                    Text("YOU HAVE FALLEN").font(MarchStyle.font(31, relativeTo: .largeTitle))
                        .foregroundStyle(MarchStyle.rune)
                        .accessibilityAddTraits(.isHeader)
                    if let reason = game.run.defeat { Text(reason).accessibilityIdentifier("defeat-reason") }
                    resultCard
                    if !game.playtestEnabled && !returnPrompt.isEmpty {
                        Text(returnPrompt).foregroundStyle(MarchStyle.bright)
                            .accessibilityIdentifier("return-prompt")
                    }
                    if game.canWatchRevive {
                        Button("Watch ad / Revive with 50 Vitality") { game.watchRevive() }
                            .buttonStyle(MenuAction())
                            .disabled(game.adBusy)
                            .accessibilityIdentifier("reward-revive")
                            .accessibilityHint("Available once per march.")
                            .onAppear { game.sawAdOffer(.revive) }
                    }
                    adNotice
                    if let title = game.featTitle { feat(title) }
                    if game.playtestEnabled { PlaytestFeedback(game: game) }
                }
                // Retry stays in place while a long summary or survey scrolls.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) { resultButtons }.fixedSize()
                    ScrollView(.horizontal) { HStack(spacing: 9) { resultButtons }.fixedSize() }
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
            }
        }
    }

    private var titlePanel: some View {
        VStack(spacing: 8) {
            Text("KNIGHTSCROLL").font(MarchStyle.font(34, relativeTo: .largeTitle))
                .lineLimit(1).minimumScaleFactor(0.65)
                .accessibilityLabel("KnightScroll").accessibilityAddTraits(.isHeader)
            Text("ENDLESS MARCH").font(MarchStyle.font(13, relativeTo: .headline))
                .tracking(2).foregroundStyle(MarchStyle.gilt)
                .accessibilityLabel("Endless March").accessibilityAddTraits(.isHeader)
            if !game.playtestEnabled {
                Button { game.visitTown() } label: { GatePanorama(kingdom: game.kingdom) }
                    .buttonStyle(.plain).accessibilityIdentifier("gate-panorama")
                    .accessibilityHint("Visit the kingdom.")
                Text(gatePrompt)
                    .font(MarchStyle.font(13, relativeTo: .subheadline))
                    .foregroundStyle(MarchStyle.bright)
            }
            if game.bestMeters == 0 && game.bestScore == 0 && !game.playtestEnabled {
                Text("Hold Right to move. Hold Strike to swing.")
                    .font(MarchStyle.font(12, relativeTo: .subheadline))
                    .foregroundStyle(MarchStyle.dim)
            } else {
                bests
            }
            if game.playtestEnabled, let title = game.featTitle { feat(title) }
            HStack(spacing: 8) {
                if !game.playtestEnabled {
                    Button("Kingdom") { game.visitTown() }.buttonStyle(MenuAction())
                        .accessibilityIdentifier("kingdom")
                }
                Button { game.start() } label: { Text("Play").frame(minWidth: 82) }
                    .buttonStyle(MenuAction(prominent: true))
                    .accessibilityIdentifier("start-run")
                Button("Settings") { showSettings = true }.buttonStyle(MenuAction())
            }
            if game.canWatchSupplies {
                Button("Watch ad / Start with 10s Shield") { game.watchSupplies() }
                    .buttonStyle(MenuAction())
                    .disabled(game.adBusy)
                    .accessibilityIdentifier("reward-supplies")
                    .onAppear { game.sawAdOffer(.supplies) }
            }
            adNotice
        }
        .padding(.horizontal, 18).padding(.vertical, 15)
        .background { MarchPanel() }
    }

    @ViewBuilder private var adNotice: some View {
        if let notice = game.adNotice {
            Text(notice).font(MarchStyle.font(12, relativeTo: .footnote))
                .foregroundStyle(MarchStyle.dim)
                .accessibilityIdentifier("ad-notice")
        }
    }

    private var gatePrompt: String {
        let town = game.kingdom
        if !town.crewRescued { return "Rescue Mara and Ivo at 25m" }
        if town.projects.isEmpty { return "Kingdom  /  Build the bridge or ferry" }
        if town.seals > 0 { return "Armory  /  \(town.seals) " + (town.seals == 1 ? "Forge Seal" : "Forge Seals") }
        let purpose = game.selectedCharter?.title ?? "Free march"
        if town.projects.contains(.keep) {
            return "\(game.selectedDistrict.title)  /  \(purpose)  /  \(town.banners.count) of 6 banners"
        }
        let stock = town.supplies == 1 ? "1 supply" : "\(town.supplies) supplies"
        return "\(game.selectedDistrict.title)  /  \(purpose)  /  \(stock)"
    }

    private var returnPrompt: String {
        if game.gateChanged { return "March from gate to use your new buildings." }
        if game.kingdom.crewRescued && game.kingdom.projects.isEmpty {
            return "Mara and Ivo are home. Build a crossing in Kingdom."
        }
        return game.homecoming
    }

    private var pausePanel: some View {
        VStack(spacing: 12) {
            Text("PAUSED").font(MarchStyle.font(30, relativeTo: .largeTitle))
                .accessibilityLabel("Paused").accessibilityAddTraits(.isHeader)
            if !game.run.route.isEmpty {
                Text(game.run.route).foregroundStyle(MarchStyle.gilt)
                if !game.run.detail.isEmpty { Text(game.run.detail) }
            }
            if !game.isPractice, let title = game.featTitle { feat(title) }
            if !game.playtestEnabled {
                Text("To break a guard, slide from Jump to Strike as you fall.")
                    .font(MarchStyle.font(12, relativeTo: .subheadline))
                    .foregroundStyle(MarchStyle.dim)
            }
            if !game.run.buffs.isEmpty {
                Text(game.run.buffs.map { "\($0.kind.rawValue.capitalized) \($0.seconds)s" }.joined(separator: "   /   "))
                    .foregroundStyle(MarchStyle.goodHealth)
            }
            HStack(spacing: 12) {
                Button("Resume") { game.resume() }
                    .buttonStyle(MenuAction(prominent: true))
                    .accessibilityIdentifier("resume")
                Button("End run") { game.returnToTitle() }.buttonStyle(MenuAction())
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .background { MarchPanel() }
    }

    private var resultCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                scoreColumn("VALOR", "\(game.run.score)", color: MarchStyle.gilt)
                Rectangle().fill(MarchStyle.deep).frame(width: 1).padding(.vertical, 3)
                scoreColumn("FOES SLAIN", "\(game.run.kills)", color: MarchStyle.parchment)
                Rectangle().fill(MarchStyle.deep).frame(width: 1).padding(.vertical, 3)
                scoreColumn("MARCH", "\(game.run.meters)m", color: MarchStyle.parchment)
            }
            .fixedSize(horizontal: false, vertical: true)
            if game.improvedBest {
                Text("NEW PERSONAL BEST").foregroundStyle(MarchStyle.bright)
            }
            bests
        }
        .padding(.vertical, 14).padding(.horizontal, 12)
        .frame(maxWidth: 440)
        .background { MarchPanel() }
    }

    private func scoreColumn(_ name: String, _ value: String, color: Color) -> some View {
        VStack(spacing: 5) {
            Text(name).font(MarchStyle.font(11, relativeTo: .caption)).foregroundStyle(MarchStyle.dim)
            Text(value).font(MarchStyle.font(24, relativeTo: .title)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var bests: some View {
        Text("Best march \(game.bestMeters)m   |   Best Valor \(game.bestScore)")
            .font(MarchStyle.font(12, relativeTo: .subheadline)).foregroundStyle(MarchStyle.dim)
    }

    private func feat(_ title: String) -> some View {
        let state = game.featCompleted ? "Feat complete" : "Feat"
        let count = game.featsEarned == 0 ? "" : "   |   \(game.featsEarned) earned"
        return Text("\(state): \(title)\(count)")
            .font(MarchStyle.font(12, relativeTo: .subheadline)).foregroundStyle(MarchStyle.gilt)
    }

    @ViewBuilder private var resultButtons: some View {
        if !game.playtestEnabled {
            Button("Kingdom") { game.visitTown() }.buttonStyle(MenuAction())
                .accessibilityIdentifier("result-kingdom")
        }
        Button { game.start(reuseRoute: true) } label: {
            VStack(spacing: 2) {
                Text("Retry")
                Text(game.gateChanged && !game.playtestEnabled ? "Previous layout" : "Same road")
                    .font(MarchStyle.font(10, relativeTo: .caption)).foregroundStyle(MarchStyle.dim)
            }
        }
        .buttonStyle(MenuAction()).accessibilityLabel("Retry same route")
        Button { game.start() } label: {
            VStack(spacing: 2) {
                Text("March from gate")
                if !game.playtestEnabled {
                    Text("New road").font(MarchStyle.font(10, relativeTo: .caption))
                }
            }
        }
        .buttonStyle(MenuAction(prominent: true))
        .accessibilityLabel("March from gate")
        .accessibilityHint(game.playtestEnabled ? "Start a fresh march." : "Start a new road with the latest kingdom changes.")
        .accessibilityIdentifier("new-march")
        Button("Menu") { game.returnToTitle() }.buttonStyle(MenuAction())
    }
}

@MainActor
private struct GameCanvas: UIViewRepresentable {
    let game: GameCoordinator
    let scene: GameScene?
    let active: Bool
    let highRefresh: Bool

    func makeUIView(context: Context) -> RoadHost {
        let view = RoadHost(frame: .zero)
        view.game = game
        view.backgroundColor = UIColor(MarchStyle.void)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: RoadHost, context: Context) {
        view.configure(scene: scene, active: active, highRefresh: highRefresh)
    }
}

/// A plain view can read the actual display for Settings without starting
/// SpriteKit or creating a Metal surface. Keep the first SKView for retries.
@MainActor
private final class RoadHost: UIView {
    weak var game: GameCoordinator?
    private var renderer: SKView?
    private var highRefresh = false
    private var active = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.removeObserver(self, name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        guard window != nil else { renderer?.isPaused = true; return }
        renderer?.isPaused = !active
        center.addObserver(self, selector: #selector(budgetChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(budgetChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        budgetChanged()
    }

    @objc private nonisolated func budgetChanged() {
        Task { @MainActor [weak self] in
            guard let self, let screen = self.window?.screen else { return }
            let supported = screen.maximumFramesPerSecond >= 120
            if self.game?.supportsHighRefresh != supported { self.game?.supportsHighRefresh = supported }
            self.applyRate()
        }
    }

    func configure(scene: GameScene?, active: Bool, highRefresh: Bool) {
        let changed = self.highRefresh != highRefresh || self.active != active
        self.highRefresh = highRefresh
        self.active = active
        guard let scene else { return }
        let shouldPause = !active || window == nil
        if let renderer {
            guard changed || renderer.isPaused != shouldPause else { return }
            renderer.isPaused = shouldPause
        } else {
            let view = SKView(frame: bounds)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.backgroundColor = backgroundColor
            view.isUserInteractionEnabled = false
            renderer = view
            addSubview(view)
            view.presentScene(scene)
            view.isPaused = shouldPause
        }
        applyRate()
    }

    private func applyRate() {
        guard let renderer else { return }
        let system = ProcessInfo.processInfo
        let rate = DisplayRate.requested(highRefresh: highRefresh && !renderer.isPaused,
                                         maximum: window?.screen.maximumFramesPerSecond ?? 60,
                                         lowPower: system.isLowPowerModeEnabled,
                                         thermalPressure: system.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
        if renderer.preferredFramesPerSecond != rate { renderer.preferredFramesPerSecond = rate }
    }
}

@MainActor
private struct PlaytestFeedback: View {
    @ObservedObject var game: GameCoordinator

    var body: some View {
        VStack(spacing: 6) {
            if !game.feedbackGiven {
                Text("Was it clear what ended this march?")
                HStack {
                    Button("Yes") { game.feedback(understood: true) }.buttonStyle(MenuAction())
                    Button("No") { game.feedback(understood: false) }.buttonStyle(MenuAction())
                }
            }
            if !game.frustrationGiven {
                Text("How frustrating was this march?")
                Text("1 = not at all, 5 = extremely")
                    .font(MarchStyle.font(11, relativeTo: .caption)).foregroundStyle(MarchStyle.dim)
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { rating in
                        Button("\(rating)") { game.recordFrustration(rating) }
                            .buttonStyle(MenuAction())
                            .accessibilityLabel("Frustration, \(rating) of 5")
                    }
                }
            }
            if game.feedbackGiven && game.frustrationGiven { Text("Feedback saved.") }
        }
        .padding(12)
        .background { MarchPanel() }
    }
}

private struct ReportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    init(_ json: String) { data = Data(json.utf8) }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = contents
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
private struct PlaytestSettings: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var selectedStudy: PlaytestStudy = .routeOrder
    @State private var report: ReportFile?
    @State private var reportName = "KnightScroll-playtest"
    @State private var exporting = false
    @State private var showExportError = false
    @State private var confirmWithdraw = false
    @State private var confirmLegacyErase = false
    @State private var confirmAdErase = false
    @State private var copiedAdID: String?

    private static let sdkDisclosure = URL(string: "https://developers.google.com/admob/ios/privacy/data-disclosure")!

    var body: some View {
        VStack(spacing: 0) {
            CenteredMenu {
                VStack(spacing: 9) {
                    Text("SETTINGS").font(MarchStyle.font(27, relativeTo: .title))
                        .accessibilityLabel("Settings").accessibilityAddTraits(.isHeader)
                    if game.canSwitchControls {
                        Toggle("Auto-run", isOn: Binding(get: { game.simpleControls }, set: { game.setSimpleControls($0) }))
                            .frame(minHeight: 44).padding(.horizontal, 8).accessibilityIdentifier("simple-controls")
                    }
                    if game.supportsHighRefresh {
                        Toggle("120 FPS", isOn: $game.highRefreshEnabled)
                            .frame(minHeight: 44).padding(.horizontal, 8).accessibilityIdentifier("game-high-refresh")
                    }
                    Toggle("Knight effects", isOn: $game.showEffects)
                        .frame(minHeight: 44).padding(.horizontal, 8)
                    HStack(spacing: 24) {
                        Toggle("Sounds", isOn: $game.soundEnabled).accessibilityIdentifier("game-sounds")
                        Toggle("Haptics", isOn: $game.hapticsEnabled).accessibilityIdentifier("game-haptics")
                    }
                    .frame(minHeight: 44).padding(.horizontal, 8)
                    Text("Local playtest").foregroundStyle(MarchStyle.gilt).accessibilityAddTraits(.isHeader)
                    if game.study != nil || game.experiment != nil {
                        Text("Enrolled in " + enrolledName).foregroundStyle(MarchStyle.dim)
                        Button("Export playtest report") { export(legacy: false) }.buttonStyle(MenuAction())
                        Button("Leave playtest") { confirmWithdraw = true }.buttonStyle(MenuAction())
                    } else {
                        Picker("Study", selection: $selectedStudy) {
                            Text("Encounter order").tag(PlaytestStudy.routeOrder)
                            Text("Run feats").tag(PlaytestStudy.feat)
                        }
                        .pickerStyle(.menu)
                        .frame(minHeight: 44)
                        Text("Run counts, returns and optional feedback stay on this device. Export a report to share them.")
                            .font(MarchStyle.font(12, relativeTo: .footnote)).foregroundStyle(MarchStyle.dim)
                        Text("The original playtest uses the classic road while enrolled.")
                            .font(MarchStyle.font(11, relativeTo: .caption))
                        Button("Join playtest") { game.enroll(in: selectedStudy) }.buttonStyle(MenuAction())
                        if game.kingdom.openings == 0 {
                            Text("Greywatch studies").foregroundStyle(MarchStyle.gilt)
                            Text("Test a chosen or assigned first repair, or compare draws with direct picks. Assignment is random. Marches, early exits, menu time and returns stay on this device unless exported. Leaving erases the study and keeps your unlocks.")
                                .font(MarchStyle.font(12, relativeTo: .footnote)).foregroundStyle(MarchStyle.dim)
                            if game.canStudyRepair {
                                Button("Join first repair study") { game.enrollKingdom(.firstRepair) }.buttonStyle(MenuAction())
                            }
                            Button("Join Armory study") { game.enrollKingdom(.seals) }.buttonStyle(MenuAction())
                        }
                    }
                    if game.hasLegacyReport {
                        Divider().background(MarchStyle.deep).padding(.vertical, 3)
                        Text("Previous playtest").foregroundStyle(MarchStyle.gilt).accessibilityAddTraits(.isHeader)
                        Button("Export previous report") { export(legacy: true) }.buttonStyle(MenuAction())
                        Button("Erase previous report") { confirmLegacyErase = true }.buttonStyle(MenuAction())
                    }
                    Divider().background(MarchStyle.deep).padding(.vertical, 3)
                    adSettings
                }
                .frame(maxWidth: 440)
                .padding(16)
                .background { MarchPanel() }
            }
            Button("Done") { dismiss() }.buttonStyle(MenuAction(prominent: true)).padding(.vertical, 6)
        }
        .fileExporter(isPresented: $exporting, document: report, contentType: .json,
                      defaultFilename: reportName) { result in
            if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
                showExportError = true
            }
            report = nil
        }
        .alert("Couldn't export the report", isPresented: $showExportError) { Button("OK") {} }
        .confirmationDialog("Leave this playtest and erase its data?", isPresented: $confirmWithdraw, titleVisibility: .visible) {
            Button("Leave and erase", role: .destructive) { game.withdraw() }
        }
        .confirmationDialog("Erase the previous playtest report?", isPresented: $confirmLegacyErase, titleVisibility: .visible) {
            Button("Erase previous report", role: .destructive) { game.eraseLegacyReport() }
        }
        .confirmationDialog("Erase ad counters?", isPresented: $confirmAdErase, titleVisibility: .visible) {
            Button("Erase ad counters", role: .destructive) { game.eraseAdReport() }
        }
    }

    @ViewBuilder private var adSettings: some View {
        Text("Rewarded ads").foregroundStyle(MarchStyle.gilt).accessibilityAddTraits(.isHeader)
        Text("KnightScroll requests non-personalized ads. Google may choose an ad using the app you are playing, your language, device information and the general region inferred from your IP address. Your scores, health and playtest results stay out of ad targeting.")
            .font(MarchStyle.font(12, relativeTo: .footnote)).foregroundStyle(MarchStyle.dim)
        Button("Google Mobile Ads data use") { openURL(Self.sdkDisclosure) }.buttonStyle(MenuAction())
        if let policy = game.privacyPolicyURL {
            Button("Privacy policy") { openURL(policy) }.buttonStyle(MenuAction())
        }
        if game.privacyOptionsRequired {
            Button("Ad choices") { game.showAdPrivacyOptions() }
                .buttonStyle(MenuAction()).disabled(game.adBusy)
        }
        if let destination = adReportDestination {
            if let date = game.lastAdDate {
                Text("Last ad shown \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(MarchStyle.font(12, relativeTo: .footnote)).foregroundStyle(MarchStyle.dim)
                    .accessibilityIdentifier("last-ad-time")
            }
            if let responseID = game.lastAdResponseID {
                Button(copiedAdID == responseID ? "Response ID copied" : "Copy ad response ID") {
                    UIPasteboard.general.string = responseID
                    copiedAdID = responseID
                }
                .buttonStyle(MenuAction())
                .accessibilityIdentifier("copy-ad-response-id")
            }
            Button("Report an inappropriate ad") { openURL(destination) }
                .buttonStyle(MenuAction()).accessibilityIdentifier("report-ad")
                .accessibilityHint("Opens your browser.")
        }
        Text("Ad counters stay on this device unless you export a report.")
            .font(MarchStyle.font(12, relativeTo: .footnote)).foregroundStyle(MarchStyle.dim)
        Button("Export ad counters") { exportAdReport() }.buttonStyle(MenuAction())
        Button("Erase ad counters") { confirmAdErase = true }.buttonStyle(MenuAction())
    }

    private var adReportDestination: URL? {
        #if DEBUG
        return game.adReportURL ?? URL(string: "https://support.google.com/ads/troubleshooter/4578507")
        #else
        return game.adReportURL
        #endif
    }

    private var enrolledName: String {
        switch game.study {
        case .routeOrder: return "Encounter order"
        case .feat: return "Run feats"
        case nil: return game.experiment == .firstRepair ? "First repair" : "Armory"
        }
    }

    private func export(legacy: Bool) {
        do {
            let json = try legacy ? game.exportLegacyJSON() : game.exportPlaytest()
            guard let json else { showExportError = true; return }
            report = ReportFile(json)
            reportName = legacy ? "KnightScroll-previous-playtest" : "KnightScroll-Endless-March"
            exporting = true
        } catch { showExportError = true }
    }

    private func exportAdReport() {
        do {
            report = ReportFile(try game.exportAdReport())
            reportName = "KnightScroll-rewarded-ads"
            exporting = true
        } catch { showExportError = true }
    }
}
