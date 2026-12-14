import XCTest
@testable import KnightScrollCore

final class MarchReceiptTests: XCTestCase {
    func testSpendingInTownAndThenRevivingKeepsBothEarnings() {
        var town = Kingdom()
        town.beginMarch()
        let start = town
        XCTAssertTrue(town.apply(.rescue))
        for index in 1...3 {
            XCTAssertTrue(town.apply(.fire(index: index, district: .wall)))
        }
        let first = MarchReceipt(from: start, to: town)
        XCTAssertTrue(first.rescuedCrew)
        XCTAssertEqual(first.supplies, 5)
        XCTAssertEqual(first.seals, 1)

        XCTAssertTrue(town.build(.bridge))
        XCTAssertEqual(town.openSeal(choice: .jade, directChoice: true), .jade)
        XCTAssertEqual(town.supplies, 3)
        XCTAssertEqual(town.seals, 0)
        XCTAssertEqual(MarchReceipt(from: start, to: town), first)

        // A revive is still the original march. A repeated fire pays nothing.
        XCTAssertFalse(town.apply(.fire(index: 3, district: .wall)))
        for index in 4...6 {
            XCTAssertTrue(town.apply(.fire(index: index, district: .gatehouse)))
        }
        let revived = MarchReceipt(from: start, to: town)
        XCTAssertEqual(revived.supplies, 8)
        XCTAssertEqual(revived.seals, 2)
        XCTAssertTrue(revived.rescuedCrew)
        XCTAssertEqual(first.seals, 1)
    }

    func testNewMarchAndCappedRewards() {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for index in 1...50 {
            town.apply(.fire(index: index, district: .wall))
        }
        XCTAssertEqual(town.openSeal(choice: .solar, directChoice: true), .solar)
        town.beginMarch()
        let start = town
        for index in 1...4 {
            town.apply(.fire(index: index, district: .wall))
        }
        let last = MarchReceipt(from: start, to: town)
        XCTAssertFalse(last.rescuedCrew)
        XCTAssertEqual(last.supplies, 0)
        XCTAssertEqual(last.seals, 1)
        town.beginMarch()
        let completed = town
        for index in 1...3 {
            town.apply(.fire(index: index, district: .wall))
        }
        XCTAssertEqual(MarchReceipt(from: completed, to: town).seals, 0)
    }
}
