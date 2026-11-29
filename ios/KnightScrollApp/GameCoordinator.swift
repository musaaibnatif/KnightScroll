import Foundation
import KnightScrollCore
import SpriteKit
import SwiftUI

enum GamePhase {
    case title, playing, paused, result
}

struct BuffDisplay: Equatable {
    let kind: PickupKind
    let seconds: Int
    let fillSteps: Int

    init(kind: PickupKind, remainingTicks: Int) {
        self.kind = kind
        seconds = (remainingTicks + 59) / 60
        fillSteps = min(48, (remainingTicks * 48 + 599) / 600)
    }
}

struct RunDisplay: Equatable {
    var health = 100
    var meters = 0
    var score = 0
    var defeat: String?
    var buffs: [BuffDisplay] = []
    var strikeHint = false
    var cooldownReady = true
    var kills = 0
}

@MainActor
final class GameCoordinator: ObservableObject {
    @Published private(set) var phase: GamePhase = .title
    @Published private(set) var run = RunDisplay()
    @Published private(set) var bestScore: Int
    @Published private(set) var bestMeters: Int
    @Published private(set) var improvedBest = false
    @Published private(set) var study: PlaytestStudy?
    @Published private(set) var hasLegacyReport: Bool
    @Published private(set) var feedbackGiven = false
    @Published private(set) var frustrationGiven = false
    @Published private(set) var featCompleted: Bool
    @Published private(set) var featsEarned: Int

    let scene = GameScene(size: CGSize(width: 1000, height: 560))
    private let recorder: PlaytestRecorder
    private let defaults: UserDefaults
    private var runSeed: UInt64 = 0
    private var backgroundedDuringRun = false
    private var previousBestScore = 0
    private var previousBestMeters = 0
    private static let scoreKey = "march.bestValor.v1"
    private static let distanceKey = "march.bestDistance.v1"
    private static let featKey = "march.feats.v1"
    private static let pendingFeatKey = "march.pendingFeat.v1"

    var playtestEnabled: Bool { study != nil }
    // Keep a completed feat on screen through the results. Advance on the next march.
    private var featIndex: Int { max(0, featsEarned - (featCompleted ? 1 : 0)) % 2 }
    var featTitle: String? {
        guard recorder.showsFeat else { return nil }
        return featIndex == 0 ? "Hit two skeletons with one swing" : "Pass an elite while Speed is active"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.recorder = PlaytestRecorder(defaults: defaults)
        bestScore = defaults.integer(forKey: Self.scoreKey)
        bestMeters = defaults.integer(forKey: Self.distanceKey)
        featsEarned = defaults.integer(forKey: Self.featKey)
        featCompleted = defaults.bool(forKey: Self.pendingFeatKey)
        study = recorder.study
        hasLegacyReport = recorder.hasLegacyReport
        scene.scaleMode = .resizeFill
        scene.onUpdate = { [weak self] status in self?.receive(status) }
        scene.onEvent = { [weak self] event in self?.receive(event) }
    }

    func start(reuseRoute: Bool = false) {
        guard phase == .title || phase == .result else { return }
        let immediateReplay = phase == .result
        if !reuseRoute || !immediateReplay {
            let next = UInt64.random(in: .min ... .max)
            runSeed = next == runSeed ? next &+ 1 : next
        }
        if featCompleted && recorder.showsFeat {
            featCompleted = false
            defaults.set(false, forKey: Self.pendingFeatKey)
        }
        previousBestScore = bestScore
        previousBestMeters = bestMeters
        run = RunDisplay()
        feedbackGiven = false
        frustrationGiven = false
        improvedBest = false
        backgroundedDuringRun = false
        recorder.beginRun(isRetry: immediateReplay)
        phase = .playing
        scene.start(seed: runSeed, order: recorder.usesVariedOrder ? .varied : .fixed)
    }

    func pause() {
        guard phase == .playing else { return }
        scene.setPaused(true)
        phase = .paused
    }

    func handle(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .inactive: pause()
        case .background:
            if phase == .playing || phase == .paused {
                backgroundedDuringRun = true
                saveBests()
            }
            pause()
        default: break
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
        scene.setPaused(true)
        phase = .title
    }

    func enroll(in selectedStudy: PlaytestStudy) {
        guard phase == .title else { return }
        recorder.enroll(in: selectedStudy)
        study = recorder.study
    }

    func withdraw() {
        guard phase == .title else { return }
        recorder.withdraw()
        study = recorder.study
    }

    func feedback(understood: Bool) {
        guard phase == .result, !feedbackGiven, playtestEnabled else { return }
        recorder.recordDefeatUnderstanding(understood)
        feedbackGiven = true
    }

    func recordFrustration(_ rating: Int) {
        guard phase == .result, !frustrationGiven, playtestEnabled, (1...5).contains(rating) else { return }
        recorder.recordFrustration(rating)
        frustrationGiven = true
    }

    func exportPlaytest() throws -> String? { try recorder.exportJSON() }
    func exportLegacyJSON() throws -> String? { try recorder.exportLegacyJSON() }

    func eraseLegacyReport() {
        guard phase == .title else { return }
        recorder.eraseLegacyReport()
        hasLegacyReport = recorder.hasLegacyReport
    }

    func move(_ direction: Int) { if phase == .playing { scene.setMovement(direction) } }
    func jump() { if phase == .playing { scene.jump() } }
    func strike(_ held: Bool) { if phase == .playing { scene.setStrike(held) } }

    private func receive(_ event: GameEvent) {
        guard phase == .playing else { return }
        switch event {
        case .duelStarted: recorder.recordFirstEncounterStarted()
        case .duelKilled: recorder.recordFirstDuelOutcome(killed: true)
        case .duelBypassed: recorder.recordFirstDuelOutcome(killed: false)
        case .cleave where featIndex == 0, .speedPass where featIndex == 1:
            guard recorder.showsFeat, !featCompleted else { return }
            featsEarned += 1
            featCompleted = true
            defaults.set(featsEarned, forKey: Self.featKey)
            defaults.set(true, forKey: Self.pendingFeatKey)
        default: break
        }
    }

    private func receive(_ status: RunStatus) {
        guard phase == .playing else { return }
        let display = RunDisplay(health: status.health, meters: status.distanceMeters,
                                 score: status.score, defeat: status.defeat, buffs: status.buffs,
                                 strikeHint: status.strikeHint, cooldownReady: status.cooldownReady,
                                 kills: status.kills)
        if display != run { run = display }
        guard status.defeat != nil else { return }
        improvedBest = run.score > previousBestScore || run.meters > previousBestMeters
        saveBests()
        scene.setPaused(true)
        recorder.endRun(defeated: true)
        phase = .result
    }

    private func saveBests() {
        if run.score > bestScore {
            bestScore = run.score
            defaults.set(bestScore, forKey: Self.scoreKey)
        }
        if run.meters > bestMeters {
            bestMeters = run.meters
            defaults.set(bestMeters, forKey: Self.distanceKey)
        }
    }
}
