import Foundation
import KnightScrollCore
import SpriteKit
import SwiftUI

enum GamePhase {
    case title, playing, paused, result
}

struct RunDisplay: Equatable {
    var health = 100
    var meters = 0
    var score = 0
    var defeat: String?
}

@MainActor
final class GameCoordinator: ObservableObject {
    @Published private(set) var phase: GamePhase = .title
    @Published private(set) var run = RunDisplay()
    @Published private(set) var bestScore: Int
    @Published private(set) var bestMeters: Int
    @Published private(set) var improvedBest = false
    @Published private(set) var playtestEnabled: Bool
    @Published private(set) var feedbackGiven = false

    let scene = GameScene(size: CGSize(width: 1000, height: 560))
    private let recorder = PlaytestRecorder()
    private let defaults: UserDefaults
    private var runSeed: UInt64 = 0
    private var opening: OpeningDifficulty = .standard
    private var backgroundedDuringRun = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        bestScore = defaults.integer(forKey: "bestScore")
        bestMeters = defaults.integer(forKey: "bestMeters")
        playtestEnabled = recorder.isEnabled
        scene.scaleMode = .resizeFill
        scene.onUpdate = { [weak self] status in self?.receive(status) }
        scene.onEncounterStarted = { [weak self] _ in self?.recorder.recordFirstEncounterStarted() }
        scene.onEncounterCleared = { [weak self] _ in self?.recorder.recordFirstEncounterCleared() }
    }

    func start(reuseRoute: Bool = false) {
        guard phase == .title || phase == .result else { return }
        let immediateReplay = phase == .result
        if !reuseRoute {
            var next = UInt64.random(in: .min ... .max)
            if next == runSeed { next &+= 1 }
            runSeed = next
            opening = playtestEnabled && recorder.openerVariant == .gentler ? .gentle : .standard
        }
        run = RunDisplay()
        feedbackGiven = false
        improvedBest = false
        backgroundedDuringRun = false
        recorder.beginRun(isRetry: immediateReplay)
        phase = .playing
        scene.start(seed: runSeed, opening: opening)
        scene.setPaused(false)
    }

    func pause() {
        guard phase == .playing else { return }
        scene.setMovement(0)
        scene.setPaused(true)
        phase = .paused
    }

    func handle(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .inactive:
            pause()
        case .background:
            if phase == .playing || phase == .paused { backgroundedDuringRun = true }
            pause()
        default:
            break
        }
    }

    func resume() {
        guard phase == .paused else { return }
        if backgroundedDuringRun { recorder.recordResume() }
        backgroundedDuringRun = false
        phase = .playing
        scene.setPaused(false)
    }

    func returnToTitle() {
        if phase == .playing || phase == .paused {
            saveBests()
            recorder.endRun(defeated: false)
        }
        scene.setMovement(0)
        scene.setPaused(true)
        phase = .title
    }

    func setPlaytest(_ enabled: Bool) {
        guard phase == .title else { return }
        recorder.setEnabled(enabled)
        playtestEnabled = recorder.isEnabled
    }

    func feedback(understood: Bool) {
        guard phase == .result, !feedbackGiven, playtestEnabled else { return }
        recorder.recordDefeatUnderstanding(understood)
        feedbackGiven = true
    }

    func exportPlaytest() throws -> String? {
        try recorder.exportJSON()
    }

    func move(_ direction: Int) { if phase == .playing { scene.setMovement(direction) } }
    func jump() { if phase == .playing { scene.jump() } }
    func attack() { if phase == .playing { scene.attack() } }

    private func receive(_ status: RunStatus) {
        guard phase == .playing else { return }
        let display = RunDisplay(health: status.health, meters: status.distanceMeters,
                                 score: status.score, defeat: status.defeat)
        if display != run { run = display }
        guard status.defeat != nil else { return }
        improvedBest = run.score > bestScore || run.meters > bestMeters
        saveBests()
        scene.setMovement(0)
        scene.setPaused(true)
        recorder.endRun(defeated: true)
        phase = .result
    }

    private func saveBests() {
        if run.score > bestScore {
            bestScore = run.score
            defaults.set(bestScore, forKey: "bestScore")
        }
        if run.meters > bestMeters {
            bestMeters = run.meters
            defaults.set(bestMeters, forKey: "bestMeters")
        }
    }
}
