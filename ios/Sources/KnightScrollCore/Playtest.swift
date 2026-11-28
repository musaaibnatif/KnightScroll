import Foundation

public enum PlaytestStudy: String, Codable, CaseIterable {
    case routeOrder, feat
}

/// The app owns a single recorder on the main thread. Enrollment and sharing are explicit.
public final class PlaytestRecorder {
    private enum DuelOutcome: String, Codable { case kill, bypass }

    private struct Counts: Codable {
        var runsStarted = 0
        var immediateReplays = 0
        var firstDuelsReached = 0
        var firstDuelKills = 0
        var firstDuelBypasses = 0
        var defeats = 0
        var understoodDefeats = 0
        var unclearDefeats = 0
        var frustrationRatings = Array(repeating: 0, count: 5)
    }

    private struct FirstRun: Codable {
        var reachedFirstDuel = false
        var firstDuelOutcome: DuelOutcome?
        var immediatelyReplayed = false
    }

    private struct Enrollment: Codable {
        let participantID: UUID
        let study: PlaytestStudy
        let treatment: Bool
        var counts = Counts()
        var firstRun = FirstRun()
        var firstRunUTCDay: Int?
        var returnedOnDay7 = false

        var variant: String {
            switch study {
            case .routeOrder: return treatment ? "variedOrder" : "fixedOrder"
            case .feat: return treatment ? "personalBestAndFeat" : "personalBestOnly"
            }
        }
    }

    private struct Report: Encodable {
        let schemaVersion = 2
        let participantID: UUID
        let study: PlaytestStudy
        let variant: String
        let counts: Counts
        let firstRun: FirstRun
        let startedSecondRun: Bool
        let daysSinceFirstRun: Int?
        let day7WindowComplete: Bool
        let returnedOnDay7: Bool
    }

