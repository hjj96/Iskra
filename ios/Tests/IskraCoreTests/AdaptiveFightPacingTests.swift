import XCTest
@testable import IskraCore

final class AdaptiveFightPacingTests: XCTestCase {
    func testBurstArmorAndFatigueMatchV34Reference() {
        var pacing = AdaptiveFightPacing(targetDuration: 32)
        let sourceTrace: [(dt: Double, damage: Double, health: Double, multiplier: Double)] = [
            (0.1, 0, 4_000, 1),
            (0.1, 2_600, 3_350, 0.02081876731705843),
            (0.1, 670, 2_580, 0.02),
            (0.1, 120, 2_360, 0.02),
            (14, 0, 2_200, 1.642857142857143),
            (50, 0, 1_700, 8),
            (30, 0, 770, 8),
        ]
        for sample in sourceTrace {
            pacing.recordDamage(sample.damage)
            pacing.advance(sample.dt, health: sample.health, maxHealth: 4_000, baselineDPS: 210)
            XCTAssertEqual(pacing.multiplier, sample.multiplier, accuracy: 1e-10)
        }
    }

    func testEncounterDurationUsesPositionAndCoreException() {
        XCTAssertEqual(AdaptiveFightPacing.bossDuration(.hammer, encounterIndex: 0), 31.68, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveFightPacing.bossDuration(.hammer, encounterIndex: 1), 36.135, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveFightPacing.bossDuration(.core, encounterIndex: 4), 140, accuracy: 1e-9)
    }

    func testCampaignAppliesAdaptiveArmorToTheFollowingHits() throws {
        let battle = Battle(seed: 55, configuration: .init(bossTimeScale: 20), armoryEnabled: true)
        battle.deployBoss(.hammer)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        let capacity = battle.units[boss].maxHealth
        for _ in 0..<3 { battle.step(seconds: 0.75, movement: .zero) }
        battle.damageUnit(at: boss, amount: capacity * 0.26)
        battle.step(seconds: 1 / 60, movement: .zero)
        let before = battle.units[boss].health
        battle.damageUnit(at: boss, amount: capacity * 0.16)
        let applied = before - battle.units[boss].health
        XCTAssertGreaterThan(applied, 0)
        XCTAssertLessThan(applied, capacity * 0.025)
    }
}
