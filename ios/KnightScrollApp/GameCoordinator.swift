import Combine
import Foundation
import KnightScrollCore
import SpriteKit
import SwiftUI
import UIKit

enum GamePhase {
    case title, town, playing, paused, result, watchfire, practiceResult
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
    var route = ""
    var detail = ""
    var health = 100
    var meters = 0
    var score = 0
    var stars: Int?
    var cue: RunnerLesson?
    var firstFork = true
    var fires = 0
    var defeat: String?
    var buffs: [BuffDisplay] = []
    var strikeHint = false
    var cooldownReady = true
    var kills = 0
    var demo: RunnerLesson?
    var crossings: [Crossing] = []
}

@MainActor
final class GameCoordinator: ObservableObject {
    // Only the control preference is migrated. The existing kingdom, outfits and records
    // stay in their original stores, including when returning to manual controls.
    @Published private(set) var simpleControls: Bool
    private static let controlsKey = "march.simpleControls"
    private static let learnedKey = "march.learnedControls"
    private let classicServices: Bool
    var hasStudySettings: Bool { classicServices || study != nil || experiment != nil || hasLegacyReport }
    var canSwitchControls: Bool { phase == .title && !adBusy && !playtestEnabled && experiment == nil }
    var gainedSupplies: Int { receipt?.supplies ?? 0 }
    var gainedSeals: Int { receipt?.seals ?? 0 }
    var gainedStars: Int { receipt?.stars ?? 0 }
    var beatDistance: Bool { run.meters > previousBestMeters }

    func setSimpleControls(_ enabled: Bool) {
        guard canSwitchControls, enabled != simpleControls else { return }
        if enabled {
            ads.stop()
            adNotice = nil
        }
        defaults.set(enabled, forKey: Self.controlsKey)
        simpleControls = enabled
        enableAdChoices()
    }

    @Published private(set) var kingdom: Kingdom
    @Published private(set) var fire: FireOffer?
    @Published private(set) var newMoonsteel = false
    @Published private(set) var fireReward: String?
    @Published private(set) var experiment: KingdomStudy.Experiment?
    @Published var selectedDistrict = District.wall
    @Published var selectedCharter: Charter?
    @Published var reservedTechnique: Technique?
    // The active screen can change. A saved preference alone never enables 120 Hz.
    @Published var supportsHighRefresh = false
    @Published var highRefreshEnabled: Bool {
        didSet { defaults.set(highRefreshEnabled, forKey: "march.highRefreshEnabled") }
    }
    @Published var soundEnabled: Bool {
        didSet {
            defaults.set(!soundEnabled, forKey: "march.soundDisabled")
            loadedScene?.soundEnabled = soundEnabled
        }
    }
    @Published var hapticsEnabled: Bool {
        didSet {
            defaults.set(!hapticsEnabled, forKey: "march.hapticsDisabled")
            loadedScene?.hapticsEnabled = hapticsEnabled
        }
    }
    @Published var showEffects: Bool {
        didSet {
            defaults.set(!showEffects, forKey: "march.effectsDisabled")
            loadedScene?.showEffects = showEffects
        }
    }
    private let research: KingdomStudy
    private var plan: RoadPlan?
    private var townOrigin = GamePhase.title
    private var lastOpening: Opening?
    private var kingdomAtStart = Kingdom()
    private var receipt: MarchReceipt?
    var isPractice: Bool { plan?.practice == true }
    var freePick: Bool { simpleControls || kingdom.freePick || research.directPicks }
    var canStudyRepair: Bool { !kingdom.crewRescued && lastOpening == nil && bestMeters == 0 && bestScore == 0 }
    var gateChanged: Bool { plan?.projects != kingdom.projects }
    var homecoming: String {
        guard let receipt else { return "" }
        var earned: [String] = []
        if receipt.rescuedCrew { earned.append("Mara and Ivo reached Greywatch") }
        if receipt.stars > 0 {
            earned.append("+\(receipt.stars) " + (receipt.stars == 1 ? "star" : "stars"))
        }
        if receipt.seals > 0 {
            earned.append("+\(receipt.seals) Forge Seal" + (receipt.seals == 1 ? "" : "s"))
        }
        if receipt.supplies > 0 {
            earned.append("+\(receipt.supplies) " + (receipt.supplies == 1 ? "supply" : "supplies"))
        }
        if !earned.isEmpty { return earned.joined(separator: "  /  ") }
        return kingdom.crewRescued ? "" : "Reach the stranded builders at 25m"
    }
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

