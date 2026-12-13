import XCTest
@testable import IskraCore

final class CampaignSupplyBattleTests: XCTestCase {
    func testEliteDropsACollectibleBlueSupplyIndependentlyOfOrdinaryLoot() throws {
        let battle = Battle(seed: 40, configuration: BattleConfiguration(waveIntervalScale: 1_000), armoryEnabled: true)
        battle.time = 95
        battle.runDirector()
        let elite = try XCTUnwrap(battle.units.firstIndex { $0.fieldElite != nil })
        let site = battle.units[elite].position.vector
        XCTAssertFalse(battle.snapshot.pickups.contains { $0.kind == .supply })
        for index in 0..<250 {
            battle.drop(.scrap, at: BattlePoint(x: Double(index), y: 1), value: 1)
        }
        battle.damageUnit(at: elite, amount: 10_000)
        battle.reapDestroyedUnits()

        let supply = try XCTUnwrap(battle.snapshot.pickups.first { $0.kind == .supply })
        XCTAssertEqual(supply.position, site)
        XCTAssertNotNil(battle.loot.first { $0.id == supply.id }?.supply)
    }

    func testBlueRepairUsesCurrentHealthAndLegacyRepairKeepsItsAmount() {
        let battle = Battle(seed: 40, armoryEnabled: true)
        let maximum = battle.maxHealth
        battle.drop(.supply, at: .zero, value: 0, supply: .repair)
        battle.health = maximum - 25
        battle.gatherLoot(0)
        XCTAssertEqual(battle.health, maximum - 25 + 10 + maximum * 0.07, accuracy: 1e-8)

        battle.drop(.repair, at: .zero, value: 4)
        battle.gatherLoot(0)
        XCTAssertEqual(battle.health, min(maximum, maximum - 25 + 14 + maximum * 0.07), accuracy: 1e-8)

        battle.health = maximum
        battle.drop(.supply, at: .zero, value: 0, supply: .repair)
        battle.gatherLoot(0)
        XCTAssertTrue((3...6).contains(battle.snapshot.hud.scrap))

        battle.health = 10
        battle.drop(.repair, at: .zero, value: 0)
        battle.maxHealth = maximum + 25
        battle.gatherLoot(0)
        XCTAssertEqual(battle.health, 40 + (maximum + 25) * 0.12, accuracy: 1e-8)
    }

    func testBlueFreezeStopsEnemiesAndBulletsWhileGoldTrophiesStaySeparate() throws {
        let battle = Battle(seed: 40, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: RobotLoadout())
        battle.units = [IskraCore.Unit(id: 20, kind: .skitter, boss: nil, maxHealth: 500, speed: 50, radius: 8,
                                       damage: 1, position: BattlePoint(x: 125, y: 0), health: 500, shotCooldown: 10)]
        battle.addShot(side: .hostile, from: BattlePoint(x: 200, y: 30), direction: BattlePoint(x: 1, y: 0),
                       speed: 120, damage: 1, life: 4, radius: 4)
        battle.drop(.supply, at: .zero, value: 0, supply: .freeze)
        battle.drop(.trophy, at: .zero, value: 1)
        battle.gatherLoot(0)
        XCTAssertEqual(battle.snapshot.hud.fieldFreezeRemaining, 2)
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)
        XCTAssertEqual(battle.snapshot.hud.experienceProgress, 0)

        let projectile = try XCTUnwrap(battle.snapshot.projectiles.first { $0.side == .hostile })
        let held = battle.units[0].position
        battle.step(seconds: 0.9, movement: .zero)
        XCTAssertEqual(battle.units[0].position, held)
        XCTAssertEqual(battle.snapshot.projectiles.first { $0.id == projectile.id }?.position, projectile.position)
        battle.step(seconds: 1, movement: .zero)
        battle.step(seconds: 0.3, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertNotEqual(battle.units[0].position, held)
    }
}
