import Combine
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

enum RewardedAdOutcome {
    case earned, closedWithoutReward, failed
}

@MainActor
final class RewardedAds: NSObject, ObservableObject, FullScreenContentDelegate {
    @Published private(set) var isReady = false
    @Published private(set) var privacyOptionsRequired = false
    @Published private(set) var lastImpressionID: String?
    @Published private(set) var lastImpressionDate: Date?
    var onImpression: (() -> Void)?
    var canPresentConsent: () -> Bool = { false }

    private enum Fixture { case success, cancel }
    private let fixture: Fixture?
    private let unitID: String?
    var isConfigured: Bool { fixture != nil || unitID != nil }

    private var enabled = false
    private var generation = 0
    private var consentComplete = false
    private var checkingConsent = false
    private var pendingForm: ConsentForm?
    private var showingPrivacyOptions = false
    private var sdkStarted = false
    private var loading = false
    private var retry: Task<Void, Never>?
    private var retryDelay = 5
    private var cached: RewardedAd?
    private var loadedAt: Date?
    private var presenting: RewardedAd?
    private var result: ((RewardedAdOutcome) -> Void)?
    private var earned = false
    private var impressionRecorded = false

    override init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ui-test-reward-success") { fixture = .success }
        else if args.contains("-ui-test-reward-cancel") { fixture = .cancel }
        else { fixture = nil }
        // Never use a publisher's live placement during development.
        unitID = args.contains("-ui-test-disable-ads") || fixture != nil ? nil :
            "ca-app-pub-3940256099942544/1712485313"
        #else
        fixture = nil
        let info = Bundle.main.infoDictionary ?? [:]
        let app = info["GADApplicationIdentifier"] as? String ?? ""
        let unit = info["KnightScrollRewardedUnitID"] as? String ?? ""
        let demoPublisher = "ca-app-pub-3940256099942544"
        let validPair = app.range(of: #"^ca-app-pub-[0-9]{16}~[0-9]{10}$"#, options: .regularExpression) != nil &&
            unit.range(of: #"^ca-app-pub-[0-9]{16}/[0-9]{10}$"#, options: .regularExpression) != nil &&
            !app.hasPrefix(demoPublisher) && !unit.hasPrefix(demoPublisher) &&
            app.split(separator: "~").first == unit.split(separator: "/").first
        unitID = validPair ? unit : nil
        #endif
        super.init()
    }

    /// Called when advertising is eligible and again on returning to the title.
    func start() {
        guard isConfigured else { return }
        enabled = true
        if fixture != nil { isReady = result == nil; return }
        advance()
    }

    func stop() {
        enabled = false
        generation += 1
        cancelTimer()
        isReady = false
        cached = nil
        pendingForm = nil
        checkingConsent = false
        consentComplete = false
        loading = false
        // Preserve the delegate and callback of an already presented ad until dismissal.
    }

    private func advance() {
        guard enabled, !checkingConsent, !showingPrivacyOptions, retry == nil, presenting == nil else { return }
        if let form = pendingForm {
            guard canPresentConsent(), let controller = Self.presenter() else { return }
            pendingForm = nil
            checkingConsent = true
            let version = generation
            form.present(from: controller) { [weak self] error in
                Task { @MainActor in
                    guard let self, self.generation == version else { return }
                    self.checkingConsent = false
                    self.finishConsent(error)
                }
            }
        } else if !consentComplete {
            requestConsent()
        } else {
            load()
        }
    }

    private func requestConsent() {
        guard Self.presenter() != nil else { self.scheduleRetry(); return }
        self.checkingConsent = true
        let version = self.generation
        ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { [weak self] error in
            Task { @MainActor in
                guard let self, self.generation == version else { return }
                self.privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
                if error != nil || ConsentInformation.shared.consentStatus != .required {
                    self.checkingConsent = false
                    self.finishConsent(error)
                    return
                }
                // Loading a form may take long enough for the player to start a march.
                // Check title eligibility again immediately before presenting the loaded form.
                ConsentForm.load { [weak self] form, error in
                    Task { @MainActor in
                        guard let self, self.generation == version else { return }
                        self.checkingConsent = false
                        guard let form, error == nil else { self.scheduleRetry(); return }
                        self.pendingForm = form
                        self.advance()
                    }
                }
            }
        }
    }

    private func finishConsent(_ error: Error?) {
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        guard error == nil else { scheduleRetry(); return }
        guard ConsentInformation.shared.canRequestAds else { return }
        consentComplete = true
        retryDelay = 5
        if !sdkStarted {
            let configuration = MobileAds.shared.requestConfiguration
            configuration.publisherPrivacyPersonalizationState = .disabled
            configuration.setPublisherFirstPartyIDEnabled(false)
            configuration.coarseLocationCollectionEnabled = false
            configuration.maxAdContentRating = .general
            MobileAds.shared.start()
            sdkStarted = true
        }
        advance()
    }

    func showPrivacyOptions() {
        guard fixture == nil, privacyOptionsRequired, !showingPrivacyOptions, !checkingConsent,
              presenting == nil, let controller = Self.presenter() else { return }
        showingPrivacyOptions = true
        generation += 1
        cancelTimer()
        pendingForm = nil
        cached = nil
        isReady = false
        loading = false
        consentComplete = false
        Task {
            do {
                try await ConsentForm.presentPrivacyOptionsForm(from: controller)
                showingPrivacyOptions = false
                if enabled { finishConsent(nil) }
            } catch {
                showingPrivacyOptions = false
                if enabled { scheduleRetry() }
            }
            privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        }
    }

    private func load() {
        guard let unitID, cached == nil, !loading, ConsentInformation.shared.canRequestAds else { return }
        guard UIApplication.shared.applicationState == .active else { scheduleRetry(); return }
        loading = true
        let version = generation
        let request = Request()
        let extras = Extras()
        extras.additionalParameters = ["npa": "1", "rdp": "1"]
        request.register(extras)
        Task {
            do {
                let ad = try await RewardedAd.load(with: unitID, request: request)
                guard version == generation, enabled else { return }
                loading = false
                guard ConsentInformation.shared.canRequestAds else { return }
                ad.fullScreenContentDelegate = self
                cached = ad
                loadedAt = Date()
                retryDelay = 5
                isReady = true
                // Google recommends replacing full-screen ads before their one-hour expiry.
                setTimer(seconds: 55 * 60) { [weak self] in
                    self?.cached = nil
                    self?.isReady = false
                    self?.advance()
                }
            } catch {
                guard version == generation, enabled else { return }
                loading = false
                scheduleRetry()
            }
        }
    }

    func present(completion: @escaping (RewardedAdOutcome) -> Void) {
        guard enabled, isReady, result == nil, let controller = Self.presenter() else {
            completion(.failed)
            return
        }
        isReady = false
        if let fixture {
            result = completion
            recordImpression(id: nil)
            Task { @MainActor in
                finishPresentation(enabled ? (fixture == .success ? .earned : .closedWithoutReward) : .failed)
            }
            return
        }

        cancelTimer()
        guard let ad = cached, let loadedAt, Date().timeIntervalSince(loadedAt) < 3600,
              ConsentInformation.shared.canRequestAds else {
            cached = nil
            completion(.failed)
            advance()
            return
        }
        cached = nil
        presenting = ad
        result = completion
        earned = false
        impressionRecorded = false
        ad.present(from: controller) { [weak self, weak ad] in
            guard let self, let ad, presenting === ad else { return }
            earned = true
        }
    }

    func adDidRecordImpression(_ ad: FullScreenPresentingAd) {
        guard let presenting, presenting === (ad as AnyObject), !impressionRecorded else { return }
        impressionRecorded = true
        recordImpression(id: presenting.responseInfo.responseIdentifier)
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        guard let presenting, presenting === (ad as AnyObject) else { return }
        finishPresentation(enabled ? (earned ? .earned : .closedWithoutReward) : .failed)
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        guard let presenting, presenting === (ad as AnyObject) else { return }
        finishPresentation(.failed)
    }

    private func recordImpression(id: String?) {
        lastImpressionID = id
        lastImpressionDate = Date()
        onImpression?()
    }

    private func finishPresentation(_ outcome: RewardedAdOutcome) {
        guard let callback = result else { return }
        result = nil
        presenting = nil
        earned = false
        callback(outcome)
        guard enabled else { return }
        if fixture != nil { isReady = true } else { advance() }
    }

    private func scheduleRetry() {
        guard enabled, retry == nil else { return }
        let seconds = retryDelay
        retryDelay = min(120, retryDelay * 2)
        setTimer(seconds: seconds) { [weak self] in self?.advance() }
    }

    private func setTimer(seconds: Int, action: @escaping @MainActor () -> Void) {
        cancelTimer()
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, enabled else { return }
            retry = nil
            action()
        }
    }

    private func cancelTimer() { retry?.cancel(); retry = nil }

    private static func presenter() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil }),
              var controller = scene.keyWindow?.rootViewController else { return nil }
        while let next = controller.presentedViewController { controller = next }
        guard !controller.isBeingDismissed, !controller.isBeingPresented, controller.viewIfLoaded?.window != nil
        else { return nil }
        return controller
    }
}
