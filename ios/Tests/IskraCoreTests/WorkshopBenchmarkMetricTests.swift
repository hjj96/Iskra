import XCTest
@testable import IskraCore

final class WorkshopBenchmarkMetricTests: XCTestCase {
    private let frame = 1.0 / 60

    func testRealizedHitsCapOverkillAndOmitEnvironmentalDamage() throws {
        let battle = benchmark(.swarm)
        XCTAssertTrue(battle.damageUnit(at: 0, amount: 10))
        XCTAssertTrue(battle.damageUnit(at: 0, amount: 500))
        XCTAssertFalse(battle.damageUnit(at: 0, amount: 1))
        battle.units[1].phaseUntil = battle.time + 1
        XCTAssertFalse(battle.damageUnit(at: 1, amount: 5))
        battle.units[1].phaseUntil = 0
        XCTAssertTrue(battle.damageUnit(at: 1, amount: 500, countsBenchmarkDamage: false))
        battle.reapDestroyedUnits()
        battle.withdraw()

        let metrics = try receipt(battle)
        XCTAssertEqual(metrics.scenario, .swarm)
        XCTAssertEqual(metrics.seed, WorkshopPracticeScenario.swarm.seed)
        XCTAssertEqual(metrics.outcome, .withdrawn)
        XCTAssertEqual(metrics.hits, 2)
        XCTAssertEqual(metrics.damage, 22)
        XCTAssertEqual(metrics.kills, 2)
        XCTAssertNil(metrics.interceptions)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result?.workshopBenchmarkMetrics, metrics)
    }

    func testHPLossIsAccumulatedBeforeHealingAndCapsAtLethalHealth() throws {
        let battle = benchmark(.target)
        let maximum = battle.health
        fireHostileShot(at: battle, damage: 11)
        let afterFirstHit = battle.health
        XCTAssertLessThan(afterFirstHit, maximum)
        fireHostileShot(at: battle, damage: 11)
        XCTAssertEqual(battle.health, afterFirstHit)

        battle.health += 3
        let restored = battle.health
        battle.immunity = 0
        fireHostileShot(at: battle, damage: 10_000)
        let metrics = try receipt(battle)
        XCTAssertEqual(metrics.outcome, .defeat)
        XCTAssertEqual(metrics.hpLost, maximum - afterFirstHit + restored, accuracy: 1e-8)
    }

    func testControlCountsSimulationTimeOnceAndIgnoresWindupKnockbackAndPhasedActors() throws {
        let battle = benchmark(.swarm)
        battle.units[0].charge = ChargerAttack(started: 0, heading: 0)
        battle.units[1].impulse = BattlePoint(x: 120, y: 0)
        for _ in 0..<3 { step(battle) }
        battle.units[0].stun = 1
        battle.units[1].freezeUntil = 1
        for _ in 0..<6 { step(battle) }

        battle.units[0].phaseUntil = 1
        battle.units[1].health = 0
        for _ in 0..<9 { step(battle) }
        battle.withdraw()

        let metrics = try receipt(battle)
        XCTAssertEqual(metrics.seconds, 18 * frame, accuracy: 1e-8)
        XCTAssertEqual(metrics.controlTime, 6 * frame, accuracy: 1e-8)
    }

    func testBossRecoveryCountsAWindowOnceAndRecordsOnlyTheFirstHitAsItsUse() throws {
        let battle = benchmark(.boss)
        battle.maxHealth = 10_000
        battle.health = battle.maxHealth
        advanceBoss(battle, untilOpen: true)
        let target = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        let prior = battle.units[target].health
        XCTAssertTrue(battle.damageUnit(at: target, amount: 10))
        XCTAssertTrue(battle.damageUnit(at: target, amount: 10))
        let expected = prior - battle.units[target].health
        advanceBoss(battle, untilOpen: false)
        advanceBoss(battle, untilOpen: true)
        battle.withdraw()

        let metrics = try receipt(battle)
        XCTAssertEqual(metrics.openingsSeen, 2)
        XCTAssertEqual(metrics.openingsUsed, 1)
        XCTAssertEqual(metrics.hits, 2)
        XCTAssertEqual(metrics.damage, expected, accuracy: 1e-8)
    }

    func testCrossfireMeasuresOnlyConsumedDeflectorShotsAndReportsAvailableZero() throws {
        let unarmed = benchmark(.crossfire)
        unarmed.withdraw()
        XCTAssertEqual(try receipt(unarmed).interceptions, 0)

        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.deflector, in: .chest))
        let shield = benchmark(.crossfire, loadout: weapons)
        let startingHP = shield.health
        for _ in 0..<240 {
            step(shield, movement: Vector2(y: 0.23))
            if shield.snapshot.weaponEffects.contains(where: { $0.weapon == .deflector && $0.kind == .shield }) { break }
        }
        XCTAssertTrue(shield.snapshot.weaponEffects.contains { $0.weapon == .deflector && $0.kind == .shield })
        shield.withdraw()
        let metrics = try receipt(shield)
        XCTAssertEqual(metrics.interceptions, 1)
        XCTAssertEqual(metrics.hpLost, 0)
        XCTAssertEqual(shield.health, startingHP)
    }

    func testReceiptsSeparateTimeoutAndCompletionAndExcludeOtherRunKinds() throws {
        let timeout = benchmark(.target)
        timeout.time = 40 - frame / 2
        step(timeout)
        XCTAssertEqual(try receipt(timeout).outcome, .timeout)
        XCTAssertEqual(try receipt(timeout).seconds, WorkshopPracticeScenario.target.duration)
        XCTAssertEqual(try receipt(timeout).controlTime, 0)

        let complete = benchmark(.swarm)
        complete.time = 30
        complete.deployWorkshopWaves()
        for index in complete.units.indices { complete.units[index].health = 0 }
        step(complete)
        XCTAssertEqual(try receipt(complete).outcome, .complete)
        XCTAssertEqual(try receipt(complete).kills, 40)

        for other in [Battle(seed: 1), Battle(seed: 1, sandbox: true),
                      Battle(seed: 1, startingAbilityTrial: .projectileGuard),
                      Battle(seed: 1, startingSupplementalArena: .foundry),
                      Battle(seed: 1, startingSupplementalExpedition: .dock),
                      Battle(seed: 1, startingOperation: .beacon)] {
            other.withdraw()
            XCTAssertNotNil(other.snapshot.result)
            XCTAssertNil(other.snapshot.result?.workshopBenchmarkMetrics)
        }
    }

    func testABRejectsUninstrumentedRunsAndSameMapReceiptsForAnotherScenarioOrSeed() throws {
        var comparison = WorkshopComparison(scenario: .swarm)
        let empty = try XCTUnwrap(WorkshopBlueprint(name: "Сборка", loadout: .init(), chassis: ChassisBuild()))
        comparison.select(empty, for: .a)
        let attempt = try XCTUnwrap(comparison.run(.a)?.attempt)

        for mismatch in [Battle(seed: attempt.seed), benchmark(.target, seed: attempt.seed), benchmark(.swarm, seed: 1)] {
            mismatch.withdraw()
            comparison.record(try XCTUnwrap(mismatch.snapshot.result), for: attempt)
            XCTAssertNil(comparison.result(.a))
        }
        let valid = benchmark(.swarm)
        valid.withdraw()
        comparison.record(try XCTUnwrap(valid.snapshot.result), for: attempt)
        XCTAssertEqual(comparison.result(.a), valid.snapshot.result)
    }

    private func benchmark(
        _ scenario: WorkshopPracticeScenario, seed: UInt64? = nil, loadout: RobotLoadout = .init()
    ) -> Battle {
        Battle(seed: seed ?? scenario.seed, startingLoadout: loadout, startingChassis: ChassisBuild(),
               startingPracticeScenario: scenario)
    }

    private func receipt(_ battle: Battle) throws -> WorkshopBenchmarkMetrics {
        try XCTUnwrap(battle.snapshot.result?.workshopBenchmarkMetrics)
    }

    private func step(_ battle: Battle, movement: Vector2 = .zero) {
        battle.step(seconds: frame, movement: movement)
    }

    private func fireHostileShot(at battle: Battle, damage: Double) {
        battle.addShot(side: .hostile, from: battle.position + BattlePoint(x: 0, y: -8),
                       direction: BattlePoint(x: 0, y: 1), speed: 500, damage: damage, life: 0.5, radius: 4)
        battle.moveShots(frame)
    }

    private func advanceBoss(_ battle: Battle, untilOpen: Bool) {
        for _ in 0..<900 {
            if battle.snapshot.hud.bossVulnerable == untilOpen { return }
            step(battle)
        }
        XCTFail("Hammer recovery did not change")
    }
}
