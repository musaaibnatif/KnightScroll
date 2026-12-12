import Foundation
import XCTest
@testable import KnightScrollCore

final class KingdomStudyTests: XCTestCase {
    func testOptInChoiceStableAcrossRestartAndWithdrawalClearsOnlyStudy() throws {
        let name = "Greywatch.\(UUID())"
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        var home = Kingdom()
        home.apply(.rescue)
        home.save(to: store)
        let study = KingdomStudy(defaults: store, now: Date.init, coin: { true })
        study.beginRun()
        XCTAssertNil(try study.exportJSON())
        study.enroll(in: .firstRepair)
        study.enroll(in: .seals)
        XCTAssertEqual(study.automaticRepair, .bridge)
        let again = KingdomStudy(defaults: store, now: Date.init, coin: { false })
        XCTAssertEqual(again.automaticRepair, .bridge)
        again.recordRepair(.bridge)
        XCTAssertNil(again.automaticRepair)
        again.withdraw()
        XCTAssertNil(try KingdomStudy(defaults: store).exportJSON())
        XCTAssertEqual(Kingdom.load(from: store), home)
    }

    func testDirectChoiceAndReportingWithForegroundTimeAndReturnWindow() throws {
        let name = "Greywatch.\(UUID())"
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 100)
        let study = KingdomStudy(defaults: store, now: { date }, coin: { true })
        study.enroll(in: .seals)
        XCTAssertTrue(study.directPicks)
        study.setMenuVisible(true)
        date.addTimeInterval(14)
        study.setMenuVisible(false)
        date.addTimeInterval(60)
        study.beginRun()
        study.beginRun()
        study.endRun(meters: 73, defeated: false)
        study.endRun(meters: 10, defeated: true)
        study.recordSeal()
        date.addTimeInterval(30)
        study.beginRun()
        date.addTimeInterval(7 * 86_400)
        study.recordResume()
        study.endRun(meters: 13, defeated: true)
        let json = try XCTUnwrap(study.exportJSON())
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(report["secondMarchWithin24Hours"] as? Bool, true)
        XCTAssertEqual(report["returnedOnDay7"] as? Bool, true)
        XCTAssertNil(report["enrolledAt"])
        let counts = try XCTUnwrap(report["counts"] as? [String: Int])
        XCTAssertEqual(counts["runsStarted"], 2)
        XCTAssertEqual(counts["defeatsBeforeCrossing"], 1)
        XCTAssertEqual(counts["exitsBetweenCrossingAndFire"], 1)
        XCTAssertEqual(counts["menuSeconds"], 14)
        XCTAssertEqual(counts["sealsOpened"], 1)
    }
}
