import Foundation
import XCTest
@testable import KnightScrollCore

final class CollectionTests: XCTestCase {
    private func kingdom(fires: Int) -> Kingdom {
        var kingdom = Kingdom()
        kingdom.beginMarch()
        for index in 1...fires {
            kingdom.apply(.fire(index: index, district: .wall))
        }
        return kingdom
    }

    func testEachThemeHasOnePiecePerSlotAndOnlyMatchingOutfitsGiveABurst() {
        XCTAssertEqual(CosmeticTheme.allCases.count, 6)
        XCTAssertEqual(Cosmetic.collection.count, 17)
        for theme in CosmeticTheme.allCases {
            XCTAssertEqual(theme.pieces.map(\.slot), CosmeticSlot.allCases)
            var outfit = Outfit()
            for item in theme.pieces {
                XCTAssertNil(outfit.matchedTheme)
                outfit = outfit.previewing(item)
            }
            XCTAssertEqual(outfit.matchedTheme, theme)
            let other = outfit.previewing(theme == .frost ? .ember : .moonsteel)
            XCTAssertNil(other.matchedTheme)
            XCTAssertEqual(outfit.matchedTheme, theme)
        }
    }

    func testThreeFiresAcrossRunsGiveAStableFreePreviewAndAnyPieceCostsOneSeal() throws {
        var town = kingdom(fires: 2)
        XCTAssertTrue(town.sealPreview.isEmpty)
        town.beginMarch()
        town.apply(.fire(index: 1, district: .wall))
        let offer = town.sealPreview
        XCTAssertEqual(offer.count, 3)
        XCTAssertEqual(Set(offer).count, 3)
        XCTAssertFalse(offer.contains(.moonsteel))
        XCTAssertEqual(town.seals, 1)
        town.beginMarch()
        for i in 1...3 { town.apply(.fire(index: i, district: .wall)) }
        XCTAssertEqual(town.seals, 2)
        XCTAssertEqual(town.sealPreview, offer)
        XCTAssertNil(town.openSeal(choice: .moonsteel, directChoice: true))
        XCTAssertEqual(town.sealPreview, offer)

        let outside = try XCTUnwrap(town.remaining.first { !offer.contains($0) })
        XCTAssertEqual(town.openSeal(choice: outside, directChoice: true), outside)
        XCTAssertEqual(town.seals, 1)
        XCTAssertFalse(town.sealPreview.contains(outside))
        let after = town
        XCTAssertNil(town.openSeal(choice: outside, directChoice: true))
        XCTAssertEqual(town, after)
        let suggestion = try XCTUnwrap(town.sealPreview.first)
        XCTAssertEqual(town.openSeal(choice: suggestion, directChoice: true), suggestion)
        XCTAssertEqual(town.seals, 0)
        XCTAssertTrue(town.sealPreview.isEmpty)
        XCTAssertEqual(town.equipped, Outfit(blade: .moonsteel))
    }

    func testWearASetIsAtomicAndNeverCostsASeal() throws {
        var town = kingdom(fires: 12)
        let original = town.equipped
        XCTAssertFalse(town.wearSet(.grove))
        for piece in CosmeticTheme.grove.pieces {
            XCTAssertFalse(town.completed(.grove))
            XCTAssertFalse(town.wearSet(.grove))
            XCTAssertEqual(town.equipped, original)
            XCTAssertEqual(town.openSeal(choice: piece, directChoice: true), piece)
        }
        let lastOffer = town.sealPreview
        XCTAssertTrue(town.completed(.grove))
        XCTAssertTrue(town.wearSet(.grove))
        XCTAssertFalse(town.wearSet(.grove))
        XCTAssertFalse(town.wearSet(.sun))
        XCTAssertEqual(town.equipped, CosmeticTheme.grove.outfit)
        XCTAssertEqual(town.equipped.matchedTheme, .grove)
        XCTAssertEqual(town.seals, 1)
        XCTAssertEqual(town.sealPreview, lastOffer)
    }

    func testEveryOfferIsDistinctAndUnownedThroughFinalSingleCard() throws {
        var town = kingdom(fires: Cosmetic.collection.count * 3)
        for remaining in (1...Cosmetic.collection.count).reversed() {
            let cards = town.sealPreview
            XCTAssertEqual(cards.count, min(3, remaining))
            XCTAssertEqual(Set(cards).count, cards.count)
            XCTAssertTrue(town.owned.isDisjoint(with: cards))
            let choice = try XCTUnwrap(cards.last)
            XCTAssertEqual(town.openSeal(choice: choice, directChoice: true), choice)
            XCTAssertEqual(town.seals, remaining - 1)
        }
        XCTAssertEqual(town.owned, Set(Cosmetic.allCases))
        XCTAssertTrue(town.sealPreview.isEmpty)
        town.beginMarch()
        for i in 1...3 { town.apply(.fire(index: i, district: .wall)) }
        XCTAssertEqual(town.seals, 0)
        XCTAssertTrue(town.sealPreview.isEmpty)
    }

    func testLegacyCollectionMigratesAndPreviewSurvivesRelaunchAndRecovery() throws {
        let name = "KnightScroll.CollectionTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        var old = kingdom(fires: 27)
        let original: [Cosmetic] = [.ember, .amethyst, .silver, .cinder, .wisp, .twilight, .ashfall, .frostwake]
        for item in original { old.openSeal(choice: item, directChoice: true) }
        old.equip(.cinder)
        let encoded = try JSONEncoder().encode(old)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json.removeValue(forKey: "deal")
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: Kingdom.saveKey)
        let migrated = Kingdom.load(from: defaults)
        XCTAssertEqual(migrated.seals, 1)
        XCTAssertEqual(migrated.equipped, old.equipped)
        XCTAssertEqual(migrated.owned, old.owned)
        XCTAssertEqual(migrated.sealPreview.count, 3)
        XCTAssertTrue(old.owned.isDisjoint(with: migrated.sealPreview))
        XCTAssertEqual(Kingdom.load(from: defaults), migrated)
        defaults.removeObject(forKey: Kingdom.saveKey)
        XCTAssertEqual(Kingdom.load(from: defaults), migrated)
    }
}
