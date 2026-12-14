import Foundation
import XCTest
@testable import KnightScrollCore

final class GreywatchTests: XCTestCase {
    private func withDefaults(_ test: (UserDefaults) throws -> Void) throws {
        let name = "KnightScroll.greywatch.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try test(defaults)
    }

    private func town(fires: Int = 12) -> Kingdom {
        var town = Kingdom()
        town.beginMarch()
        town.apply(.rescue)
        for index in 1...fires {
            let district = District.allCases[((index - 1) / 3) % 3]
            town.apply(.fire(index: index, district: district))
        }
        return town
    }

    func testShortRunUnlocksEitherRouteAndProtectsEveryPurchase() {
        for first in [Project.bridge, .ferry] {
            var town = Kingdom()
            town.beginMarch()
            XCTAssertFalse(town.build(first))
            XCTAssertTrue(town.apply(.rescue))
            XCTAssertFalse(town.apply(.rescue))
            XCTAssertEqual(town.supplies, 2)
            XCTAssertFalse(town.build(.market))
            XCTAssertTrue(town.build(first))
            XCTAssertFalse(town.build(first))
            XCTAssertEqual(town.supplies, 0)
            for _ in 0..<12 {
                town.beginMarch()
                XCTAssertTrue(town.apply(.crossing))
                XCTAssertFalse(town.apply(.crossing))
            }
            XCTAssertEqual(town.lifetimeSupplies, 14)
            XCTAssertEqual(town.fires, 0)
            XCTAssertEqual(town.seals, 0)
            XCTAssertFalse(town.build(.keep))
            for project in [Project.forge, .market, first == .bridge ? .ferry : .bridge, .keep] {
                XCTAssertTrue(town.build(project))
            }
            XCTAssertEqual(town.supplies, 0)
            XCTAssertEqual(town.projects.count, 5)
        }
    }

    func testAttemptLedgerSurvivesPauseReloadAndDuplicateNotifications() throws {
        try withDefaults { defaults in
            let id = UUID()
            var town = Kingdom()
            town.beginMarch(id: id)
            town.apply(.rescue)
            town.apply(.crossing)
            XCTAssertEqual(town.supplies, 3)
            XCTAssertTrue(town.save(to: defaults))
            town = Kingdom.load(from: defaults)
            town.beginMarch(id: id)
            XCTAssertFalse(town.apply(.crossing))
            XCTAssertFalse(town.apply(.fire(index: 0, district: .wall)))
            XCTAssertFalse(town.apply(.fire(index: Int.min, district: .wall)))
            XCTAssertFalse(town.apply(.fire(index: 2, district: .wall)))
            XCTAssertTrue(town.apply(.fire(index: 1, district: .wall)))
            XCTAssertEqual(town.supplies, 3)
            XCTAssertTrue(town.apply(.fire(index: 2, district: .wall)))
            XCTAssertEqual(town.supplies, 4)
            town.save(to: defaults)
            town = Kingdom.load(from: defaults)
            XCTAssertFalse(town.apply(.fire(index: 1, district: .wall)))
            XCTAssertFalse(town.apply(.fire(index: 2, district: .wall)))
            XCTAssertEqual(town.fires, 2)

            // A fresh retry gets its own crossing. Cumulative seals and single-run
            // district completion follow different clocks.
            town.beginMarch()
            XCTAssertTrue(town.apply(.fire(index: 1, district: .wall)))
            XCTAssertFalse(town.apply(.crossing))
            XCTAssertEqual(town.supplies, 5)
            XCTAssertEqual(town.seals, 1)
            XCTAssertTrue(town.restored.isEmpty)
            for index in 2...6 {
                town.apply(.fire(index: index, district: index <= 3 ? .wall : .gatehouse))
            }
            XCTAssertEqual(town.restored, [.wall, .gatehouse])
            XCTAssertEqual(town.availableDistricts, [.wall, .gatehouse])
        }
    }

