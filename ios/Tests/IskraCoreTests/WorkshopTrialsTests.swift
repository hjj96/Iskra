import XCTest
@testable import IskraCore

final class WorkshopTrialsTests: XCTestCase {
    func testModulePracticeUsesTheExactWeaponAndRelevantBenchmark() throws {
        let missile = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shL, level: 12,
                                                   evolution: .skyguard, variant: "second"))
        let practice = try XCTUnwrap(WorkshopModulePractice(robot: .omega, weapon: missile))
        XCTAssertEqual(practice.subject, .weapon(missile))
        let battle = Battle(seed: 1, startingPracticeScenario: .target, startingBuildGoal: .weapon(.blaster),
                            startingModulePractice: practice)

        XCTAssertTrue(battle.snapshot.isPractice)
        XCTAssertEqual(battle.map, .orbit)
        XCTAssertEqual(battle.robot, .omega)
        XCTAssertEqual(battle.snapshot.loadout?.weapons, [missile])
        XCTAssertEqual(battle.snapshot.chassis, ChassisBuild(robot: .omega).forWorkshop())
        XCTAssertNil(battle.snapshot.buildGoal)
        battle.withdraw()
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.workshopBenchmarkMetrics?.scenario, .air)
        XCTAssertEqual(result.workshopBenchmarkMetrics?.seed, WorkshopPracticeScenario.air.seed)
        var progress = PilotProgress()
        XCTAssertFalse(progress.record(result, runID: UUID()))
    }

    func testRadarModulePracticePrimesOnlyTheFirstPulseAndUsesRealGems() throws {
        for rank in 3...5 {
            let module = try XCTUnwrap(ChassisModule(part: .head, rank: rank, branch: .b))
            let practice = WorkshopModulePractice(robot: .iskra, module: module)
            XCTAssertEqual(practice.subject, .chassis(module))
            let demonstration = Battle(seed: 1, startingModulePractice: practice)
            let benchmark = Battle(seed: 1, startingChassis: practice.chassis, startingPracticeScenario: .swarm)

            XCTAssertEqual(demonstration.snapshot.chassis?[.head], module)
            XCTAssertEqual(demonstration.snapshot.pickups.count, 4)
            XCTAssertTrue(demonstration.snapshot.pickups.allSatisfy { $0.kind == .experience })
            XCTAssertTrue(demonstration.loot.allSatisfy { $0.value == 0 })
            XCTAssertTrue(benchmark.snapshot.pickups.isEmpty)
            for _ in 0..<110 {
                demonstration.step(seconds: 1 / 60, movement: .zero)
                benchmark.step(seconds: 1 / 60, movement: .zero)
            }
            XCTAssertFalse(demonstration.snapshot.chassisEffects.contains { $0.mechanic == .radarPulse })
            XCTAssertTrue(demonstration.loot.allSatisfy { !$0.pulled })

            for _ in 0..<20 {
                demonstration.step(seconds: 1 / 60, movement: .zero)
                benchmark.step(seconds: 1 / 60, movement: .zero)
            }
            XCTAssertEqual(demonstration.snapshot.chassisEffects.contains { $0.mechanic == .radarPulse }, rank >= 4)
            XCTAssertEqual(demonstration.loot.contains(where: \.pulled), rank >= 4)
            XCTAssertFalse(benchmark.snapshot.chassisEffects.contains { $0.mechanic == .radarPulse })
            if rank >= 4 {
                XCTAssertEqual(try XCTUnwrap(demonstration.chassisCombat.ready[.radarPulse]), 42, accuracy: 0.04)
            }
            XCTAssertEqual(demonstration.snapshot.hud.experienceProgress, 0)
        }
    }

    func testComparisonKeepsTwoBuildsAndASeedAndIgnoresAStaleOutcome() throws {
        var firstLoadout = RobotLoadout()
        firstLoadout.equip(.blaster)
        let chassis = ChassisBuild(robot: .iskra)
        let first = try XCTUnwrap(WorkshopBlueprint(name: "Первый", loadout: firstLoadout, chassis: chassis))
        let second = try XCTUnwrap(WorkshopBlueprint(name: "Второй", loadout: RobotLoadout(), chassis: chassis))
        var comparison = WorkshopComparison(scenario: .crossfire)
        comparison.select(first, for: .a)
        comparison.select(second, for: .b)

        let a = try XCTUnwrap(comparison.run(.a))
        let b = try XCTUnwrap(comparison.run(.b))
        XCTAssertNotEqual(a.build.loadout, b.build.loadout)
        XCTAssertEqual(a.attempt.seed, b.attempt.seed)
        XCTAssertEqual(a.attempt.seed, WorkshopPracticeScenario.crossfire.seed)
        let battle = Battle(robot: a.build.robot, seed: a.attempt.seed, startingLoadout: a.build.loadout,
                            startingChassis: a.build.chassis, startingPracticeScenario: a.attempt.scenario)
        battle.step(seconds: 0.1, movement: .zero)
        battle.withdraw()
        let result = try XCTUnwrap(battle.snapshot.result)
        comparison.record(result, for: a.attempt)
        XCTAssertEqual(comparison.result(.a), result)
        XCTAssertNil(comparison.result(.b))

        comparison.scenario = .swarm
        XCTAssertNotEqual(comparison.run(.a)?.attempt.seed, a.attempt.seed)
        XCTAssertNil(comparison.result(.a))
        comparison.scenario = .crossfire
        XCTAssertEqual(comparison.result(.a), result)

        let renamed = try XCTUnwrap(WorkshopBlueprint(name: "Новое имя", loadout: firstLoadout, chassis: chassis))
        comparison.select(renamed, for: .a)
        XCTAssertEqual(comparison.result(.a), result)
        comparison.select(second, for: .a)
        comparison.record(result, for: a.attempt)
        XCTAssertNil(comparison.result(.a))
        XCTAssertEqual(comparison.run(.b)?.build, second)
    }

    func testChangingOnlyThePrototypeReplacesTheComparisonSnapshot() throws {
        let chassis = ChassisBuild(robot: .iskra)
        let original = try XCTUnwrap(WorkshopBlueprint(name: "Сборка", loadout: .init(), chassis: chassis))
        let changed = try XCTUnwrap(WorkshopBlueprint(id: original.id, name: original.name, robot: .pepel,
                                                      loadout: original.loadout, chassis: chassis))
        var comparison = WorkshopComparison()
        comparison.select(original, for: .a)
        let previous = try XCTUnwrap(comparison.run(.a))
        for scenario in WorkshopPracticeScenario.allCases {
            comparison.scenario = scenario
            comparison.select(changed, for: .a)
            let run = try XCTUnwrap(comparison.run(.a))
            let battle = Battle(robot: run.build.robot, seed: run.attempt.seed, startingLoadout: run.build.loadout,
                                startingChassis: run.build.chassis, startingPracticeScenario: run.attempt.scenario)
            battle.withdraw()
            let result = try XCTUnwrap(battle.snapshot.result)
            XCTAssertEqual(result.robot, .pepel)
            comparison.record(result, for: previous.attempt)
            XCTAssertNil(comparison.result(.a))
            comparison.record(result, for: run.attempt)
            XCTAssertEqual(comparison.result(.a), result)
        }
    }

    func testSwarmFormationsStayTheSameWhenCombatUsesDifferentRandomNumbers() {
        let empty = RobotLoadout()
        var armed = RobotLoadout()
        armed.equip(.grenadeLauncher)
        let a = scenario(.swarm, loadout: empty)
        let b = scenario(.swarm, loadout: armed)
        XCTAssertEqual(a.units.count, 9)
        XCTAssertEqual(a.units.filter { $0.maxHealth == 22 }.count, 7)
        XCTAssertEqual(a.units.filter { $0.maxHealth == 94 }.count, 2)

        for _ in 0..<20 { _ = b.random.next() }
        var next = b.random
        a.time = 9
        b.time = 9
        a.deployWorkshopWaves()
        b.deployWorkshopWaves()

        XCTAssertEqual(a.units.count, 19)
        XCTAssertEqual(a.units.map(\.position), b.units.map(\.position))
        XCTAssertEqual(a.units.map(\.maxHealth), b.units.map(\.maxHealth))
        XCTAssertEqual(a.units.map(\.shotCooldown), b.units.map(\.shotCooldown))
        XCTAssertEqual(b.random.next(), next.next())
    }

    func testTheTwoAirFormationsHaveSourceFlankersAndHealth() {
        let air = scenario(.air)
        XCTAssertEqual(air.snapshot.hud.elapsed, 0)
        XCTAssertEqual(air.units.filter { $0.kind == .saucer }.map(\.maxHealth), [270])
        XCTAssertEqual(air.units.filter { $0.kind == .drone }.map(\.maxHealth), [54, 54])

        air.time = 17
        air.deployWorkshopWaves()
        XCTAssertEqual(air.units.filter { $0.kind == .saucer }.map(\.position), [BattlePoint(x: 310, y: 18)])
        XCTAssertEqual(air.units.filter { $0.kind == .drone }.map(\.maxHealth), [54, 54, 54, 54])
        air.withdraw()
        XCTAssertEqual(air.snapshot.result?.map, .orbit)
    }

    func testCrossfireUsesRealDamageAndEndsExactlyAtItsLimitWithoutCampaignLoot() {
        let crossfire = scenario(.crossfire)
        XCTAssertEqual(crossfire.units.first?.position, BattlePoint(x: 0, y: 164))
        XCTAssertEqual(crossfire.units.first?.maxHealth, 56)
        crossfire.position = BattlePoint(x: 0, y: 80)
        for _ in 0..<6 where crossfire.snapshot.hud.health == crossfire.snapshot.hud.maxHealth {
            crossfire.step(seconds: 1, movement: .zero)
        }
        XCTAssertLessThan(crossfire.snapshot.hud.health, crossfire.snapshot.hud.maxHealth)

        crossfire.time = 29.99
        crossfire.step(seconds: 0.1, movement: .zero)
        XCTAssertEqual(crossfire.snapshot.result?.phase, .withdrawn)
        XCTAssertEqual(crossfire.snapshot.result?.elapsed ?? 0, 30, accuracy: 1e-8)
        XCTAssertEqual(crossfire.snapshot.result?.scrap, 0)
        XCTAssertTrue(crossfire.snapshot.pickups.isEmpty)
    }

    func testHammerAndMovingTargetUseAuthoredHealthAndEntryPositions() {
        let hammer = scenario(.boss)
        XCTAssertEqual(hammer.units.first?.boss, .hammer)
        XCTAssertEqual(hammer.units.first?.health, 1_980)
        XCTAssertEqual(hammer.units.first?.maxHealth, 3_600)
        XCTAssertEqual(hammer.nextBossAttack, 0.42)

        let target = scenario(.target)
        XCTAssertEqual(target.units.first?.position, BattlePoint(x: 138, y: 52))
        XCTAssertEqual(target.units.first?.maxHealth, 10_000)
        target.step(seconds: 1, movement: .zero)
        XCTAssertNotEqual(target.units.first?.position, BattlePoint(x: 138, y: 52))
        XCTAssertEqual(target.units.count, 1)
    }

    func testClearingTheLastWaveEndsPracticeWithoutChangingTheBuild() {
        let battle = scenario(.swarm)
        battle.time = 30
        battle.deployWorkshopWaves()
        XCTAssertEqual(battle.units.count, 40)
        for index in battle.units.indices { battle.units[index].health = 0 }
        battle.step(seconds: 0.05, movement: .zero)
        XCTAssertEqual(battle.snapshot.result?.phase, .victory)
        XCTAssertEqual(battle.snapshot.result?.kills, 40)
        XCTAssertEqual(battle.snapshot.result?.scrap, 0)
        XCTAssertEqual(battle.snapshot.loadout?.weapons.count, 0)
        XCTAssertTrue(battle.snapshot.pickups.isEmpty)
    }

    private func scenario(_ spec: WorkshopPracticeScenario, loadout: RobotLoadout = .init()) -> Battle {
        Battle(seed: spec.seed, startingLoadout: loadout, startingPracticeScenario: spec)
    }
}
