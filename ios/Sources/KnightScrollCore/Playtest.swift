import Foundation

public enum OpenerVariant: String, Codable {
    case original, gentler
}

/// Main-thread owned by the app. Nothing is collected until the player enrolls.
public final class PlaytestRecorder {
    private struct Counts: Codable {
        var runsStarted = 0
        var immediateReplays = 0
        var firstEncountersStarted = 0
        var firstEncountersCleared = 0
        var defeats = 0
        var understoodDefeats = 0
        var unclearDefeats = 0
    }

    private struct FirstRun: Codable {
        var reachedOpening = false
        var clearedOpening = false
        var immediatelyReplayed = false
    }

    private struct Enrollment: Codable {
        let participantID: UUID
        let openerVariant: OpenerVariant
        var counts = Counts()
        var firstRun = FirstRun()
        var firstRunUTCDay: Int?
        var returnedOnDay7 = false
    }

    private struct Report: Encodable {
        let schemaVersion = 1
        let participantID: UUID
        let openerVariant: OpenerVariant
        let counts: Counts
        let firstRun: FirstRun
        let daysSinceFirstRun: Int?
        let day7WindowComplete: Bool
        let returnedOnDay7: Bool
    }

    private static let storageKey = "knightscroll.playtest.v1"
    private let defaults: UserDefaults
    private let now: () -> Date
    private let chooseVariant: () -> OpenerVariant
    private var enrollment: Enrollment?
    private var running = false
    private var firstEncounterStarted = false
    private var firstEncounterCleared = false
    private var awaitingDefeatAnswer = false

    public convenience init() {
        self.init(defaults: .standard, now: Date.init) {
            Bool.random() ? .original : .gentler
        }
    }

    init(defaults: UserDefaults, now: @escaping () -> Date, chooseVariant: @escaping () -> OpenerVariant) {
        self.defaults = defaults
        self.now = now
        self.chooseVariant = chooseVariant
        if let data = defaults.data(forKey: Self.storageKey) {
            enrollment = try? JSONDecoder().decode(Enrollment.self, from: data)
        }
    }

    public var isEnabled: Bool { enrollment != nil }
    public var openerVariant: OpenerVariant { enrollment?.openerVariant ?? .original }

    public func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        running = false
        awaitingDefeatAnswer = false
        if enabled {
            enrollment = Enrollment(participantID: UUID(), openerVariant: chooseVariant())
            save()
        } else {
            enrollment = nil
            defaults.removeObject(forKey: Self.storageKey)
        }
    }

    /// Pass true only when starting again directly from the previous run's results.
    public func beginRun(isRetry: Bool = false) {
        guard isEnabled, !running else { return }
        running = true
        awaitingDefeatAnswer = false
        firstEncounterStarted = false
        firstEncounterCleared = false
        enrollment?.counts.runsStarted += 1
        if isRetry { enrollment?.counts.immediateReplays += 1 }
        if isRetry && enrollment?.counts.runsStarted == 2 {
            enrollment?.firstRun.immediatelyReplayed = true
        }
        recordActivityDay()
        save()
    }

    public func recordFirstEncounterStarted() {
        guard running, !firstEncounterStarted else { return }
        firstEncounterStarted = true
        enrollment?.counts.firstEncountersStarted += 1
        if enrollment?.counts.runsStarted == 1 { enrollment?.firstRun.reachedOpening = true }
        save()
    }

    public func recordFirstEncounterCleared() {
        guard running, firstEncounterStarted, !firstEncounterCleared else { return }
        firstEncounterCleared = true
        enrollment?.counts.firstEncountersCleared += 1
        if enrollment?.counts.runsStarted == 1 { enrollment?.firstRun.clearedOpening = true }
        save()
    }

    /// Call only when the player actively resumes an ongoing run.
    public func recordResume() {
        guard running else { return }
        recordActivityDay()
        save()
    }

    public func endRun(defeated: Bool) {
        guard running else { return }
        running = false
        awaitingDefeatAnswer = defeated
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

    /// Contains cumulative counts and a random opt-in ID for deduplicating exports.
    /// Deliberately omits dates, run seeds, device details, and individual events.
    public func exportJSON() throws -> String? {
        guard let enrollment else { return nil }
        let days = enrollment.firstRunUTCDay.map { max(0, utcDay - $0) }
        let report = Report(
            participantID: enrollment.participantID,
            openerVariant: enrollment.openerVariant,
            counts: enrollment.counts,
            firstRun: enrollment.firstRun,
            daysSinceFirstRun: days,
            day7WindowComplete: (days ?? 0) > 7,
            returnedOnDay7: enrollment.returnedOnDay7
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(report), as: UTF8.self)
    }

    private var utcDay: Int {
        Int(floor(now().timeIntervalSince1970 / 86_400))
    }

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
