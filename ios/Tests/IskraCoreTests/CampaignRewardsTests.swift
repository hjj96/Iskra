import XCTest
@testable import IskraCore

final class CampaignRewardsTests: XCTestCase {
    func testEarlyCachesAndElitesCanRollAllThreeEditionGrades() {
        let cache = CampaignRewards.editionOdds(for: .cache)
        XCTAssertEqual(cache.rare, 0.9)
        XCTAssertEqual(cache.epic, 0.16)
        XCTAssertEqual(cache.legendary, 0.04)
        XCTAssertEqual(cache.standard, 98.9, accuracy: 1e-10)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .cache, roll: 0.005), .rare)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .cache, roll: 0.010), .epic)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .cache, roll: 0.0108), .legendary)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .cache, roll: 0.012), .standard)

        let elite = CampaignRewards.editionOdds(for: .elite)
        XCTAssertEqual(elite.rare, 1.75)
        XCTAssertEqual(elite.epic, 0.45)
        XCTAssertEqual(elite.legendary, 0.10)
        XCTAssertEqual(elite.standard, 97.7, accuracy: 1e-10)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .elite, roll: 0.016), .rare)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .elite, roll: 0.020), .epic)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .elite, roll: 0.0225), .legendary)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .elite, roll: 0.024), .standard)
    }

    func testBossEditionChancesAndDryFourthBossWindow() {
        let expected = [
            CampaignEditionOdds(rare: 12, epic: 2.5, legendary: 0.5),
            CampaignEditionOdds(rare: 28, epic: 6, legendary: 1.5),
            CampaignEditionOdds(rare: 34, epic: 14, legendary: 4),
            CampaignEditionOdds(rare: 28, epic: 20, legendary: 12),
            CampaignEditionOdds(rare: 28, epic: 22, legendary: 10),
        ]
        for (index, odds) in expected.enumerated() {
            XCTAssertEqual(CampaignRewards.editionOdds(for: .boss(index + 1)), odds)
        }
        XCTAssertEqual(CampaignRewards.editionOdds(for: .boss(4), dry: true),
                       CampaignEditionOdds(rare: 40, epic: 26, legendary: 14))
        XCTAssertEqual(CampaignRewards.rollEdition(from: .boss(4), roll: 0.62, dry: true), .epic)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .boss(4), roll: 0.62), .standard)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .boss(1), roll: 0.146, dry: true), .legendary)
        XCTAssertEqual(CampaignRewards.rollEdition(from: .boss(0), roll: 0), .standard)
    }

    func testBlueSupplyUsesExactRollBoundaries() {
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.38.nextDown), .repair)
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.38), .scrap)
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.72.nextDown), .scrap)
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.72), .experience)
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.97.nextDown), .experience)
        XCTAssertEqual(CampaignRewards.rollSupply(roll: 0.97), .freeze)
    }

    func testUnusedEditionReserveHasFixedSalvageValue() {
        XCTAssertEqual(CampaignRewards.scrapFromReserve(.rare), 35)
        XCTAssertEqual(CampaignRewards.scrapFromReserve(.epic), 60)
        XCTAssertEqual(CampaignRewards.scrapFromReserve(.legendary), 95)
    }

    func testBlueSupplyReevaluatesHealthAndFreezeAtPickup() {
        func unexpectedRoll() -> Double {
            XCTFail("Only a scrap reward consumes a second random roll")
            return 0
        }
        XCTAssertEqual(CampaignSupplyKind.repair.reward(health: 98, maxHealth: 100, elapsed: 0,
                                                        freezeRemaining: 0, scrapRoll: unexpectedRoll()), .repair(17))
        XCTAssertEqual(CampaignSupplyKind.repair.reward(health: 98.1, maxHealth: 100, elapsed: 0,
                                                        freezeRemaining: 0, scrapRoll: 0), .scrap(3))
        XCTAssertEqual(CampaignSupplyKind.scrap.reward(health: 1, maxHealth: 100, elapsed: 0,
                                                       freezeRemaining: 0, scrapRoll: 0.999), .scrap(6))
        XCTAssertEqual(CampaignSupplyKind.freeze.reward(health: 80, maxHealth: 100, elapsed: 180,
                                                        freezeRemaining: 1.99, scrapRoll: unexpectedRoll()), .freeze(2))
        XCTAssertEqual(CampaignSupplyKind.freeze.reward(health: 80, maxHealth: 100, elapsed: 180,
                                                        freezeRemaining: 2, scrapRoll: unexpectedRoll()), .experience(18))
        XCTAssertEqual(CampaignSupplyKind.experience.reward(health: 80, maxHealth: 100, elapsed: 179.99,
                                                            freezeRemaining: 0, scrapRoll: unexpectedRoll()), .experience(16))
    }
}
