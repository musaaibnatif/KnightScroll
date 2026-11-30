import Foundation

public enum RewardPlacement: String, Codable, CaseIterable, Sendable {
    case revive, supplies
}

public enum AdMetricEvent: Sendable {
    case eligible, offered, requested, impression, earned, closedWithoutReward, failed, applied
}

/// The coordinator serializes gameplay and SDK callbacks on the main actor.
@MainActor
public final class AdMetrics {
    private struct Totals: Codable {
        var eligible = 0
        var offered = 0
        var requested = 0
        var impressions = 0
        var earned = 0
        var closedWithoutReward = 0
        var failed = 0
        var applied = 0
    }

    private enum Status: String, Codable {
        case pending, earned, applied, closedWithoutReward, failed
    }

    private struct Attempt: Codable {
        let id: UUID
        var impression = false
        var status: Status = .pending
    }

    private struct Offer: Codable {
        var eligible = false
        var offered = false
        var attempt: Attempt?
    }

    private struct State: Codable {
        var runsStarted = 0
        var lastRunID: UUID?
        var firstRunDay: Int?
        var lastActiveDay: Int?
        var activeDays = 0
        var returnedOnDay1 = false
        var returnedOnDay7 = false
        var totals: [String: Totals] = [:]
        var earnedDuringFirst7Days: [String: Int] = [:]
        var pendingPreRunDay: Int?
        var pendingPreRunEarned: [String: Int] = [:]
        var offers: [String: Offer] = [:]
    }

    private struct Report: Encodable {
        let schemaVersion = 1
        let arm: String
        let runsStarted: Int
        let earnedDuringFirst7Days: [String: Int]
        let first7DayWindowComplete: Bool
        let placements: [String: Totals]
        let activeDays: Int
        let daysSinceFirstRun: Int?
        let calendarDaysObserved: Int
        let returnedOnDay1: Bool
        let day1WindowComplete: Bool
        let returnedOnDay7: Bool
        let day7WindowComplete: Bool
    }

    private enum Arm: String {
        case bothPlacements, reviveOnly, reviveAndSupplies
    }

    private static let defaultKey = "knightscroll.adMetrics.v1"
    private static let experimentKey = "knightscroll.adMetrics.experiment.v1"
    private static let assignmentKey = "knightscroll.adMetrics.experiment.arm.v1"
    private let key: String
    private let arm: Arm
    public var allowsSupplies: Bool { arm != .reviveOnly }
    private let defaults: UserDefaults
    private let now: () -> Date
    private var state: State

    public convenience init(defaults: UserDefaults = .standard, randomized: Bool = false) {
        self.init(defaults: defaults, randomized: randomized, now: Date.init, chooseSupplies: Bool.random)
    }

