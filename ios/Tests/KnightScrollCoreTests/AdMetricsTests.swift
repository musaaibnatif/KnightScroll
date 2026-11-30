import Foundation
import XCTest
@testable import KnightScrollCore

// The suite has no shared test state. Each test creates its own defaults domain.
@MainActor
final class AdMetricsTests: XCTestCase, @unchecked Sendable {
    private struct Report: Decodable {
        let arm: String
        let runsStarted, activeDays, calendarDaysObserved: Int
        let daysSinceFirstRun: Int?
        let returnedOnDay1, returnedOnDay7, day1WindowComplete, day7WindowComplete: Bool
        let first7DayWindowComplete: Bool
        let earnedDuringFirst7Days: [String: Int]
        let placements: [String: [String: Int]]
    }

    private final class Context {
        let suite = "KnightScroll.ads.tests." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        // One second before midnight UTC, so a two-second step crosses a calendar day.
        var now = Date(timeIntervalSince1970: 20_001 * 86_400 - 1)

        @MainActor func metrics(randomized: Bool = false, supplies: Bool = true) -> AdMetrics {
            AdMetrics(defaults: defaults, randomized: randomized, now: { self.now }, chooseSupplies: { supplies })
        }

        deinit { defaults.removePersistentDomain(forName: suite) }
    }

    private func report(_ metrics: AdMetrics) throws -> Report {
        try JSONDecoder().decode(Report.self, from: Data(metrics.exportJSON().utf8))
    }

    private func earn(_ placement: RewardPlacement, with metrics: AdMetrics) throws {
        metrics.resetOffers()
        metrics.record(.eligible, placement: placement)
        metrics.record(.offered, placement: placement)
        let id = try XCTUnwrap(metrics.record(.requested, placement: placement))
        metrics.record(.impression, placement: placement, attemptID: id)
        metrics.record(.earned, placement: placement, attemptID: id)
        metrics.record(.applied, placement: placement, attemptID: id)
    }

    func testPreRunSupplyAndRunRemainDeduplicatedAcrossRelaunch() async throws {
        let context = Context()
        let metrics = context.metrics()
        metrics.recordActivePlay()
        XCTAssertNil(try report(metrics).daysSinceFirstRun)
        XCTAssertNil(metrics.record(.requested, placement: .supplies))
        for _ in 0..<2 {
            metrics.record(.eligible, placement: .supplies)
            metrics.record(.offered, placement: .supplies)
        }
        let attempt = try XCTUnwrap(metrics.record(.requested, placement: .supplies))
        XCTAssertEqual(metrics.record(.requested, placement: .supplies), attempt)
        for event in [AdMetricEvent.impression, .impression, .earned, .earned] {
            metrics.record(event, placement: .supplies, attemptID: attempt)
        }
        let run = UUID()
        metrics.beginRun(id: run)
        let relaunched = context.metrics()
        relaunched.beginRun(id: run)
        for _ in 0..<2 { relaunched.record(.applied, placement: .supplies, attemptID: attempt) }
        XCTAssertNil(relaunched.record(.requested, placement: .supplies, attemptID: UUID()))
        let result = try report(relaunched)
        XCTAssertEqual(result.runsStarted, 1)
        XCTAssertEqual(result.activeDays, 1)
        XCTAssertEqual(result.earnedDuringFirst7Days["supplies"], 1)
        XCTAssertEqual(result.placements["supplies"], [
            "eligible": 1, "offered": 1, "requested": 1, "impressions": 1, "earned": 1,
            "applied": 1, "failed": 0, "closedWithoutReward": 0
        ])
        XCTAssertFalse(try relaunched.exportJSON().contains(attempt.uuidString))
        XCTAssertFalse(try relaunched.exportJSON().contains(run.uuidString))
    }

