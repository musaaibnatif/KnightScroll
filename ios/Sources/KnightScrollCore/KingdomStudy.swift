import Foundation

/// One opt-in experiment at a time, owned by the game coordinator. Only the
/// coordinator changes the kingdom. This recorder never spends supplies or seals.
public final class KingdomStudy {
    public enum Experiment: String, CaseIterable, Codable, Sendable {
        case firstRepair, seals
    }

    private enum Arm: String, Codable {
        case chosenRepair, automaticRepair, sealDraws, directPicks

        var experiment: Experiment {
            switch self {
            case .chosenRepair, .automaticRepair: .firstRepair
            case .sealDraws, .directPicks: .seals
            }
        }
    }

    private struct Counts: Codable {
        var runsStarted = 0
        var runsEnded = 0
        var defeatsBeforeCrossing = 0
        var exitsBeforeCrossing = 0
        var exitsBetweenCrossingAndFire = 0
        var menuSeconds: TimeInterval = 0
        var firstRepair: Project?
        var sealsOpened = 0
    }

    private struct Enrollment: Codable {
        let participantID: UUID
        let enrolledAt: Date
        let arm: Arm
        let assignedCrossing: Project?
        var firstRun: Date?
        var secondMarchWithin24Hours = false
        var returnedOnDay7 = false
        var counts = Counts()
    }

    /// Local timestamps and session state stay on the device.
    private struct Report: Encodable {
        let schemaVersion = 1
        let participantID: UUID
        let experiment: Experiment
        let arm: Arm
        let assignedCrossing: Project?
        let counts: Counts
        let secondMarchWithin24Hours: Bool
        let first24HoursComplete: Bool
        let returnedOnDay7: Bool
        let day7WindowComplete: Bool
    }

    private static let key = "knightscroll.kingdomStudy.v1"
    private static let day: TimeInterval = 86_400
    private let defaults: UserDefaults
    private let now: () -> Date
    private let coin: () -> Bool
    private var enrollment: Enrollment?
    private var menuSince: Date?
    private var running = false

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, now: Date.init, coin: Bool.random)
    }

    init(defaults: UserDefaults, now: @escaping () -> Date, coin: @escaping () -> Bool) {
        self.defaults = defaults
        self.now = now
        self.coin = coin
        if let data = defaults.data(forKey: Self.key) {
            enrollment = try? JSONDecoder().decode(Enrollment.self, from: data)
        }
    }

    public var experiment: Experiment? { enrollment?.arm.experiment }
    public var directPicks: Bool { enrollment?.arm == .directPicks }

    /// At homecoming, build this crossing only if no project exists and the
    /// normal build rules allow it. Keep the assignment stable across launches.
    public var automaticRepair: Project? {
        guard let enrollment, enrollment.arm == .automaticRepair, enrollment.counts.firstRepair == nil,
              let project = enrollment.assignedCrossing, project == .bridge || project == .ferry else { return nil }
        return project
    }

    public func enroll(in experiment: Experiment) {
        guard enrollment == nil else { return }
        let arm: Arm = switch experiment {
        case .firstRepair: coin() ? .automaticRepair : .chosenRepair
        case .seals: coin() ? .directPicks : .sealDraws
        }
        let crossing: Project? = arm == .automaticRepair ? (coin() ? .bridge : .ferry) : nil
        enrollment = Enrollment(participantID: UUID(), enrolledAt: now(), arm: arm, assignedCrossing: crossing)
        save()
    }

    public func withdraw() {
        enrollment = nil
        running = false
        menuSince = nil
        defaults.removeObject(forKey: Self.key)
    }

    /// Count foreground menu time only. Call with false before backgrounding.
    public func setMenuVisible(_ visible: Bool) {
        guard enrollment != nil else { return }
        if visible {
            if menuSince == nil { menuSince = now() }
        } else if let start = menuSince {
            menuSince = nil
            enrollment?.counts.menuSeconds += max(0, now().timeIntervalSince(start))
            save()
        }
    }

    /// A retry is a fresh march. Revives and practice are excluded. The 24-hour
    /// denominator includes all assigned participants, even those with no runs.
    public func beginRun() {
        guard enrollment != nil, !running else { return }
        setMenuVisible(false)
        running = true
        let time = now()
        guard var state = enrollment else { return }
        if state.firstRun == nil { state.firstRun = time }
        if state.counts.runsStarted == 1 {
            state.secondMarchWithin24Hours = (0..<Self.day).contains(time.timeIntervalSince(state.enrolledAt))
        }
        state.counts.runsStarted += 1
        if Self.playDay(state, at: time) == 7 { state.returnedOnDay7 = true }
        enrollment = state
        save()
    }

    public func recordResume() {
        guard running, let state = enrollment, !state.returnedOnDay7, Self.playDay(state, at: now()) == 7 else { return }
        enrollment?.returnedOnDay7 = true
        save()
    }

    /// Explicit returns to the gate and defeats are distinct. An interrupted
    /// attempt remains in runsStarted and is never guessed to be a voluntary exit.
    public func endRun(meters: Int, defeated: Bool) {
        guard running else { return }
        running = false
        enrollment?.counts.runsEnded += 1
        if meters < 70 {
            if defeated { enrollment?.counts.defeatsBeforeCrossing += 1 }
            else { enrollment?.counts.exitsBeforeCrossing += 1 }
        } else if meters < 120, !defeated {
            enrollment?.counts.exitsBetweenCrossingAndFire += 1
        }
        save()
    }

    public func recordRepair(_ project: Project) {
        guard experiment == .firstRepair, enrollment?.counts.firstRepair == nil,
              project == .bridge || project == .ferry else { return }
        enrollment?.counts.firstRepair = project
        save()
    }

    public func recordSeal() {
        guard experiment == .seals else { return }
        enrollment?.counts.sealsOpened += 1
        save()
    }

    public func exportJSON() throws -> String? {
        guard let state = enrollment else { return nil }
        let time = now()
        var counts = state.counts
        if let start = menuSince { counts.menuSeconds += max(0, time.timeIntervalSince(start)) }
        let report = Report(
            participantID: state.participantID, experiment: state.arm.experiment, arm: state.arm,
            assignedCrossing: state.assignedCrossing, counts: counts,
            secondMarchWithin24Hours: state.secondMarchWithin24Hours,
            first24HoursComplete: time.timeIntervalSince(state.enrolledAt) >= Self.day,
            returnedOnDay7: state.returnedOnDay7, day7WindowComplete: Self.playDay(state, at: time) > 7
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(report), as: UTF8.self)
    }

    /// Match the existing playtest's UTC calendar days. Only active play counts.
    private static func playDay(_ state: Enrollment, at date: Date) -> Double {
        guard let first = state.firstRun else { return 0 }
        return floor(date.timeIntervalSince1970 / day) - floor(first.timeIntervalSince1970 / day)
    }

    private func save() {
        guard let enrollment, let data = try? JSONEncoder().encode(enrollment) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
