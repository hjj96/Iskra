import Foundation
import XCTest
@testable import IskraCore

final class CampaignEditionBattleTests: XCTestCase {
    func testActorTriggersOnlyRollOnceAndKeepTheirWorldPosition() throws {
        var battle = CampaignEditionBattle()
        var weapons = try blaster(level: 4)
        var chassis = ChassisBuild()
        let cachePosition = Vector2(x: 125, y: -76)
        var rolls = 0
        func roll() -> Double {
            rolls += 1
            return 0
        }
        XCTAssertNil(battle.signal(.boss(0), at: cachePosition, visualTime: 10,
                                   weapons: &weapons, chassis: &chassis, random: roll))
        let event = try XCTUnwrap(battle.signal(.cache(5), at: cachePosition, visualTime: 10,
                                               weapons: &weapons, chassis: &chassis, random: roll))
        XCTAssertEqual(event.position, cachePosition)
        XCTAssertEqual(event.visualTime, 10)
        XCTAssertEqual(weapons[.blaster]?.variant, "quick-rectifier")
        XCTAssertEqual(rolls, 2)

        XCTAssertNil(battle.signal(.cache(5), at: .zero, visualTime: 15,
                                   weapons: &weapons, chassis: &chassis, random: roll))
        XCTAssertEqual(rolls, 2)
        _ = battle.signal(.elite(5), at: .zero, visualTime: 16,
                          weapons: &weapons, chassis: &chassis, random: roll)
        XCTAssertEqual(rolls, 3)
    }

    func testPauseComparisonAndInstallationUseTheSameOfferAndEventChannel() throws {
        var battle = CampaignEditionBattle()
        var weapons = try blaster(level: 4)
        var chassis = ChassisBuild()
        let first = try XCTUnwrap(battle.signal(.boss(1), at: .zero, visualTime: 15,
                                               weapons: &weapons, chassis: &chassis, random: { 0 }))
        let reserved = try XCTUnwrap(battle.signal(.cache(3), at: .zero, visualTime: 22,
                                                 weapons: &weapons, chassis: &chassis, random: { 0.0108 }))
        let comparison = try XCTUnwrap(battle.reserveComparison(weapons: weapons, chassis: chassis))
        XCTAssertEqual(comparison.current?.rarity, .rare)
        XCTAssertEqual(comparison.found.rarity, .legendary)
        XCTAssertEqual(comparison.found.collectionKey, "blaster/heavy-kernel")
        XCTAssertEqual(reserved.id, first.id + 1)

        let playerPosition = Vector2(x: 8, y: 9)
        let installed = try XCTUnwrap(battle.installReserve(at: playerPosition, visualTime: 24,
                                                            weapons: &weapons, chassis: &chassis))
        XCTAssertEqual(installed.change, .installed(comparison.found))
        XCTAssertEqual(installed.position, playerPosition)
        XCTAssertEqual(installed.id, reserved.id + 1)
        XCTAssertNil(battle.reserveComparison(weapons: weapons, chassis: chassis))
        XCTAssertEqual(weapons[.blaster]?.variant, comparison.found.edition)
    }

    func testSettlementPaysUnusedReserveOnceAndAllowsNoLaterRewardSources() throws {
        var battle = CampaignEditionBattle()
        var weapons = RobotLoadout()
        var chassis = ChassisBuild()
        _ = battle.signal(.elite(4), at: .zero, visualTime: 5, weapons: &weapons, chassis: &chassis, random: { 0.0225 })
        let result = try XCTUnwrap(battle.settle())
        XCTAssertEqual(result.scrap, 95)
        XCTAssertEqual(result.salvagedReserve?.source, .elite)
        XCTAssertTrue(result.finds.isEmpty)
        XCTAssertNil(battle.settle())
        XCTAssertNil(battle.signal(.boss(1), at: .zero, visualTime: 6, weapons: &weapons, chassis: &chassis, random: {
            XCTFail("No more rolls after settlement")
            return 0
        }))
    }

