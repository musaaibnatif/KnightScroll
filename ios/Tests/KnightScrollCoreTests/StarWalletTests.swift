import Foundation
import XCTest
@testable import KnightScrollCore

final class StarWalletTests: XCTestCase {
    func testOnlyANewAttemptCanCollectTheSameStarsAgain() throws {
        let id = UUID()
        var town = Kingdom()
        town.beginMarch(id: id)
        XCTAssertFalse(town.apply(.star(id: Int.min)))
        XCTAssertFalse(town.apply(.star(id: -1)))
        XCTAssertTrue(town.apply(.star(id: 0)))
        XCTAssertTrue(town.apply(.star(id: 8)))
        XCTAssertFalse(town.apply(.star(id: 3)))
        let data = try JSONEncoder().encode(town)
        town = try JSONDecoder().decode(Kingdom.self, from: data)
        town.beginMarch(id: id)
        XCTAssertFalse(town.apply(.star(id: 8)))
        XCTAssertFalse(town.apply(.star(id: 7)))
        XCTAssertTrue(town.apply(.star(id: Int.max)))
        XCTAssertFalse(town.apply(.star(id: Int.max)))
        XCTAssertEqual(town.stars, 3)
        town.beginMarch()
        XCTAssertTrue(town.apply(.star(id: 0)))
        XCTAssertEqual(town.stars, 4)
    }

    func testEarlyStarsEarnAChoiceAcrossMarchesAndKeepItAtTheFirstFire() throws {
        let name = "KnightScroll.stars." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var town = Kingdom()
        for _ in 1...5 {
            town.beginMarch()
            for id in 1...3 { XCTAssertTrue(town.apply(.star(id: id))) }
        }
        town.beginMarch()
        let start = town
        for id in 1...2 { town.apply(.star(id: id)) }
        XCTAssertEqual(town.stars, 17)
        XCTAssertEqual(town.seals, 0)
        XCTAssertTrue(town.sealPreview.isEmpty)
        XCTAssertTrue(town.apply(.star(id: 3)))
        XCTAssertEqual(town.seals, 1)
        XCTAssertEqual(town.sealPreview.count, 3)
        XCTAssertEqual(town.moonsteelRank, 0)
        XCTAssertFalse(town.sealPreview.contains(.moonsteel))
        XCTAssertNil(town.openSeal(choice: .moonsteel, directChoice: true))
        XCTAssertEqual(town.openSeal(choice: .solar, directChoice: true), .solar)
        XCTAssertTrue(town.equip(.solar))
        XCTAssertTrue(town.save(to: defaults))
        let restored = Kingdom.load(from: defaults)
        XCTAssertEqual(restored, town)
        town = restored
        XCTAssertFalse(town.apply(.star(id: 3)))
        XCTAssertEqual(MarchReceipt(from: start, to: town).stars, 3)
        XCTAssertEqual(MarchReceipt(from: start, to: town).seals, 1)
        XCTAssertTrue(town.apply(.fire(index: 1, district: .wall)))
        XCTAssertEqual(town.equipped.blade, .solar)
        XCTAssertTrue(town.owned.contains(.moonsteel))
        XCTAssertTrue(town.equip(.moonsteel))
        for index in 2...3 { town.apply(.fire(index: index, district: .wall)) }
        XCTAssertEqual(town.seals, 1)
        XCTAssertEqual(MarchReceipt(from: start, to: town).seals, 2)
    }

    func testSavesWithoutStarsKeepPreviewAndBothRewardsStackUntilCollectionCap() throws {
        let name = "KnightScroll.legacy." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var town = Kingdom()
        town.beginMarch()
        for index in 1...3 { town.apply(.fire(index: index, district: .wall)) }
        let original = town
        // Neither optional star field is encoded before the first pickup.
        let raw = try JSONEncoder().encode(original)
        let legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        XCTAssertNil(legacy["lifetimeStars"])
        XCTAssertNil((legacy["attempt"] as? [String: Any])?["lastStarID"])
        defaults.set(raw, forKey: Kingdom.saveKey)
        town = Kingdom.load(from: defaults)
        XCTAssertEqual(town, original)
        XCTAssertEqual(town.stars, 0)
        for id in 1...Kingdom.starsPerSeal { town.apply(.star(id: id)) }
        XCTAssertEqual(town.seals, 2)
        XCTAssertEqual(town.sealPreview, original.sealPreview)
        XCTAssertTrue(town.save(to: defaults))
        XCTAssertEqual(Kingdom.load(from: defaults), town)
        for index in 4...48 { town.apply(.fire(index: index, district: .wall)) }
        XCTAssertEqual(town.seals, Cosmetic.collection.count)
        let capped = town
        for id in 19...36 { town.apply(.star(id: id)) }
        XCTAssertEqual(town.seals, Cosmetic.collection.count)
        for item in Cosmetic.collection {
            XCTAssertEqual(town.openSeal(choice: item, directChoice: true), item)
        }
        for index in 49...51 { town.apply(.fire(index: index, district: .wall)) }
        for id in 37...54 { town.apply(.star(id: id)) }
        let receipt = MarchReceipt(from: capped, to: town)
        XCTAssertEqual(receipt.stars, 36)
        XCTAssertEqual(receipt.seals, 0)
        XCTAssertEqual(town.owned, Set(Cosmetic.allCases))
        XCTAssertEqual(town.seals, 0)
        XCTAssertTrue(town.sealPreview.isEmpty)
    }

    func testDamagedStarFieldsUseRecoveryAndMaxCountersCannotWrap() throws {
        let name = "KnightScroll.recovery." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var town = Kingdom()
        town.beginMarch()
        town.apply(.fire(index: 1, district: .wall))
        for id in 1...18 { town.apply(.star(id: id)) }
        XCTAssertEqual(town.openSeal(choice: .gold, directChoice: true), .gold)
        XCTAssertTrue(town.save(to: defaults))
        let raw = try JSONEncoder().encode(town)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        for count in [-1, 0, 17, 18] {
            var damaged = json
            damaged["lifetimeStars"] = count
            if count == 18 {
                var attempt = try XCTUnwrap(json["attempt"] as? [String: Any])
                attempt["lastStarID"] = -1
                damaged["attempt"] = attempt
            }
            defaults.set(try JSONSerialization.data(withJSONObject: damaged), forKey: Kingdom.saveKey)
            XCTAssertEqual(Kingdom.load(from: defaults), town)
        }
        var high = json
        high["lifetimeStars"] = Int.max - 1
        high["fires"] = Int.max
        defaults.set(try JSONSerialization.data(withJSONObject: high), forKey: Kingdom.saveKey)
        var loaded = Kingdom.load(from: defaults)
        XCTAssertEqual(loaded.seals, Cosmetic.collection.count - 1)
        XCTAssertTrue(loaded.apply(.star(id: 19)))
        XCTAssertEqual(loaded.stars, Int.max)
        XCTAssertFalse(loaded.apply(.star(id: 20)))
        XCTAssertFalse(loaded.apply(.fire(index: 2, district: .wall)))
        XCTAssertTrue(loaded.save(to: defaults))
        XCTAssertEqual(Kingdom.load(from: defaults), loaded)
    }
}