    @Published private(set) var adBusy = false
    @Published private(set) var adNotice: String?
    private let ads = RewardedAds()
    private let adMetrics: AdMetrics
    private var adChanges: AnyCancellable?
    private var activeAd: (placement: RewardPlacement, id: UUID)?
    private var backgroundedDuringAd = false
    private var titleOpportunityInitialized = false

    let privacyPolicyURL = GameCoordinator.publisherURL("KnightScrollPrivacyURL")
    private let publisherReportURL = GameCoordinator.publisherURL("KnightScrollAdReportURL")
    var adReportURL: URL? {
        #if DEBUG
        return publisherReportURL ?? URL(string: "https://support.google.com/google-ads/answer/7660847")
        #else
        return publisherReportURL
        #endif
    }
    var lastAdResponseID: String? { ads.lastImpressionID }
    var lastAdDate: Date? { ads.lastImpressionDate }
    var privacyOptionsRequired: Bool { ads.privacyOptionsRequired }

    private var adsAvailableForBuild: Bool {
        #if DEBUG
        return ads.isConfigured
        #else
        return ads.isConfigured && publisherReportURL != nil && privacyPolicyURL != nil
        #endif
    }
    private var adsEnabled: Bool { classicServices && !simpleControls && adsAvailableForBuild && !playtestEnabled && experiment == nil }
    var canWatchRevive: Bool { eligible(.revive) && ads.isReady && !adBusy }
    var canWatchSupplies: Bool { eligible(.supplies) && ads.isReady && !adBusy }

