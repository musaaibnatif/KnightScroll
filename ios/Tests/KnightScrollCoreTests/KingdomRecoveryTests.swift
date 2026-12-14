import Foundation
import XCTest
@testable import KnightScrollCore

final class KingdomRecoveryTests: XCTestCase {
    private func townWithSeals() -> Kingdom {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for index in 1...6 {
            town.apply(.fire(index: index, district: .wall))
        }
        return town
    }

    func testInterruptedPurchaseRepairsTheOlderCopyBeforeNextSave() throws {
        let name = "KnightScroll.recovery." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        var town = townWithSeals()
        XCTAssertTrue(town.save(to: defaults))
        XCTAssertTrue(town.build(.bridge))
        let piece = try XCTUnwrap(town.sealPreview.first)
        XCTAssertEqual(town.openSeal(choice: piece, directChoice: true), piece)
        XCTAssertTrue(town.equip(piece))

        // Simulate an interruption after the primary write but before the recovery
        // copy. A successful launch must make the newer purchase safe on both sides.
        let current = try JSONEncoder().encode(town)
        defaults.set(current, forKey: Kingdom.saveKey)
        XCTAssertEqual(Kingdom.load(from: defaults), town)
        defaults.set(Data(current.prefix(12)), forKey: Kingdom.saveKey)
        XCTAssertEqual(Kingdom.load(from: defaults), town)
        defaults.removeObject(forKey: Kingdom.recoveryKey)
        XCTAssertEqual(Kingdom.load(from: defaults), town)
        XCTAssertNil(defaults.object(forKey: Kingdom.saveKey + ".damaged"))
        XCTAssertNil(defaults.object(forKey: Kingdom.recoveryKey + ".damaged"))
    }

    func testUnrecoverableSavesSurviveStartingANewMarch() throws {
        let name = "KnightScroll.recovery." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(Kingdom.load(from: defaults), Kingdom())
        XCTAssertNil(defaults.object(forKey: Kingdom.saveKey + ".damaged"))
        let raw = try JSONEncoder().encode(townWithSeals())
        for length in [12, 24] {
            let primary = Data(raw.prefix(length))
            let secondary = Data(raw.suffix(length))
            defaults.set(primary, forKey: Kingdom.saveKey)
            defaults.set(secondary, forKey: Kingdom.recoveryKey)
            var next = Kingdom.load(from: defaults)
            XCTAssertEqual(next, Kingdom())
            next.beginMarch()
            XCTAssertTrue(next.save(to: defaults))
            XCTAssertEqual(Kingdom.load(from: defaults), next)
            XCTAssertEqual(defaults.data(forKey: Kingdom.saveKey + ".damaged"), primary)
            XCTAssertEqual(defaults.data(forKey: Kingdom.recoveryKey + ".damaged"), secondary)
        }
    }

    func testRepairInvalidSuggestionsWithoutAlteringPurchasesOrRerollingOnRelaunch() throws {
        let name = "KnightScroll.recovery." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var town = townWithSeals()
        XCTAssertTrue(town.build(.ferry))
        XCTAssertEqual(town.openSeal(choice: .wisp, directChoice: true), .wisp)
        XCTAssertTrue(town.equip(.wisp))
        let raw = try JSONEncoder().encode(town)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        object["deal"] = ["wisp", "ember", "ember"]
        let damaged = try JSONSerialization.data(withJSONObject: object)
        defaults.set(damaged, forKey: Kingdom.saveKey)
        defaults.set(damaged, forKey: Kingdom.recoveryKey)
        let repaired = Kingdom.load(from: defaults)
        XCTAssertEqual(repaired.sealPreview.count, 3)
        XCTAssertEqual(Set(repaired.sealPreview).count, 3)
        XCTAssertTrue(repaired.owned.isDisjoint(with: repaired.sealPreview))
        XCTAssertEqual(repaired.equipped, town.equipped)
        XCTAssertEqual(repaired.owned, town.owned)
        XCTAssertEqual(repaired.seals, town.seals)
        XCTAssertEqual(repaired.projects, town.projects)
        XCTAssertEqual(repaired.supplies, town.supplies)
        XCTAssertEqual(Kingdom.load(from: defaults), repaired)
        defaults.removeObject(forKey: Kingdom.saveKey)
        XCTAssertEqual(Kingdom.load(from: defaults), repaired)
    }
}