    func testResidentsRememberTheCargoAndEachRoadJobPaysOnlyOnce() {
        var town = town(fires: 6)
        XCTAssertFalse(town.apply(.delivery))
        XCTAssertFalse(town.apply(.job(.street)))
        town.build(.bridge)
        XCTAssertFalse(town.apply(.ferryMissed))
        XCTAssertFalse(town.apply(.job(.ferry)))
        town.build(.ferry)
        town.build(.market)
        XCTAssertTrue(town.apply(.delivery))
        XCTAssertTrue(town.parcelDelivered)
        XCTAssertFalse(town.apply(.delivery))
        let before = town.supplies
        for job in KingdomJob.allCases {
            town.beginMarch()
            XCTAssertTrue(town.apply(.job(job)))
            XCTAssertFalse(town.apply(.job(job)))
            town.beginMarch()
            XCTAssertFalse(town.apply(.job(job)))
        }
        XCTAssertTrue(town.apply(.ferryMissed))
        XCTAssertTrue(town.ferryMissed)
        town.apply(.job(.ferry))
        XCTAssertFalse(town.ferryMissed)
        XCTAssertEqual(town.supplies, before + 3)
    }

    func testMoonsteelMasteryRequiresEquippingAndThreeDistinctHits() throws {
        var town = Kingdom()
        town.beginMarch()
        XCTAssertEqual(town.moonsteelRank, 0)
        XCTAssertFalse(town.equip(.moonsteel))
        XCTAssertFalse(town.apply(.guardBreak(enemyID: 1)))
        town.apply(.fire(index: 1, district: .wall))
        XCTAssertEqual(town.equipped.blade, .moonsteel)
        XCTAssertEqual(town.moonsteelRank, 1)
        XCTAssertTrue(town.apply(.guardBreak(enemyID: 1, tick: 100)))
        XCTAssertFalse(town.apply(.guardBreak(enemyID: 1, tick: 100)))
        XCTAssertTrue(town.apply(.guardBreak(enemyID: 1, tick: 300)))
        town.apply(.captain(.defeated))
        town.unequip(.blade)
        town.beginMarch()
        town.apply(.fire(index: 1, district: .wall))
        XCTAssertNil(town.equipped.blade)
        XCTAssertFalse(town.apply(.guardBreak(enemyID: 1, tick: 100)))
        XCTAssertTrue(town.equip(.moonsteel))
        XCTAssertTrue(town.apply(.guardBreak(enemyID: 1, tick: 100)))
        XCTAssertEqual(town.moonsteelRank, 2)
        town.apply(.captain(.bypassed))
        XCTAssertEqual(town.moonsteelRank, 2)
        town.apply(.captain(.defeated))
        town.apply(.captain(.lost))
        XCTAssertEqual(town.moonsteelRank, 3)
        XCTAssertEqual(town.captain, .lost)
        XCTAssertFalse(town.apply(.guardBreak(enemyID: 4)))
    }

    func testDrawsCannotDuplicateOrSpendAnInvalidChoiceAndSaveBeforeEquip() throws {
        try withDefaults { defaults in
            let size = Cosmetic.collection.count
            var town = town(fires: size * 3)
            XCTAssertEqual(town.seals, size)
            for draw in 1...size {
                let pool = town.remaining
                XCTAssertEqual(pool.count, size - draw + 1)
                XCTAssertFalse(pool.contains(.moonsteel))
                let isPick = draw == 3 || draw == 6
                XCTAssertEqual(town.freePick, isPick)
                if isPick {
                    XCTAssertNil(town.openSeal())
                    XCTAssertNil(town.openSeal(choice: .moonsteel))
                } else {
                    XCTAssertNil(town.openSeal(choice: pool.first))
                }
                XCTAssertEqual(town.seals, pool.count)
                let previous = town.equipped
                let reward = try XCTUnwrap(town.openSeal(choice: isPick ? pool.last : nil))
                XCTAssertTrue(pool.contains(reward))
                if isPick { XCTAssertEqual(reward, pool.last) }
                XCTAssertTrue(town.save(to: defaults))
                town = Kingdom.load(from: defaults)
                XCTAssertEqual(town.equipped, previous)
                XCTAssertFalse(town.remaining.contains(reward))
                XCTAssertEqual(town.seals, size - draw)
                XCTAssertTrue(town.equip(reward))
                for slot in CosmeticSlot.allCases {
                    XCTAssertEqual(town.equipped[slot], slot == reward.slot ? reward : previous[slot])
                }
            }
            XCTAssertEqual(town.owned, Set(Cosmetic.allCases))
            town.beginMarch()
            for i in 1...3 { town.apply(.fire(index: i, district: .wall)) }
            XCTAssertEqual(town.seals, 0)
            XCTAssertNil(town.openSeal())
        }
    }

