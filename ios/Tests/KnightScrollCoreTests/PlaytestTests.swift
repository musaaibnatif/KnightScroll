import Foundation
import XCTest
@testable import KnightScrollCore

final class PlaytestTests: XCTestCase {
    private struct Report: Decodable {
        struct Counts: Decodable {
            let runsStarted, immediateReplays, firstDuelsReached, firstDuelKills, firstDuelBypasses: Int
            let defeats, understoodDefeats, unclearDefeats: Int
            let frustrationRatings: [Int]
        }
        struct FirstRun: Decodable {
            let reachedFirstDuel, immediatelyReplayed: Bool
            let firstDuelOutcome: String?
        }
        let schemaVersion: Int
        let participantID: UUID
        let study: PlaytestStudy
        let variant: String
        let counts: Counts
        let firstRun: FirstRun
        let startedSecondRun: Bool
        let daysSinceFirstRun: Int?
        let day7WindowComplete, returnedOnDay7: Bool
    }

    private final class Context {
        let suite = "KnightScroll.playtest.tests." + UUID().uuidString
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        lazy var defaults = UserDefaults(suiteName: suite)!

        func recorder(treatment: Bool = true) -> PlaytestRecorder {
            PlaytestRecorder(defaults: defaults, now: { self.now }, chooseTreatment: { treatment })
        }

        deinit { defaults.removePersistentDomain(forName: suite) }
    }

    private func report(_ recorder: PlaytestRecorder) throws -> Report {
        let json = try XCTUnwrap(recorder.exportJSON())
        return try JSONDecoder().decode(Report.self, from: Data(json.utf8))
    }

    func testBothStudiesChangeExactlyOneFactorAndPersistEnrollment() throws {
        let context = Context()
        let cases: [(PlaytestStudy, Bool, Bool, Bool, String)] = [
            (.routeOrder, false, false, false, "fixedOrder"), (.routeOrder, true, true, false, "variedOrder"),
            (.feat, false, true, false, "personalBestOnly"), (.feat, true, true, true, "personalBestAndFeat")
        ]
        var previousID: UUID?
        for (study, treatment, varied, feat, variant) in cases {
            let recorder = context.recorder(treatment: treatment)
            recorder.beginRun()
            XCTAssertNil(try recorder.exportJSON())
            XCTAssertNil(recorder.study)
            XCTAssertTrue(recorder.usesVariedOrder)
            XCTAssertTrue(recorder.showsFeat)
            recorder.enroll(in: study)
            let current = try report(recorder)
            XCTAssertEqual(current.schemaVersion, 2)
            XCTAssertEqual(current.study, study)
            XCTAssertEqual(current.variant, variant)
            XCTAssertNotEqual(current.participantID, previousID)
            previousID = current.participantID
            XCTAssertEqual(recorder.usesVariedOrder, varied)
            XCTAssertEqual(recorder.showsFeat, feat)
            let relaunched = context.recorder(treatment: !treatment)
            relaunched.enroll(in: study == .routeOrder ? .feat : .routeOrder)
            XCTAssertEqual(try report(relaunched).participantID, current.participantID)
            XCTAssertEqual(try report(relaunched).variant, variant)
            XCTAssertEqual(try report(relaunched).counts.runsStarted, 0)
            XCTAssertNil(try report(relaunched).daysSinceFirstRun)
            relaunched.withdraw()
            XCTAssertFalse(context.recorder().isEnabled)
        }
    }