    private static let storageKey = "knightscroll.playtest.v2"
    private static let legacyKey = "knightscroll.playtest.v1"
    private static let legacyEndDayKey = "knightscroll.playtest.v1.archivedDay"
    private let defaults: UserDefaults
    private let now: () -> Date
    private let chooseTreatment: () -> Bool
    private var enrollment: Enrollment?
    private var running = false
    private var firstDuelStarted = false
    private var firstDuelResolved = false
    private var awaitingDefeatAnswer = false
    private var awaitingFrustrationAnswer = false

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, now: Date.init, chooseTreatment: Bool.random)
    }

    init(defaults: UserDefaults, now: @escaping () -> Date, chooseTreatment: @escaping () -> Bool) {
        self.defaults = defaults
        self.now = now
        self.chooseTreatment = chooseTreatment
        if let data = defaults.data(forKey: Self.storageKey) {
            enrollment = try? JSONDecoder().decode(Enrollment.self, from: data)
        }
        if hasLegacyReport, defaults.object(forKey: Self.legacyEndDayKey) == nil {
            defaults.set(utcDay, forKey: Self.legacyEndDayKey)
        }
    }

    public var study: PlaytestStudy? { enrollment?.study }
    public var isEnabled: Bool { enrollment != nil }
    public var usesVariedOrder: Bool { study == .routeOrder ? enrollment?.treatment == true : true }
    public var showsFeat: Bool {
        switch study {
        case .routeOrder: return false
        case .feat: return enrollment?.treatment == true
        case nil: return true
        }
    }

    /// An existing enrollment must be explicitly withdrawn before starting a different study.
    public func enroll(in study: PlaytestStudy) {
        guard !isEnabled else { return }
        enrollment = Enrollment(participantID: UUID(), study: study, treatment: chooseTreatment())
        save()
    }

    public func withdraw() {
        enrollment = nil
        running = false
        awaitingDefeatAnswer = false
        awaitingFrustrationAnswer = false
        defaults.removeObject(forKey: Self.storageKey)
    }

    /// Pass true only for a player choosing another run directly from results.
    public func beginRun(isRetry: Bool = false) {
        guard isEnabled, !running else { return }
        running = true
        awaitingDefeatAnswer = false
        awaitingFrustrationAnswer = false
        firstDuelStarted = false
        firstDuelResolved = false
        enrollment?.counts.runsStarted += 1
        if isRetry && (enrollment?.counts.runsStarted ?? 0) > 1 {
            enrollment?.counts.immediateReplays += 1
            if enrollment?.counts.runsStarted == 2 { enrollment?.firstRun.immediatelyReplayed = true }
        }
        recordActivityDay()
        save()
    }

    public func recordFirstEncounterStarted() {
        guard running, !firstDuelStarted else { return }
        firstDuelStarted = true
        enrollment?.counts.firstDuelsReached += 1
        if enrollment?.counts.runsStarted == 1 { enrollment?.firstRun.reachedFirstDuel = true }
        save()
    }

    public func recordFirstDuelOutcome(killed: Bool) {
        guard running, firstDuelStarted, !firstDuelResolved else { return }
        firstDuelResolved = true
        if killed {
            enrollment?.counts.firstDuelKills += 1
        } else {
            enrollment?.counts.firstDuelBypasses += 1
        }
        if enrollment?.counts.runsStarted == 1 { enrollment?.firstRun.firstDuelOutcome = killed ? .kill : .bypass }
        save()
    }

    /// Called when the player actively resumes an existing run after backgrounding the app.
    public func recordResume() {
        guard running else { return }
        recordActivityDay()
        save()
    }

    public func endRun(defeated: Bool) {
        guard running else { return }
        running = false
        awaitingDefeatAnswer = defeated
        awaitingFrustrationAnswer = true
        if defeated {
            enrollment?.counts.defeats += 1
            save()
        }
    }

    public func recordDefeatUnderstanding(_ understood: Bool) {
        guard awaitingDefeatAnswer else { return }
        awaitingDefeatAnswer = false
        if understood {
            enrollment?.counts.understoodDefeats += 1
        } else {
            enrollment?.counts.unclearDefeats += 1
        }
        save()
    }

    /// One optional rating per result, 1 (least frustrated) through 5 (most frustrated).
    public func recordFrustration(_ rating: Int) {
        guard awaitingFrustrationAnswer, (1...5).contains(rating) else { return }
        awaitingFrustrationAnswer = false
        enrollment?.counts.frustrationRatings[rating - 1] += 1
        save()
    }

    public func exportJSON() throws -> String? {
        guard let enrollment else { return nil }
        let days = enrollment.firstRunUTCDay.map { max(0, utcDay - $0) }
        return try Self.json(Report(
            participantID: enrollment.participantID, study: enrollment.study, variant: enrollment.variant,
            counts: enrollment.counts, firstRun: enrollment.firstRun, startedSecondRun: enrollment.counts.runsStarted >= 2,
            daysSinceFirstRun: days, day7WindowComplete: (days ?? 0) > 7, returnedOnDay7: enrollment.returnedOnDay7
        ))
    }

    public var hasLegacyReport: Bool { defaults.data(forKey: Self.legacyKey) != nil }

    /// The retired opening-windup study remains separately exportable without sharing consent with v2.
    public func exportLegacyJSON() throws -> String? {
        guard let data = defaults.data(forKey: Self.legacyKey) else { return nil }
        struct LegacyEnrollment: Decodable {
            let participantID: UUID
            let openerVariant: String
            let counts: [String: Int]
            let firstRun: [String: Bool]
            let firstRunUTCDay: Int?
            let returnedOnDay7: Bool
        }
        struct LegacyReport: Encodable {
            let schemaVersion = 1
            let archived = true
            let participantID: UUID
            let openerVariant: String
            let counts: [String: Int]
            let firstRun: [String: Bool]
            let daysSinceFirstRun: Int?
            let day7WindowComplete: Bool
            let returnedOnDay7: Bool
        }
        let old = try JSONDecoder().decode(LegacyEnrollment.self, from: data)
        let lastDay = defaults.integer(forKey: Self.legacyEndDayKey)
        let days = old.firstRunUTCDay.map { max(0, lastDay - $0) }
        return try Self.json(LegacyReport(participantID: old.participantID, openerVariant: old.openerVariant,
            counts: old.counts, firstRun: old.firstRun, daysSinceFirstRun: days,
            day7WindowComplete: (days ?? 0) > 7, returnedOnDay7: old.returnedOnDay7))
    }

    public func eraseLegacyReport() {
        defaults.removeObject(forKey: Self.legacyKey)
        defaults.removeObject(forKey: Self.legacyEndDayKey)
    }

    private static func json<T: Encodable>(_ report: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(report), as: UTF8.self)
    }

    private var utcDay: Int { Int(floor(now().timeIntervalSince1970 / 86_400)) }

    private func recordActivityDay() {
        let day = utcDay
        if let first = enrollment?.firstRunUTCDay {
            if day == first + 7 { enrollment?.returnedOnDay7 = true }
        } else {
            enrollment?.firstRunUTCDay = day
        }
    }

    private func save() {
        guard let enrollment, let data = try? JSONEncoder().encode(enrollment) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
