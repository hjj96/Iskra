import XCTest
@testable import IskraCore

final class CampaignEditionsTests: XCTestCase {
    func testEarlyFindWaitsForCompatibleRankThenFitsWithoutAnotherRarityRoll() throws {
        var weapons = try blaster(level: 1)
        var chassis = ChassisBuild()
        var editions = CampaignEditions()
        XCTAssertEqual(editions.receive(from: .cache, weapons: &weapons, chassis: &chassis, random: { 0.0108 }),
                       .reserved(CampaignEditionReserve(rarity: .legendary, source: .cache, offer: nil)))
        XCTAssertNil(weapons[.blaster]?.variant)
        XCTAssertEqual(editions.reserve?.scrap, 95)

        for _ in 1...3 { XCTAssertTrue(weapons.rankUp(.blaster)) }
        let change = editions.reconsiderReserve(weapons: &weapons, chassis: &chassis, random: { 0 })
        guard case .installed(let equipped) = change else { return XCTFail("Expected an installed edition") }
        XCTAssertEqual(equipped.collectionKey, "blaster/heavy-kernel")
        XCTAssertEqual(weapons[.blaster]?.variant, equipped.edition)
        XCTAssertNil(editions.reserve)
    }

    func testHigherReserveReplacesLowerWithoutOverwritingEquippedEdition() throws {
        var weapons = try blaster(level: 4)
        var chassis = ChassisBuild()
        var editions = CampaignEditions()

        _ = editions.receive(from: .elite, weapons: &weapons, chassis: &chassis, random: { 0 })
        XCTAssertEqual(weapons[.blaster]?.variant, "quick-rectifier")
        _ = editions.receive(from: .cache, weapons: &weapons, chassis: &chassis, random: { 0.01 })
        XCTAssertEqual(editions.reserve?.offer?.edition, "far-lens")
        XCTAssertEqual(weapons[.blaster]?.variant, "quick-rectifier")
        _ = editions.receive(from: .elite, weapons: &weapons, chassis: &chassis, random: { 0.0225 })
        XCTAssertEqual(editions.reserve?.offer?.edition, "heavy-kernel")
        XCTAssertNil(editions.receive(from: .cache, weapons: &weapons, chassis: &chassis, random: { 0.01 }))
        XCTAssertEqual(editions.reserve?.offer?.edition, "heavy-kernel")

        XCTAssertEqual(editions.installReserve(weapons: &weapons, chassis: &chassis)?.edition, "heavy-kernel")
        XCTAssertEqual(weapons[.blaster]?.variant, "heavy-kernel")
        XCTAssertNil(editions.reserve)
        XCTAssertEqual(editions.finds.map(\.edition), ["quick-rectifier", "heavy-kernel"])
    }

    func testEditionAppliesToAnEligibleChassisBranch() throws {
        let module = try XCTUnwrap(ChassisModule(part: .core, rank: 3, branch: .a))
        var chassis = try XCTUnwrap(ChassisBuild(modules: [module]))
        var weapons = RobotLoadout()
        var editions = CampaignEditions()

        _ = editions.receive(from: .cache, weapons: &weapons, chassis: &chassis, random: { 0 })
        XCTAssertEqual(chassis[.core].variant, "brace-plate")
        XCTAssertEqual(editions.finds.first?.collectionKey, "bastion/brace-plate")
    }

    private func blaster(level: Int) throws -> RobotLoadout {
        let weapon = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: level))
        return try XCTUnwrap(RobotLoadout(weapons: [weapon]))
    }
}