    private static func publisherURL(_ key: String) -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: raw), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    // The title, Settings and Town are SwiftUI screens. Only an actual
    // march or practice session should create the SpriteKit world.
    private(set) var loadedScene: GameScene?

    var scene: GameScene {
        if let loadedScene { return loadedScene }
        let scene = GameScene(size: CGSize(width: 1000, height: 560))
        scene.scaleMode = .resizeFill
        #if DEBUG
        scene.onRepeatSwing = { [weak self] in self?.objectWillChange.send() }
        #endif
        scene.onUpdate = { [weak self] status in self?.receive(status) }
        scene.onEvent = { [weak self] event in self?.receive(event) }
        scene.showEffects = showEffects
        scene.soundEnabled = soundEnabled
        scene.hapticsEnabled = hapticsEnabled
        scene.onProgress = { [weak self] events in self?.receiveProgress(events) }
        loadedScene = scene
        return scene
    }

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
        // Switching to four buttons must never opt a family into ads or research.
        // The legacy ad demo and study enrollment are available in a separate QA launch.
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let simpleFixture = args.contains("-ui-test-simple")
        let classicFixture = args.contains("-ui-test-classic") && !simpleFixture
        let testSuite = "com.knightscroll.GreywatchUITest"
        let townFixture = args.contains("-ui-test-town") || args.contains("-ui-test-crossing")
        let isolated = simpleFixture || townFixture || ProcessInfo.processInfo.arguments.contains("-ui-test-watchfire")
            || ProcessInfo.processInfo.arguments.contains("-ui-test-bestiary")
        let defaults = isolated ? (UserDefaults(suiteName: testSuite) ?? defaults) : defaults
        if isolated { defaults.removePersistentDomain(forName: testSuite) }
        if townFixture {
            var town = Kingdom()
            town.beginMarch()
            town.apply(.rescue)
            for i in 1...12 {
                let district = District.allCases[((i - 1) / 3) % District.allCases.count]
                town.apply(.fire(index: i, district: district))
            }
            for project in Project.allCases { town.build(project) }
            town.apply(.captain(.defeated))
            town.apply(.banner(Banner(district: .wall, charter: .highRoad)))
            town.save(to: defaults)
        }
        if simpleFixture && (townFixture || args.contains("-ui-test-watchfire") || args.contains("-ui-test-result") ||
                             args.contains("-ui-test-stars")) {
            defaults.set(true, forKey: Self.learnedKey)
        }
        if simpleFixture && args.contains("-ui-test-stars") {
            defaults.set(98, forKey: Self.distanceKey)
        }
        #else
        let classicFixture = false
        let simpleFixture = false
        #endif
        self.classicServices = classicFixture
        let existing = defaults.object(forKey: "march.lastOpening") != nil ||
            defaults.object(forKey: Self.distanceKey) != nil || defaults.object(forKey: Self.scoreKey) != nil
        let useSimple = (defaults.object(forKey: Self.controlsKey) as? Bool) ?? !existing
        self.defaults = defaults
        self.kingdom = Kingdom.load(from: defaults)
        self.research = KingdomStudy(defaults: defaults)
        self.experiment = research.experiment
        self.showEffects = !defaults.bool(forKey: "march.effectsDisabled")
        self.highRefreshEnabled = defaults.bool(forKey: "march.highRefreshEnabled")
        self.soundEnabled = !defaults.bool(forKey: "march.soundDisabled")
        self.hapticsEnabled = !defaults.bool(forKey: "march.hapticsDisabled")
        self.lastOpening = defaults.string(forKey: "march.lastOpening").flatMap(Opening.init(rawValue:))
        self.recorder = PlaytestRecorder(defaults: defaults)
        let experiment = Bundle.main.object(forInfoDictionaryKey: "KnightScrollAdExperiment") as? String
        self.adMetrics = AdMetrics(defaults: defaults, randomized: experiment?.uppercased() == "YES")
        bestScore = defaults.integer(forKey: Self.scoreKey)
        bestMeters = defaults.integer(forKey: Self.distanceKey)
        featsEarned = defaults.integer(forKey: Self.featKey)
        featCompleted = defaults.bool(forKey: Self.pendingFeatKey)
        study = recorder.study
        hasLegacyReport = recorder.hasLegacyReport
        let hasPlaytest = recorder.study != nil
        let hasExperiment = research.experiment != nil
        simpleControls = !classicFixture && (simpleFixture || useSimple) && !hasPlaytest && !hasExperiment
        if !classicFixture && !simpleFixture {
            defaults.set(simpleControls, forKey: Self.controlsKey)
        }
        ads.canPresentConsent = { [weak self] in self?.adsEnabled == true && self?.phase == .title && self?.adBusy == false }
        ads.onImpression = { [weak self] in
            guard let self, let ad = self.activeAd else { return }
            self.adMetrics.record(.impression, placement: ad.placement, attemptID: ad.id)
        }
        adChanges = ads.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        research.setMenuVisible(true)
        completeAutomaticRepair()
    }

    func start(reuseRoute: Bool = false) {
        guard !adBusy, phase == .title || phase == .result else { return }
        _ = beginMarch(reuseRoute: reuseRoute, withShield: false)
    }

    private func beginMarch(reuseRoute: Bool, withShield: Bool) -> Bool {
        adNotice = nil
        let immediateReplay = phase == .result
        if !reuseRoute || !immediateReplay {
            let next = UInt64.random(in: .min ... .max)
            runSeed = next == runSeed ? next &+ 1 : next
            if playtestEnabled {
                plan = nil
            } else {
                var opening: Opening = lastOpening == nil ? .duel : .next(seed: runSeed, excluding: lastOpening)
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-ui-test-duel") || args.contains("-ui-test-combat") { opening = .duel }
                #endif
                let learning = simpleControls && !defaults.bool(forKey: Self.learnedKey) && !kingdom.crewRescued
                if learning { opening = .duel }
                plan = RoadPlan(kingdom: kingdom, district: selectedDistrict, charter: selectedCharter,
                                opening: opening, reserved: reservedTechnique,
                                simpleControls: simpleControls, learnControls: learning)
                lastOpening = opening
                defaults.set(opening.rawValue, forKey: "march.lastOpening")
            }
        }
        if plan != nil {
            kingdom.beginMarch()
            kingdom.save(to: defaults)
        }
        kingdomAtStart = kingdom
        receipt = nil
        newMoonsteel = false
        fire = nil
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
        research.beginRun()
        if adsEnabled { adMetrics.beginRun() }
        scene.dress(kingdom)
        phase = .playing
        let shieldApplied = scene.start(seed: runSeed, order: recorder.usesVariedOrder ? .varied : .fixed,
                                        withShield: withShield, plan: plan, previousBest: previousBestMeters)
        #if DEBUG
        if simpleControls, ProcessInfo.processInfo.arguments.contains("-ui-test-result"), !kingdom.crewRescued {
            let withSeal = ProcessInfo.processInfo.arguments.contains("-ui-test-receipt")
            var rewards: [KingdomEvent] = [.rescue]
            if withSeal {
                for index in 1...3 { rewards.append(.fire(index: index, district: .wall)) }
            }
            receiveProgress(rewards)
            run.meters = withSeal ? 480 : 28
            run.defeat = "Skeleton"
            finishRun()
        }
        #endif
        return shieldApplied
    }

    func pause() {
        guard phase == .playing else { return }
        scene.setPaused(true)
        phase = .paused
    }

    func handle(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .inactive:
            research.setMenuVisible(false)
            pause()
        case .active:
            research.setMenuVisible([.title, .town, .result, .practiceResult].contains(phase))
            if phase == .title { enableAdChoices() }
        case .background:
            if adBusy { backgroundedDuringAd = true }
            research.setMenuVisible(false)
            if phase == .playing || phase == .paused || phase == .watchfire {
                backgroundedDuringRun = true
                saveBests()
            }
            pause()
        default: break
        }
    }

    func resume() {
        guard phase == .paused else { return }
        if backgroundedDuringRun && !isPractice {
            recorder.recordResume()
            research.recordResume()
            if adsEnabled { adMetrics.recordActivePlay() }
        }
        backgroundedDuringRun = false
        phase = .playing
        scene.setPaused(false)
    }

    func returnToTitle() {
        guard !adBusy else { return }
        if !isPractice && (phase == .playing || phase == .paused || phase == .watchfire) {
            saveBests()
            recorder.endRun(defeated: false)
            research.endRun(meters: run.meters, defeated: false)
        }
        fire = nil
        loadedScene?.setPaused(true)
        phase = .title
        research.setMenuVisible(true)
        completeAutomaticRepair()
        adNotice = nil
        titleOpportunityInitialized = false
        enableAdChoices()
    }

    func enroll(in selectedStudy: PlaytestStudy) {
        guard classicServices, !simpleControls, phase == .title, !adBusy, experiment == nil else { return }
        recorder.enroll(in: selectedStudy)
        study = recorder.study
        ads.stop()
        adNotice = nil
    }

    func withdraw() {
        guard phase == .title else { return }
        recorder.withdraw()
        research.withdraw()
        experiment = nil
        study = recorder.study
        titleOpportunityInitialized = false
        enableAdChoices()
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

    func exportPlaytest() throws -> String? {
        if experiment != nil { return try research.exportJSON() }
        return try recorder.exportJSON()
    }
    func exportLegacyJSON() throws -> String? { try recorder.exportLegacyJSON() }

    func eraseLegacyReport() {
        guard phase == .title else { return }
        recorder.eraseLegacyReport()
        hasLegacyReport = recorder.hasLegacyReport
    }

    func cross(_ crossing: Crossing) {
        guard phase == .playing, run.crossings.contains(crossing) else { return }
        scene.cross(crossing)
    }

    func move(_ direction: Int) { if phase == .playing { scene.setMovement(direction) } }
    func jump() { if phase == .playing { scene.jump() } }
    func strike(_ held: Bool) { if phase == .playing { scene.setStrike(held) } }

    private func receive(_ event: GameEvent) {
        guard phase == .playing, !isPractice else { return }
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
        if status.lessonComplete && plan?.learnControls == true && !defaults.bool(forKey: Self.learnedKey) {
            defaults.set(true, forKey: Self.learnedKey)
        }
        let display = RunDisplay(route: status.route, detail: status.detail, health: status.health, meters: status.distanceMeters,
                                 score: status.score, stars: status.stars, cue: status.cue,
                                 firstFork: status.firstFork, fires: status.fires,
                                 defeat: status.defeat, buffs: status.buffs,
                                 strikeHint: status.strikeHint, cooldownReady: status.cooldownReady,
                                 kills: status.kills, demo: status.demo, crossings: status.crossings)
        if display != run { run = display }
        if let offer = status.fire {
            saveBests()
            if simpleControls {
                // Holding Hit sends one touch-down. A pause would clear that hold
                // without a new touch-down to restore it. Stay in active play for
                // the automatic choice, but clear input on real interruptions.
                let pick = offer.automaticChoice(reserved: plan?.reserved)
                if scene.resolveFire(pick.technique, replacing: nil, heal: pick.heal, shield: pick.shield) {
                    newMoonsteel = false
                    if UIApplication.shared.applicationState != .active { pause() }
                    return
                }
            }
            // Manual controls and any offer the automatic policy couldn't resolve.
            fire = offer
            phase = .watchfire
            scene.setPaused(true)
            return
        }
        if isPractice && (status.practiceComplete || status.defeat != nil) {
            scene.setPaused(true)
            phase = .practiceResult
            research.setMenuVisible(true)
            return
        }
        guard status.defeat != nil else { return }
        finishRun()
    }

    private func finishRun() {
        receipt = MarchReceipt(from: kingdomAtStart, to: kingdom)
        improvedBest = run.score > previousBestScore || run.meters > previousBestMeters
        saveBests()
        scene.setPaused(true)
        recorder.endRun(defeated: true)
        research.endRun(meters: run.meters, defeated: true)
        phase = .result
        research.setMenuVisible(true)
        completeAutomaticRepair()
        if eligible(.revive) {
            adMetrics.resetOffers()
            adMetrics.record(.eligible, placement: .revive)
        }
    }

    func enableAdChoices() {
        guard phase == .title, adsEnabled else { return }
        if !titleOpportunityInitialized {
            adMetrics.resetOffers()
            if eligible(.supplies) { adMetrics.record(.eligible, placement: .supplies) }
            titleOpportunityInitialized = true
        }
        ads.start()
    }

    private func eligible(_ placement: RewardPlacement) -> Bool {
        guard adsEnabled else { return false }
        switch placement {
        case .revive: return phase == .result && !scene.hasRevived
        case .supplies: return phase == .title && adMetrics.allowsSupplies
        }
    }

    func sawAdOffer(_ placement: RewardPlacement) {
        guard eligible(placement), ads.isReady else { return }
        adMetrics.record(.offered, placement: placement)
    }

    func watchRevive() { watch(.revive) }
    func watchSupplies() { watch(.supplies) }

    private func watch(_ placement: RewardPlacement) {
        guard eligible(placement), ads.isReady, !adBusy else { return }
        sawAdOffer(placement)
        guard let id = adMetrics.record(.requested, placement: placement, attemptID: UUID()) else { return }
        activeAd = (placement, id)
        adBusy = true
        adNotice = nil
        backgroundedDuringAd = false
        ads.present { [weak self] outcome in
            guard let self, self.activeAd?.id == id else { return }
            self.activeAd = nil
            self.adBusy = false
            switch outcome {
            case .earned:
                self.adMetrics.record(.earned, placement: placement, attemptID: id)
                guard self.eligible(placement) else { return }
                let applied: Bool
                if placement == .supplies {
                    applied = self.beginMarch(reuseRoute: false, withShield: true)
                } else {
                    self.phase = .playing
                    applied = self.scene.revive()
                    if !applied { self.phase = .result }
                }
                if applied {
                    self.adMetrics.record(.applied, placement: placement, attemptID: id)
                    if self.backgroundedDuringAd || UIApplication.shared.applicationState == .background {
                        self.backgroundedDuringRun = true
                        self.pause()
                    }
                }
            case .closedWithoutReward:
                self.adMetrics.record(.closedWithoutReward, placement: placement, attemptID: id)
                self.adNotice = "Ad closed. No reward earned."
            case .failed:
                self.adMetrics.record(.failed, placement: placement, attemptID: id)
                self.adNotice = "Ad unavailable. Try again later."
            }
        }
    }

    func showAdPrivacyOptions() {
        guard phase == .title, !adBusy else { return }
        ads.showPrivacyOptions()
    }

    func exportAdReport() throws -> String { try adMetrics.exportJSON() }
    func eraseAdReport() {
        guard !adBusy, phase == .title else { return }
        adMetrics.erase()
        titleOpportunityInitialized = false
    }

    private func saveBests() {
        guard !isPractice else { return }
        if let plan, let charter = plan.charter, scene.charterWon {
            let key = Banner(district: plan.district, charter: charter)
            if kingdom.apply(.record(key, meters: run.meters)) { kingdom.save(to: defaults) }
        }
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

extension GameCoordinator {
    func visitTown() {
        guard !adBusy, !playtestEnabled, phase == .title || phase == .result || phase == .practiceResult else { return }
        townOrigin = phase == .result ? .result : .title
        phase = .town
    }

    func leaveTown() {
        guard phase == .town else { return }
        phase = townOrigin
    }

    func enrollKingdom(_ test: KingdomStudy.Experiment) {
        guard classicServices, !simpleControls, phase == .title, !adBusy, !playtestEnabled, experiment == nil,
              test == .firstRepair ? canStudyRepair : kingdom.openings == 0 else { return }
        research.enroll(in: test)
        experiment = research.experiment
        research.setMenuVisible(true)
        ads.stop()
        adNotice = nil
    }

    private func completeAutomaticRepair() {
        guard let project = research.automaticRepair, kingdom.projects.isEmpty else { return }
        construct(project)
    }

    private func construct(_ project: Project) {
        var updated = kingdom
        guard updated.build(project), updated.save(to: defaults) else { return }
        kingdom = updated
        research.recordRepair(project)
    }

    func build(_ project: Project) {
        guard phase == .town else { return }
        construct(project)
    }

    func equip(_ cosmetic: Cosmetic) {
        guard phase == .town, kingdom.equip(cosmetic) else { return }
        kingdom.save(to: defaults)
        loadedScene?.dress(kingdom)
    }

    func unequip(_ slot: CosmeticSlot) {
        guard phase == .town, kingdom.unequip(slot) else { return }
        kingdom.save(to: defaults)
        loadedScene?.dress(kingdom)
    }

    func wearSet(_ theme: CosmeticTheme) {
        var updated = kingdom
        guard phase == .town, updated.wearSet(theme), updated.save(to: defaults) else { return }
        kingdom = updated
        loadedScene?.dress(kingdom)
    }

    func openSeal(choice: Cosmetic?, wear: Bool = false) -> Cosmetic? {
        var updated = kingdom
        guard phase == .town,
              let item = updated.openSeal(choice: choice, directChoice: simpleControls || research.directPicks)
        else { return nil }
        if wear { updated.equip(item) }
        guard updated.save(to: defaults) else { return nil }
        kingdom = updated
        if wear { loadedScene?.dress(kingdom) }
        research.recordSeal()
        return item
    }

    func practice(_ technique: Technique?, against opponent: EnemyRole? = nil) {
        guard !adBusy, !playtestEnabled,
              opponent.map({ EnemyRole.bestiary.contains($0) }) ?? kingdom.projects.contains(.forge),
              [.title, .result, .practiceResult].contains(phase) else { return }
        research.setMenuVisible(false)
        plan = RoadPlan(kingdom: kingdom, reserved: technique, practice: true, opponent: opponent,
                        simpleControls: simpleControls)
        run = RunDisplay()
        receipt = nil
        fire = nil
        backgroundedDuringRun = false
        scene.dress(kingdom)
        phase = .playing
        scene.start(seed: 0, order: .fixed, plan: plan)
    }

    func repeatPractice() {
        guard phase == .practiceResult, let plan, plan.practice else { return }
        practice(plan.reserved, against: plan.opponent)
    }

    func chooseFire(_ technique: Technique?, replacing: Technique? = nil, heal: Bool = false, shield: Bool = false) {
        guard phase == .watchfire, fire != nil,
              scene.resolveFire(technique, replacing: replacing, heal: heal, shield: shield) else { return }
        fire = nil
        newMoonsteel = false
        phase = .paused
        if UIApplication.shared.applicationState == .active { resume() }
    }

    private func receiveProgress(_ rewards: [KingdomEvent]) {
        guard phase == .playing, !isPractice, !playtestEnabled else { return }
        var updated = kingdom
        for reward in rewards { updated.apply(reward) }
        guard kingdom != updated, updated.save(to: defaults) else { return }
        newMoonsteel = kingdom.moonsteelRank == 0 && updated.moonsteelRank == 1
        let changedLook = kingdom.equipped != updated.equipped || kingdom.moonsteelRank != updated.moonsteelRank
        defer {
            kingdom = updated
            if changedLook { scene.dress(updated) }
        }
        if simpleControls {
            if kingdom.seals < updated.seals {
                scene.showReward("chest_open")
            } else if newMoonsteel {
                scene.showReward("arc03")
            } else if !kingdom.crewRescued && updated.crewRescued {
                scene.showReward("chest_closed")
            }
            return
        }
        var notices: [String] = []
        let atFire = rewards.contains { if case .fire = $0 { return true }; return false }
        if kingdom.seals < updated.seals {
            if atFire { notices.append("Forge Seal earned") }
            else { scene.announce("Forge Seal earned") }
        }
        if rewards.contains(.delivery) { notices.append("Ration in the next guarded chest") }
        if let banner = updated.latestBanner, rewards.contains(.banner(banner)) {
            notices.append(banner.charter.title + " banner won")
        }
        fireReward = notices.isEmpty ? nil : notices.joined(separator: "  /  ")
        if !kingdom.crewRescued && updated.crewRescued {
            scene.announce("Mara and Ivo rescued  +2")
        } else if updated.supplies > kingdom.supplies && !atFire {
            let amount = updated.supplies - kingdom.supplies
            scene.announce(amount == 1 ? "+1 supply" : "+\(amount) supplies")
        }
    }
}
