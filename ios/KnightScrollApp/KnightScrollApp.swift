import KnightScrollCore
import SpriteKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
                    Text("KnightScroll").font(.headline).foregroundStyle(Color.brass)
                    Text("Endless March").font(.system(.largeTitle, design: .serif).weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("March as far as you can. Fight for Valor or pass a guard to keep moving.")
                    bests
                    if let title = game.featTitle { feat(title) }
                    HStack {
                        Button("Play") { game.start() }.buttonStyle(MenuAction(prominent: true))
                            .accessibilityIdentifier("start-run")
                        Button("Settings") { showSettings = true }.buttonStyle(MenuAction())
                    }
                }
            case .playing:
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        metric("\(game.run.meters) m", icon: "flag.fill", name: "March")
                        metric("\(game.run.score)", icon: "star.fill", name: "Valor")
                        metric("\(game.run.health)", icon: "heart.fill", name: "Vitality")
                        Spacer(minLength: 0)
                        Button { game.pause() } label: {
                            Image(systemName: "pause.fill").frame(width: 44, height: 44)
                                .background(.black.opacity(0.75), in: Circle())
                        }
                        .accessibilityLabel("Pause")
                        .accessibilityIdentifier("pause")
                    }
                    if !game.run.buffs.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(game.run.buffs, id: \.kind) { buff in
                                Label("\(pickupTitle(buff.kind)) \(buff.seconds)s", systemImage: pickupSymbol(buff.kind))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.black.opacity(0.78), in: Capsule())
                                    .accessibilityLabel("\(pickupTitle(buff.kind)), \(buff.seconds) seconds left")
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    if let title = game.featTitle {
                        Label(title, systemImage: game.featCompleted ? "checkmark.seal.fill" : "seal")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.black.opacity(0.78), in: Capsule())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Feat, " + title + (game.featCompleted ? ", complete" : ""))
                    }
                    Spacer()
                    if game.run.strikeHint {
                        Text("Watch the raised blade. Hold Strike to swing when ready.")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.black.opacity(0.78), in: Capsule())
                            .allowsHitTesting(false)
                    }
                    CombatControls(move: game.move, jump: game.jump, strike: game.strike,
                                   cooldownReady: game.run.cooldownReady)
                        .frame(height: 60)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            case .paused:
                Color.iron.opacity(0.90).ignoresSafeArea()
                menuPanel {
                    Text("Paused").font(.largeTitle.bold())
                    Text("March \(game.run.meters) m   ·   \(game.run.score) Valor")
                    if let title = game.featTitle { feat(title) }
                    HStack {
                        Button("Resume") { game.resume() }.buttonStyle(MenuAction(prominent: true))
                            .accessibilityIdentifier("resume")
                        Button("End run") { game.returnToTitle() }.buttonStyle(MenuAction())
                    }
                }
            case .result:
                Color.iron.opacity(0.92).ignoresSafeArea()
                VStack(spacing: 0) {
                    menuPanel {
                        Text("March ended").font(.system(.title, design: .serif).bold())
                            .accessibilityAddTraits(.isHeader)
                        if let reason = game.run.defeat { Text(reason) }
                        Text("\(game.run.meters) m   ·   \(game.run.score) Valor")
                            .font(.title3.bold().monospacedDigit())
                        if game.improvedBest { Text("New personal best").foregroundStyle(Color.brass) }
                        bests
                        if let title = game.featTitle { feat(title) }
                        if game.playtestEnabled { PlaytestFeedback(game: game) }
                    }
                    // Keep retry reachable while summaries and large text scroll independently.
                    ViewThatFits(in: .horizontal) {
                        HStack { resultButtons }.fixedSize()
                        ScrollView(.horizontal) { HStack { resultButtons }.fixedSize() }
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 6)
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
        Text("Best march \(game.bestMeters) m   ·   Best Valor \(game.bestScore)")
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.brass)
    }

    private func feat(_ title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: game.featCompleted ? "checkmark.seal.fill" : "seal")
            Text("Feat · " + title)
            if game.featCompleted { Text("Complete").fontWeight(.bold) }
            if game.featsEarned > 0 { Text("·  \(game.featsEarned) completed") }
        }
        .font(.subheadline).foregroundStyle(Color.brass)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var resultButtons: some View {
        Button("Retry same route") { game.start(reuseRoute: true) }.buttonStyle(MenuAction(prominent: true))
        Button("New route") { game.start() }.buttonStyle(MenuAction())
        Button("Menu") { game.returnToTitle() }.buttonStyle(MenuAction())
    }

    private func pickupTitle(_ kind: PickupKind) -> String {
        switch kind {
        case .speed: return "Speed"
        case .damage: return "Damage"
        case .shield: return "Shield"
        }
    }

    private func pickupSymbol(_ kind: PickupKind) -> String {
        switch kind {
        case .speed: return "hare.fill"
        case .damage: return "bolt.fill"
        case .shield: return "shield.fill"
        }
    }

    private func metric(_ value: String, icon: String, name: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.caption)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.caption2)
                Text(value).font(.subheadline.bold().monospacedDigit())
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 9).frame(minHeight: 36)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 7))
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
private struct PlaytestFeedback: View {
    @ObservedObject var game: GameCoordinator
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !game.feedbackGiven {
                Text("Was it clear what ended this march?").font(.subheadline)
                HStack {
                    Button("Yes") { game.feedback(understood: true) }.buttonStyle(MenuAction())
                    Button("No") { game.feedback(understood: false) }.buttonStyle(MenuAction())
                }
            }
            if !game.frustrationGiven {
                Text("How frustrating was this march?").font(.subheadline)
                Text("1 = not at all, 5 = extremely").font(.footnote)
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { rating in
                        Button("\(rating)") { game.recordFrustration(rating) }
                            .buttonStyle(MenuAction())
                            .accessibilityLabel("Frustration, \(rating) of 5")
                    }
                }
            }
            if game.feedbackGiven && game.frustrationGiven {
                Text("Feedback saved.").font(.footnote)
            }
        }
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
    @Environment(\.dismiss) private var dismiss
    @State private var selectedStudy: PlaytestStudy = .routeOrder
    @State private var report: ReportFile?
    @State private var reportName = "KnightScroll-playtest"
    @State private var exporting = false
    @State private var showExportError = false
    @State private var confirmWithdraw = false
    @State private var confirmLegacyErase = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Local playtest") {
                    if let study = game.study {
                        LabeledContent("Enrolled in", value: studyName(study))
                        Button("Export playtest report") { export(legacy: false) }
                        Button("Leave playtest", role: .destructive) { confirmWithdraw = true }
                    } else {
                        Picker("Study", selection: $selectedStudy) {
                            Text("Encounter order").tag(PlaytestStudy.routeOrder)
                            Text("Run feats").tag(PlaytestStudy.feat)
                        }
                        Text("Run counts, returns and optional feedback stay on this device. Export a report to share them.")
                            .font(.footnote)
                        Button("Join playtest") { game.enroll(in: selectedStudy) }
                    }
                }
                if game.hasLegacyReport {
                    Section("Previous playtest") {
                        Button("Export previous report") { export(legacy: true) }
                        Button("Erase previous report", role: .destructive) { confirmLegacyErase = true }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: $exporting, document: report, contentType: .json,
                          defaultFilename: reportName) { result in
                if case .failure(let error) = result,
                   (error as NSError).code != NSUserCancelledError { showExportError = true }
                report = nil
            }
            .alert("Couldn’t export the report", isPresented: $showExportError) { Button("OK") {} }
            .confirmationDialog("Leave this playtest and erase its data?", isPresented: $confirmWithdraw, titleVisibility: .visible) {
                Button("Leave and erase", role: .destructive) { game.withdraw() }
            }
            .confirmationDialog("Erase the previous playtest report?", isPresented: $confirmLegacyErase, titleVisibility: .visible) {
                Button("Erase previous report", role: .destructive) { game.eraseLegacyReport() }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func studyName(_ study: PlaytestStudy) -> String {
        switch study {
        case .routeOrder: return "Encounter order"
        case .feat: return "Run feats"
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
}