    func testDiscoveredEditionsPersistWithoutACompletedRunOrDuplicateEntries() throws {
        var battle = CampaignEditionBattle()
        var weapons = try blaster(level: 4)
        var chassis = ChassisBuild()
        _ = battle.signal(.cache(5), at: .zero, visualTime: 8, weapons: &weapons, chassis: &chassis, random: { 0.0108 })
        var pilot = try JSONDecoder().decode(PilotProgress.self,
                                             from: Data(#"{"schemaVersion":1,"runs":5,"scrap":120}"#.utf8))
        XCTAssertTrue(pilot.discoverEditions(battle.finds))
        XCTAssertFalse(pilot.discoverEditions(battle.finds))

        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(pilot))
        XCTAssertEqual(restored.discoveredEditionKeys, ["blaster/heavy-kernel"])
        XCTAssertEqual(restored.scrap, 120)
        XCTAssertEqual(restored.runs, 5)
    }

    func testLiveBossDefeatFitsAnEligibleEditionAtTheDefeatedBoss() throws {
        let battle = Battle(seed: try firstBossLegendarySeed(), startingLoadout: try blaster(level: 4))
        let site = BattlePoint(x: 142, y: -64)
        defeatHammer(in: battle, at: site)

        let snapshot = battle.snapshot
        let event = try XCTUnwrap(snapshot.editionEvents.last)
        XCTAssertEqual(snapshot.hud.bossesDefeated, 1)
        XCTAssertEqual(event.position, site.vector)
        XCTAssertEqual(snapshot.editionFinds.first?.source, .boss(1))
        XCTAssertEqual(snapshot.editionFinds.first?.rarity, .legendary)
        XCTAssertEqual(snapshot.loadout?[.blaster]?.variant, "heavy-kernel")
    }

    func testLiveWithdrawalSettlesAnUnusedEditionReserveExactlyOnce() throws {
        let battle = Battle(seed: try firstBossLegendarySeed(), armoryEnabled: true)
        defeatHammer(in: battle, at: BattlePoint(x: 142, y: -64))
        let before = battle.snapshot
        XCTAssertTrue(before.editionFinds.isEmpty)
        XCTAssertNil(before.editionComparison)
        XCTAssertEqual(before.editionReserve?.rarity, .legendary)
        XCTAssertFalse(battle.installCampaignEditionReserve())

        battle.withdraw()
        let final = battle.snapshot
        XCTAssertEqual(final.editionSettlement?.scrap, 95)
        XCTAssertEqual(final.result?.scrap, before.hud.scrap + 95)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result, final.result)
    }

    func testLiveTargetedReserveCanBeFittedAndPracticeCannotCreateDiscoveries() throws {
        let seed = try firstBossLegendarySeed()
        let loadout = try blaster(level: 4, variant: "quick-rectifier")
        let battle = Battle(seed: seed, startingLoadout: loadout)
        let site = BattlePoint(x: 142, y: -64)
        defeatHammer(in: battle, at: site)
        XCTAssertEqual(battle.snapshot.editionComparison?.current?.rarity, .rare)
        XCTAssertEqual(battle.snapshot.editionComparison?.found.rarity, .legendary)
        XCTAssertTrue(battle.installCampaignEditionReserve())
        XCTAssertEqual(battle.snapshot.editionEvents.last?.position, battle.snapshot.playerPosition)
        XCTAssertNil(battle.snapshot.editionReserve)
        XCTAssertEqual(battle.snapshot.loadout?[.blaster]?.variant, "heavy-kernel")

        let practice = Battle(seed: seed, startingLoadout: loadout, sandbox: true)
        defeatHammer(in: practice, at: site)
        XCTAssertTrue(practice.snapshot.editionEvents.isEmpty)
        XCTAssertTrue(practice.snapshot.editionFinds.isEmpty)
        XCTAssertNil(practice.snapshot.editionReserve)
        XCTAssertEqual(practice.snapshot.loadout?[.blaster]?.variant, "quick-rectifier")
    }

    private func firstBossLegendarySeed() throws -> UInt64 {
        try XCTUnwrap((0..<2_048).lazy.map(UInt64.init).first { seed in
            var random = BattleRandom(seed: seed)
            return (0.146..<0.149).contains(random.next())
        })
    }

    private func defeatHammer(in battle: Battle, at point: BattlePoint) {
        battle.units.append(IskraCore.Unit(id: 20, kind: nil, boss: .hammer, maxHealth: 50, speed: 0,
                                          radius: 34, damage: 0, position: point, health: 0, shotCooldown: 0))
        battle.step(seconds: 0.01, movement: .zero)
    }

    private func blaster(level: Int, variant: String? = nil) throws -> RobotLoadout {
        let weapon = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: level, variant: variant))
        return try XCTUnwrap(RobotLoadout(weapons: [weapon]))
    }
}