    init(defaults: UserDefaults, randomized: Bool = false, now: @escaping () -> Date,
         chooseSupplies: () -> Bool = Bool.random) {
        self.defaults = defaults
        self.now = now
        key = randomized ? Self.experimentKey : Self.defaultKey
        if randomized {
            if let value = defaults.string(forKey: Self.assignmentKey), let stored = Arm(rawValue: value),
               stored != .bothPlacements {
                arm = stored
            } else {
                arm = chooseSupplies() ? .reviveAndSupplies : .reviveOnly
                defaults.set(arm.rawValue, forKey: Self.assignmentKey)
            }
        } else {
            arm = .bothPlacements
        }
        state = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    /// Reuse the ID on duplicate start notifications. A retry is a new run, a revive continues its run.
    public func beginRun(id: UUID = UUID()) {
        guard state.lastRunID != id else { return }
        state.lastRunID = id
        state.runsStarted += 1
        if state.firstRunDay == nil {
            state.firstRunDay = utcDay
            if state.pendingPreRunDay == utcDay { state.earnedDuringFirst7Days = state.pendingPreRunEarned }
            state.pendingPreRunDay = nil
            state.pendingPreRunEarned.removeAll()
        }
        noteActiveDay()
        save()
    }

    /// Call when the player actively resumes gameplay. Showing a menu, an ad, or a report is not play.
    public func recordActivePlay() {
        guard state.firstRunDay != nil, noteActiveDay() else { return }
        save()
    }

    /// Start a new set of offer opportunities. Beginning a run does not erase a pre-run supplies offer.
    public func resetOffers() {
        guard !state.offers.isEmpty else { return }
        state.offers.removeAll()
        save()
    }

    /// Each offer is counted once per placement and opportunity. A retry after a failure or
    /// unrewarded close is a new request. Carry its returned ID into asynchronous SDK callbacks.
    @discardableResult
    public func record(_ event: AdMetricEvent, placement: RewardPlacement, attemptID: UUID? = nil) -> UUID? {
        guard placement != .supplies || allowsSupplies else { return nil }
        let key = placement.rawValue
        var offer = state.offers[key] ?? Offer()
        var totals = state.totals[key] ?? Totals()
        switch event {
        case .eligible:
            guard !offer.eligible else { return nil }
            offer.eligible = true
            totals.eligible += 1
        case .offered:
            guard offer.eligible, !offer.offered else { return nil }
            offer.offered = true
            totals.offered += 1
        case .requested:
            guard offer.offered else { return nil }
            if let current = offer.attempt {
                if attemptID == current.id || (attemptID == nil && current.status == .pending) { return current.id }
                guard current.status == .failed || current.status == .closedWithoutReward else { return nil }
            }
            offer.attempt = Attempt(id: attemptID ?? UUID())
            totals.requested += 1
        default:
            guard var attempt = offer.attempt, attemptID == nil || attempt.id == attemptID else { return nil }
            switch event {
            case .impression:
                guard !attempt.impression, attempt.status != .failed else { return nil }
                attempt.impression = true
                totals.impressions += 1
            case .earned:
                guard attempt.status == .pending else { return nil }
                attempt.status = .earned
                totals.earned += 1
                noteEarned(placement)
            case .closedWithoutReward:
                guard attempt.status == .pending else { return nil }
                attempt.status = .closedWithoutReward
                totals.closedWithoutReward += 1
            case .failed:
                guard attempt.status == .pending else { return nil }
                attempt.status = .failed
                totals.failed += 1
            case .applied:
                guard attempt.status == .earned else { return nil }
                attempt.status = .applied
                totals.applied += 1
            case .eligible, .offered, .requested:
                return nil
            }
            offer.attempt = attempt
        }
        state.offers[key] = offer
        state.totals[key] = totals
        save()
        return offer.attempt?.id
    }

    public func exportJSON() throws -> String {
        let days = state.firstRunDay.map { max(utcDay, state.lastActiveDay ?? $0) - $0 }
        let placements = Dictionary(uniqueKeysWithValues: RewardPlacement.allCases.map {
            ($0.rawValue, state.totals[$0.rawValue] ?? Totals())
        })
        let firstWeek = Dictionary(uniqueKeysWithValues: RewardPlacement.allCases.map {
            ($0.rawValue, state.earnedDuringFirst7Days[$0.rawValue, default: 0])
        })
        let report = Report(arm: arm.rawValue, runsStarted: state.runsStarted, earnedDuringFirst7Days: firstWeek,
                            first7DayWindowComplete: (days ?? 0) >= 7, placements: placements, activeDays: state.activeDays,
                            daysSinceFirstRun: days, calendarDaysObserved: days.map { $0 + 1 } ?? 0,
                            returnedOnDay1: state.returnedOnDay1, day1WindowComplete: (days ?? 0) > 1,
                            returnedOnDay7: state.returnedOnDay7, day7WindowComplete: (days ?? 0) > 7)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(report), as: UTF8.self)
    }

    public func erase() {
        state = State()
        defaults.removeObject(forKey: Self.defaultKey)
        defaults.removeObject(forKey: Self.experimentKey)
    }

    private var utcDay: Int { Int(floor(now().timeIntervalSince1970 / 86_400)) }

    @discardableResult
    private func noteActiveDay() -> Bool {
        guard let first = state.firstRunDay else { return false }
        let day = utcDay
        if let last = state.lastActiveDay, day <= last { return false }
        state.lastActiveDay = day
        state.activeDays += 1
        if day == first + 1 { state.returnedOnDay1 = true }
        if day == first + 7 { state.returnedOnDay7 = true }
        return true
    }

    private func noteEarned(_ placement: RewardPlacement) {
        let day = utcDay
        if let first = state.firstRunDay {
            if (0..<7).contains(day - first) {
                state.earnedDuringFirst7Days[placement.rawValue, default: 0] += 1
            }
        } else {
            // A supplies ad may finish on the title screen before the first normal run is started.
            if state.pendingPreRunDay != day {
                state.pendingPreRunDay = day
                state.pendingPreRunEarned.removeAll()
            }
            state.pendingPreRunEarned[placement.rawValue, default: 0] += 1
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: key) }
    }
}