    func testDirectChoiceUsesIdenticalSealCostsAndEnforcesOwnership() {
        var town = town(fires: 6)
        XCTAssertNil(town.openSeal(directChoice: true))
        XCTAssertEqual(town.openSeal(choice: .ember, directChoice: true), .ember)
        XCTAssertNil(town.openSeal(choice: .ember, directChoice: true))
        XCTAssertFalse(town.equip(.frostwake))
        XCTAssertEqual(town.openSeal(choice: .wisp, directChoice: true), .wisp)
        XCTAssertNil(town.openSeal(choice: .frostwake, directChoice: true))
        XCTAssertEqual(town.seals, 0)
        XCTAssertEqual(Outfit(blade: .wisp, mantle: .ember), Outfit())
    }

    func testKeepTracksSixBannersAndIndependentRecords() throws {
        var town = town()
        let first = Banner(district: .wall, charter: .riverGuard)
        XCTAssertFalse(town.apply(.banner(first)))
        for project in Project.allCases { XCTAssertTrue(town.build(project)) }
        for district in District.allCases {
            for charter in Charter.allCases {
                let banner = Banner(district: district, charter: charter)
                town.beginMarch()
                XCTAssertFalse(town.apply(.banner(banner)))
                for i in 1...3 { town.apply(.fire(index: i, district: district)) }
                XCTAssertTrue(town.apply(.banner(banner)))
                XCTAssertFalse(town.apply(.banner(banner)))
                XCTAssertTrue(town.apply(.record(banner, meters: 480)))
                XCTAssertEqual(town.latestBanner, banner)
            }
        }
        XCTAssertEqual(town.banners.count, 6)
        XCTAssertTrue(town.apply(.record(first, meters: 900)))
        XCTAssertFalse(town.apply(.record(first, meters: 820)))
        XCTAssertEqual(town.bestDistance(for: first), 900)
        XCTAssertEqual(town.bestDistance(for: Banner(district: .crypt, charter: .riverGuard)), 480)
        let decoded = try JSONDecoder().decode(Kingdom.self, from: JSONEncoder().encode(town))
        XCTAssertEqual(town, decoded)
    }

    func testRecoveryRejectsInvalidPrimaryAndLeavesLegacyPreferencesAlone() throws {
        try withDefaults { defaults in
            defaults.set(88, forKey: "march.bestValor.v1")
            var town = town()
            town.build(.bridge)
            town.openSeal()
            town.save(to: defaults)
            let raw = try XCTUnwrap(defaults.data(forKey: Kingdom.saveKey))
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
            json["lifetimeSupplies"] = -1
            defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: Kingdom.saveKey)
            XCTAssertEqual(Kingdom.load(from: defaults), town)
            defaults.set(Data(raw.prefix(20)), forKey: Kingdom.saveKey)
            XCTAssertEqual(Kingdom.load(from: defaults), town)
            XCTAssertEqual(defaults.data(forKey: Kingdom.saveKey), raw)
            // Corrupt the repaired primary again to exercise missing recovery.
            defaults.set(Data(raw.prefix(20)), forKey: Kingdom.saveKey)
            defaults.removeObject(forKey: Kingdom.recoveryKey)
            XCTAssertEqual(Kingdom.load(from: defaults), Kingdom())
            XCTAssertEqual(defaults.integer(forKey: "march.bestValor.v1"), 88)
        }
    }
}