    func testFailuresAndUnrewardedClosesAllowFreshAttempts() async throws {
        let metrics = Context().metrics()
        metrics.beginRun()
        metrics.record(.eligible, placement: .revive)
        metrics.record(.offered, placement: .revive)
        let failed = try XCTUnwrap(metrics.record(.requested, placement: .revive))
        metrics.record(.failed, placement: .revive, attemptID: failed)
        metrics.record(.failed, placement: .revive, attemptID: failed)
        let closed = try XCTUnwrap(metrics.record(.requested, placement: .revive))
        XCTAssertNotEqual(closed, failed)
        metrics.record(.earned, placement: .revive, attemptID: failed)
        metrics.record(.applied, placement: .revive, attemptID: closed)
        metrics.record(.impression, placement: .revive, attemptID: closed)
        metrics.record(.closedWithoutReward, placement: .revive, attemptID: closed)
        let completed = try XCTUnwrap(metrics.record(.requested, placement: .revive, attemptID: UUID()))
        for old in [failed, closed] {
            metrics.record(.closedWithoutReward, placement: .revive, attemptID: old)
            metrics.record(.earned, placement: .revive, attemptID: old)
        }
        for event in [AdMetricEvent.impression, .earned, .applied, .closedWithoutReward, .failed] {
            metrics.record(event, placement: .revive, attemptID: completed)
        }
        metrics.resetOffers()
        metrics.record(.earned, placement: .revive, attemptID: completed)
        let counts = try report(metrics).placements["revive"]
        XCTAssertEqual(counts, ["eligible": 1, "offered": 1, "requested": 3, "impressions": 2, "earned": 1,
                                "applied": 1, "failed": 1, "closedWithoutReward": 1])
    }

    func testCohortUsesUTCDaysAndCountsOnlyActualPlayForReturns() async throws {
        let context = Context()
        let metrics = context.metrics()
        try earn(.supplies, with: metrics)
        context.now.addTimeInterval(86_400)
        try earn(.supplies, with: metrics)
        metrics.beginRun()
        XCTAssertEqual(try report(metrics).earnedDuringFirst7Days["supplies"], 1)
        context.now.addTimeInterval(2)
        var result = try report(metrics)
        XCTAssertEqual(result.daysSinceFirstRun, 1)
        XCTAssertFalse(result.returnedOnDay1)
        XCTAssertFalse(result.day1WindowComplete)
        metrics.recordActivePlay()
        metrics.recordActivePlay()
        context.now.addTimeInterval(5 * 86_400)
        try earn(.revive, with: metrics)
        result = try report(metrics)
        XCTAssertTrue(result.returnedOnDay1)
        XCTAssertTrue(result.day1WindowComplete)
        XCTAssertFalse(result.first7DayWindowComplete)
        context.now.addTimeInterval(86_400)
        try earn(.revive, with: metrics)
        result = try report(metrics)
        XCTAssertTrue(result.first7DayWindowComplete)
        XCTAssertEqual(result.earnedDuringFirst7Days, ["supplies": 1, "revive": 1])
        XCTAssertEqual(result.placements["revive"]?["earned"], 2)
        XCTAssertEqual(result.activeDays, 2)
        XCTAssertFalse(result.returnedOnDay7)
        XCTAssertFalse(result.day7WindowComplete)
        metrics.beginRun()
        context.now.addTimeInterval(86_400)
        result = try report(context.metrics())
        XCTAssertTrue(result.returnedOnDay7)
        XCTAssertTrue(result.day7WindowComplete)
        XCTAssertEqual(result.runsStarted, 2)
        XCTAssertEqual(result.activeDays, 3)
        XCTAssertEqual(result.calendarDaysObserved, 9)
    }

    func testRandomizedExperimentPersistsAssignmentAndSeparatesCounters() async throws {
        for supplies in [false, true] {
            let context = Context()
            let regular = context.metrics()
            regular.beginRun()
            XCTAssertTrue(regular.allowsSupplies)
            XCTAssertEqual(try report(regular).arm, "bothPlacements")
            let experiment = context.metrics(randomized: true, supplies: supplies)
            XCTAssertEqual(experiment.allowsSupplies, supplies)
            XCTAssertEqual(try report(experiment).runsStarted, 0)
            experiment.beginRun()
            experiment.beginRun()
            try earn(.revive, with: experiment)
            experiment.record(.eligible, placement: .supplies)
            experiment.record(.offered, placement: .supplies)
            XCTAssertEqual(experiment.record(.requested, placement: .supplies) != nil, supplies)
            let reopened = context.metrics(randomized: true, supplies: !supplies)
            let reportBeforeErase = try report(reopened)
            XCTAssertEqual(reportBeforeErase.arm, supplies ? "reviveAndSupplies" : "reviveOnly")
            XCTAssertEqual(reportBeforeErase.placements["supplies"]?["eligible"], supplies ? 1 : 0)
            XCTAssertEqual(reportBeforeErase.runsStarted, 2)
            XCTAssertEqual(try report(context.metrics()).runsStarted, 1)
            reopened.erase()
            let erased = try report(context.metrics(randomized: true, supplies: !supplies))
            XCTAssertEqual(erased.arm, reportBeforeErase.arm)
            XCTAssertEqual(erased.runsStarted, 0)
            XCTAssertEqual(erased.calendarDaysObserved, 0)
            XCTAssertEqual(try report(context.metrics()).runsStarted, 0)
        }
    }
}
