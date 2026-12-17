import Combine
import Foundation

enum RewardedAdOutcome {
    case earned, closedWithoutReward, failed
}

/// The game never links an advertising SDK. The simulator-only AdQA project
/// supplies its own implementation. Debug UI tests can still check how the
/// game responds to a completed or cancelled offer without a network request.
@MainActor
final class RewardedAds: ObservableObject {
    @Published private(set) var isReady = false
    let privacyOptionsRequired = false
    let lastImpressionID: String? = nil
    private(set) var lastImpressionDate: Date?
    var onImpression: (() -> Void)?
    var canPresentConsent: () -> Bool = { false }

    private let fixture: RewardedAdOutcome?
    var isConfigured: Bool { fixture != nil }

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ui-test-classic"), args.contains("-ui-test-reward-success") {
            fixture = .earned
        } else if args.contains("-ui-test-classic"), args.contains("-ui-test-reward-cancel") {
            fixture = .closedWithoutReward
        } else {
            fixture = nil
        }
        #else
        fixture = nil
        #endif
    }

    func start() { isReady = isConfigured }
    func stop() { isReady = false }
    func showPrivacyOptions() {}

    func present(completion: @escaping (RewardedAdOutcome) -> Void) {
        guard isReady, let fixture else { completion(.failed); return }
        isReady = false
        lastImpressionDate = Date()
        onImpression?()
        Task { @MainActor in
            completion(fixture)
            isReady = true
        }
    }
}