    func testFirstDuelOutcomesAndIndependentFeedbackAreIdempotent() throws {
        let recorder = Context().recorder()
        recorder.enroll(in: .routeOrder)
        recorder.beginRun()
        recorder.beginRun()
        recorder.recordFrustration(3)
        recorder.recordFirstDuelOutcome(killed: true) // No approach yet.
        recorder.recordFirstEncounterStarted()
        recorder.recordFirstEncounterStarted()
        recorder.recordFirstDuelOutcome(killed: false)
        recorder.recordFirstDuelOutcome(killed: true)
        recorder.endRun(defeated: true)
        recorder.endRun(defeated: true)
        recorder.recordFrustration(0)
        recorder.recordFrustration(5)
        recorder.recordFrustration(1)
        recorder.recordDefeatUnderstanding(false)
        recorder.recordDefeatUnderstanding(true)
        recorder.beginRun(isRetry: true)
        recorder.recordFirstEncounterStarted()
        recorder.recordFirstDuelOutcome(killed: true)
        recorder.endRun(defeated: true)
        recorder.beginRun()
        recorder.recordDefeatUnderstanding(true) // Previous result was skipped.
        let result = try report(recorder)
        XCTAssertTrue(result.firstRun.reachedFirstDuel)
        XCTAssertEqual(result.firstRun.firstDuelOutcome, "bypass")
        XCTAssertTrue(result.firstRun.immediatelyReplayed)
        XCTAssertTrue(result.startedSecondRun)
        XCTAssertEqual(result.counts.runsStarted, 3)
        XCTAssertEqual(result.counts.immediateReplays, 1)
        XCTAssertEqual(result.counts.firstDuelsReached, 2)
        XCTAssertEqual(result.counts.firstDuelKills, 1)
        XCTAssertEqual(result.counts.firstDuelBypasses, 1)
        XCTAssertEqual(result.counts.defeats, 2)
        XCTAssertEqual(result.counts.understoodDefeats, 0)
        XCTAssertEqual(result.counts.unclearDefeats, 1)
        XCTAssertEqual(result.counts.frustrationRatings, [0, 0, 0, 0, 1])
    }

    func testDaySevenRequiresPlayAndSecondRunMayBeDelayed() throws {
        let context = Context()
        let recorder = context.recorder()
        recorder.enroll(in: .feat)
        recorder.beginRun()
        recorder.endRun(defeated: false)
        context.now.addTimeInterval(7 * 86_400)
        recorder.recordResume() // No active run.
        let onDay7 = try report(recorder)
        XCTAssertEqual(onDay7.daysSinceFirstRun, 7)
        XCTAssertFalse(onDay7.day7WindowComplete)
        XCTAssertFalse(onDay7.returnedOnDay7)
        XCTAssertFalse(onDay7.startedSecondRun)
        let relaunched = context.recorder()
        relaunched.beginRun()
        context.now.addTimeInterval(86_400)
        let final = try report(relaunched)
        XCTAssertTrue(final.day7WindowComplete)
        XCTAssertTrue(final.returnedOnDay7)
        XCTAssertTrue(final.startedSecondRun)
        XCTAssertFalse(final.firstRun.immediatelyReplayed)
    }

    func testExistingRunCanResumeOnDaySevenButLaterReturnIsOutsideWindow() throws {
        for day in [7, 8] {
            let context = Context()
            let recorder = context.recorder()
            recorder.enroll(in: .feat)
            recorder.beginRun()
            context.now.addTimeInterval(Double(day) * 86_400)
            recorder.recordResume()
            let result = try report(recorder)
            XCTAssertEqual(result.returnedOnDay7, day == 7)
            XCTAssertFalse(result.startedSecondRun)
        }
    }

    func testLegacyConsentIsNotTransferredAndItsWindowIsFrozenAtUpgrade() throws {
        let context = Context()
        let id = UUID().uuidString
        let firstDay = Int(floor(context.now.timeIntervalSince1970 / 86_400)) - 3
        let legacy: [String: Any] = ["participantID": id, "openerVariant": "gentler",
            "counts": ["runsStarted": 2], "firstRun": ["reachedOpening": true],
            "firstRunUTCDay": firstDay, "returnedOnDay7": false]
        context.defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: "knightscroll.playtest.v1")
        let recorder = context.recorder()
        XCTAssertTrue(recorder.hasLegacyReport)
        XCTAssertFalse(recorder.isEnabled)
        XCTAssertNil(try recorder.exportJSON())
        recorder.enroll(in: .feat)
        XCTAssertNotEqual(try report(recorder).participantID.uuidString, id)
        XCTAssertEqual(try report(recorder).counts.runsStarted, 0)
        recorder.withdraw()
        context.now.addTimeInterval(10 * 86_400)
        let reopened = context.recorder()
        let json = try XCTUnwrap(reopened.exportLegacyJSON())
        let archive = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(archive["schemaVersion"] as? Int, 1)
        XCTAssertEqual(archive["participantID"] as? String, id)
        XCTAssertEqual(archive["daysSinceFirstRun"] as? Int, 3)
        XCTAssertEqual(archive["day7WindowComplete"] as? Bool, false)
        XCTAssertNil(archive["firstRunUTCDay"])
        reopened.enroll(in: .routeOrder)
        reopened.eraseLegacyReport()
        XCTAssertFalse(reopened.hasLegacyReport)
        XCTAssertNil(try reopened.exportLegacyJSON())
        XCTAssertTrue(reopened.isEnabled)
    }
}
