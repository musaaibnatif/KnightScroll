import Foundation
import XCTest
@testable import KnightScrollCore

final class PlaytestTests: XCTestCase {
    private struct Report: Decodable {
        let participantID: UUID
        let openerVariant: OpenerVariant
        let counts: [String: Int]
        let firstRun: [String: Bool]
        let daysSinceFirstRun: Int?
        let day7WindowComplete: Bool
        let returnedOnDay7: Bool
    }

    private final class Context {
        let suite = "KnightScroll.playtest.tests." + UUID().uuidString
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        lazy var defaults = UserDefaults(suiteName: suite)!

        func recorder(assigning variant: OpenerVariant = .gentler) -> PlaytestRecorder {
            PlaytestRecorder(defaults: defaults, now: { self.now }, chooseVariant: { variant })
        }

        deinit { defaults.removePersistentDomain(forName: suite) }
    }

    private func report(_ recorder: PlaytestRecorder) throws -> Report {
        let json = try XCTUnwrap(recorder.exportJSON())
        return try JSONDecoder().decode(Report.self, from: Data(json.utf8))
    }

    func testConsentPersistenceAndErasure() throws {
        let context = Context()
        let recorder = context.recorder()
        recorder.beginRun()
        XCTAssertFalse(recorder.isEnabled)
        XCTAssertEqual(recorder.openerVariant, .original)
        XCTAssertNil(try recorder.exportJSON())
        recorder.setEnabled(true)
        let initial = try report(recorder)
        XCTAssertEqual(initial.counts["runsStarted"], 0)
        XCTAssertEqual(initial.openerVariant, .gentler)
        XCTAssertNil(initial.daysSinceFirstRun)

        let relaunched = context.recorder(assigning: .original)
        relaunched.setEnabled(true)
        XCTAssertEqual(try report(relaunched).participantID, initial.participantID)
        XCTAssertEqual(relaunched.openerVariant, .gentler)
        relaunched.setEnabled(false)
        XCTAssertNil(try context.recorder().exportJSON())
        relaunched.setEnabled(true)
        XCTAssertNotEqual(try report(relaunched).participantID, initial.participantID)
        XCTAssertEqual(relaunched.openerVariant, .original)
    }

    func testEncounterAndDefeatAnswersCountOnlyOncePerEligibleRun() throws {
        let context = Context()
        let recorder = context.recorder()
        recorder.setEnabled(true)
        recorder.beginRun()
        recorder.beginRun()
        recorder.recordFirstEncounterCleared() // No start yet.
        recorder.recordFirstEncounterStarted()
        recorder.recordFirstEncounterStarted()
        recorder.endRun(defeated: true)
        recorder.endRun(defeated: true)
        recorder.recordFirstEncounterCleared() // Run ended.
        recorder.recordDefeatUnderstanding(false)
        recorder.recordDefeatUnderstanding(true) // Already answered.
        recorder.beginRun(isRetry: true)
        recorder.recordFirstEncounterStarted()
        recorder.recordFirstEncounterCleared()
        recorder.recordFirstEncounterCleared()
        recorder.endRun(defeated: false)
        recorder.recordDefeatUnderstanding(true) // No defeat.
        let result = try report(recorder)
        XCTAssertEqual(result.counts, [
            "runsStarted": 2, "immediateReplays": 1, "defeats": 1,
            "firstEncountersStarted": 2, "firstEncountersCleared": 1,
            "understoodDefeats": 0, "unclearDefeats": 1
        ])
        XCTAssertEqual(result.firstRun, [
            "reachedOpening": true, "clearedOpening": false, "immediatelyReplayed": true
        ])
    }

    func testDaySevenUsesActivePlayAndClosesOnlyAfterEntireUTCDay() throws {
        let context = Context()
        let recorder = context.recorder()
        recorder.setEnabled(true)
        recorder.beginRun()
        context.now.addTimeInterval(7 * 86_400)
        let onDay7 = try report(recorder)
        XCTAssertEqual(onDay7.daysSinceFirstRun, 7)
        XCTAssertFalse(onDay7.day7WindowComplete)
        XCTAssertFalse(onDay7.returnedOnDay7) // Exporting is not playing.
        recorder.recordResume()
        XCTAssertTrue(try report(recorder).returnedOnDay7)
        context.now.addTimeInterval(86_400)
        let mature = try report(context.recorder())
        XCTAssertTrue(mature.day7WindowComplete)
        XCTAssertTrue(mature.returnedOnDay7)
    }

    func testActivityAfterDaySevenDoesNotCountAsDaySevenReturn() throws {
        let context = Context()
        let recorder = context.recorder()
        recorder.setEnabled(true)
        recorder.beginRun()
        recorder.endRun(defeated: true)
        context.now.addTimeInterval(7 * 86_400)
        recorder.recordResume() // No active run.
        context.now.addTimeInterval(86_400)
        recorder.beginRun()
        let late = try report(recorder)
        XCTAssertTrue(late.day7WindowComplete)
        XCTAssertFalse(late.returnedOnDay7)
        XCTAssertFalse(try XCTUnwrap(late.firstRun["immediatelyReplayed"]))
    }
}
