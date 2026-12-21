import XCTest
@testable import IskraCore

final class WorkshopAbilityTrialTests: XCTestCase {
    private let frame = 1.0 / 60

    func testNamedSourcePresetsPreserveRanksSlotsAndEvolutions() {
        let stun = WorkshopAbilityTrial.stun.blueprint
        XCTAssertEqual(stun.name, "Срыв атаки")
        XCTAssertEqual(stun.chassis.ranks, [.head: 1, .core: 2, .arms: 2, .legs: 5, .back: 2])
        XCTAssertTrue(stun.chassis.hasBranch(.legs, .f, minimumRank: 5))
        XCTAssertEqual(stun.loadout[.armR]?.weapon, .blaster)
        XCTAssertEqual(stun.loadout[.armR]?.level, 1)

        let grenade = WorkshopAbilityTrial.grenade.blueprint
        XCTAssertEqual(grenade.name, "Навесной огонь")
        XCTAssertEqual(grenade.loadout[.armR]?.weapon, .grenadeLauncher)
        XCTAssertEqual(grenade.loadout[.armR]?.evolution, .barrage)
        XCTAssertEqual(grenade.loadout[.armR]?.level, 8)

        let storm = WorkshopAbilityTrial.twinVolt.blueprint
        XCTAssertEqual(storm.name, "Шторм")
        XCTAssertTrue(storm.chassis.hasBranch(.legs, .e, minimumRank: 4))
        XCTAssertEqual(storm.loadout[.armR]?.evolution, .triad)
        XCTAssertEqual(storm.loadout[.armR]?.level, 8)

        let guardPreset = WorkshopAbilityTrial.projectileGuard.blueprint
        XCTAssertEqual(guardPreset.chassis.totalRanks, 0)
        XCTAssertEqual(guardPreset.loadout[.chest]?.weapon, .deflector)
        XCTAssertEqual(guardPreset.loadout[.chest]?.level, 7)
        XCTAssertNil(guardPreset.loadout[.chest]?.evolution)
        XCTAssertEqual(WorkshopPracticeScenario.allCases, [.swarm, .air, .target, .boss, .crossfire, .twins, .breaker, .encirclement, .patrol])
        XCTAssertEqual(Set(WorkshopAbilityTrial.allCases.map { $0.blueprint.id }).count, 8)
    }

    func testAbilityPracticeUsesFixedPresetAndSeedOverCallerOptions() {
        let normal = Battle(seed: 1, startingAbilityTrial: .twinVolt)
        let supplied = Battle(map: .hive, robot: .omega, seed: 777, startingLoadout: RobotLoadout(),
                              permanentUpgrades: PermanentBonuses(upgrades: [.hp: 5, .od: 3]),
                              startingChassis: ChassisBuild(robot: .omega), startingPracticeScenario: .boss,
                              startingBuildGoal: .weapon(.cannon), startingAbilityTrial: .twinVolt)
        XCTAssertEqual(normal.snapshot, supplied.snapshot)
        XCTAssertEqual(supplied.snapshot.enemies.map(\.position), [
            Vector2(x: 137, y: -18), Vector2(x: 177, y: -61), Vector2(x: 186, y: -8),
            Vector2(x: 226, y: -40), Vector2(x: 149, y: 78), Vector2(x: 182, y: 45),
            Vector2(x: 228, y: 70), Vector2(x: 192, y: 120),
        ])
        for _ in 0..<90 {
            step(normal, movement: Vector2(y: 0.6))
            step(supplied, movement: Vector2(y: 0.6))
        }
        XCTAssertEqual(normal.snapshot, supplied.snapshot)
    }

    func testOpeningWindupCanBeInterruptedWithTheFittedLegs() throws {
        let battle = Battle(seed: 1, startingAbilityTrial: .stun)
        let charger = try XCTUnwrap(battle.snapshot.enemies.first { $0.kind == .charger })
        XCTAssertEqual(charger.position, Vector2(x: 16, y: -51))
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.id == charger.id && $0.kind == .attack })
        let towardCharger = Vector2(x: 0.10, y: -0.24)
        for _ in 0..<16 { step(battle, movement: towardCharger) }
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, false)
        advance(battle, through: 0.54, movement: towardCharger)
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, true)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == charger.id && $0.kind == .attack })
        XCTAssertNotNil(battle.units.first { $0.id == charger.id }?.charge?.recoveryUntil)
    }

    func testGrenadeTrialRunsTheRealTwoBeatBarrage() {
        let battle = Battle(seed: 1, startingAbilityTrial: .grenade)
        XCTAssertEqual(battle.snapshot.enemies.count, 7)
        var landingMarkers = Set<Int>()
        var blasts = Set<Int>()
        for _ in 0..<140 {
            step(battle, movement: Vector2(x: -0.6))
            for effect in battle.snapshot.weaponEffects where effect.weapon == .grenadeLauncher {
                if effect.kind == .warning { landingMarkers.insert(effect.id) }
                if effect.kind == .blast { blasts.insert(effect.id) }
            }
        }
        XCTAssertGreaterThanOrEqual(landingMarkers.count, 2)
        XCTAssertGreaterThanOrEqual(blasts.count, 2)
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, true)
    }

    func testPracticeWaitsForLaunchedGrenadesAfterTheLastTargetsFall() throws {
        let battle = Battle(seed: 1, startingAbilityTrial: .grenade)
        advance(battle, through: 0.62)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.style == .grenade }.count, 2)
        for index in battle.units.indices { battle.damageUnit(at: index, amount: 10_000) }
        step(battle)
        XCTAssertTrue(battle.snapshot.enemies.isEmpty)
        XCTAssertNil(battle.snapshot.result)
        advance(battle, through: 1.8)
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.abilityTrial, WorkshopAbilityTrialResult(trial: .grenade, didDemonstrate: true))
    }

    func testStormDemonstrationWaitsForContactAndJumpsBetweenTargets() {
        let battle = Battle(seed: 1, startingAbilityTrial: .twinVolt)
        advance(battle, through: 0.245)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.style == .bolt }.count, 3)
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, false)
        var arcs = 0
        for _ in 0..<90 {
            step(battle, movement: Vector2(y: 1))
            XCTAssertFalse(battle.snapshot.projectiles.contains { $0.triangleFlight != nil || $0.style == .triangle })
            arcs = max(arcs, battle.snapshot.weaponEffects.filter { $0.weapon == .volt && $0.kind == .arc }.count)
        }
        XCTAssertGreaterThanOrEqual(arcs, 2)
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, true)
    }

    func testAllShowcaseBatteriesProveEachMountAndKeepCampaignRewardsOut() throws {
        for trial in WorkshopAbilityTrial.batteries {
            let game = Battle(seed: 273, startingAbilityTrial: trial)
            let initial = try XCTUnwrap(game.snapshot.loadout)
            XCTAssertEqual(initial, trial.blueprint.loadout)
            XCTAssertEqual(initial.weapons.count, trial == .cyclone ? 4 : 2)
            XCTAssertEqual(Set(initial.weapons.map(\.weapon)).count, 1)
            XCTAssertFalse(try XCTUnwrap(game.snapshot.abilityTrial).didDemonstrate)
            advance(game, through: 0.24)
            XCTAssertFalse(try XCTUnwrap(game.snapshot.abilityTrial).didDemonstrate)
            advance(game, through: 4.5)
            XCTAssertTrue(try XCTUnwrap(game.snapshot.abilityTrial).didDemonstrate, trial.rawValue)
            advance(game, through: 30)
            let result = try XCTUnwrap(game.snapshot.result)
            XCTAssertEqual(result.scrap, 0)
            XCTAssertEqual(result.abilityTrial, .init(trial: trial, didDemonstrate: true))
        }
    }

    func testPairedTrialsAdvanceWithoutLongGapsAndExposeDistinctFrames() {
        var shapes = Set<String>()
        for trial in WorkshopAbilityTrial.batteries {
            let frame = trial.blueprint.chassis
            let key = [ChassisPart.core, .legs].map { part in
                String(describing: frame[part])
            }.joined(separator: "+")
            XCTAssertTrue(shapes.insert(key).inserted, trial.rawValue)
            let game = Battle(seed: 55, startingAbilityTrial: trial)
            var quietFrames = 0, longestRest = 0
            var seen = Set<Int>()
            for _ in 0..<900 {
                game.step(seconds: 1.0 / 30, movement: .zero)
                let snapshot = game.snapshot
                if snapshot.result != nil { break }
                seen.formUnion(snapshot.enemies.map(\.id))
                if snapshot.enemies.isEmpty {
                    quietFrames += 1
                } else {
                    longestRest = max(longestRest, quietFrames)
                    quietFrames = 0
                }
            }
            XCTAssertLessThanOrEqual(longestRest, 18, trial.rawValue)
            XCTAssertGreaterThan(seen.count, 40, trial.rawValue)
            XCTAssertNotNil(game.snapshot.result, trial.rawValue)
        }
    }

    func testGuardTrialInterceptsTheAuthoredCrossfireNeedleAndCanBeWithdrawn() throws {
        let battle = Battle(seed: 1, startingAbilityTrial: .projectileGuard)
        XCTAssertEqual(battle.snapshot.enemies.map(\.position), [Vector2(x: 0, y: 164)])
        let health = battle.health
        for _ in 0..<240 {
            step(battle, movement: Vector2(y: 0.23))
            if battle.snapshot.abilityTrial?.didDemonstrate == true { break }
        }
        XCTAssertEqual(battle.snapshot.abilityTrial?.didDemonstrate, true)
        XCTAssertEqual(battle.health, health)
        XCTAssertTrue(battle.snapshot.weaponEffects.contains { $0.weapon == .deflector && $0.kind == .shield })
        battle.withdraw()
        let receipt = try XCTUnwrap(battle.snapshot.result?.abilityTrial)
        XCTAssertEqual(receipt.trial, .projectileGuard)
        XCTAssertTrue(receipt.didDemonstrate)
        XCTAssertEqual(battle.snapshot.result?.phase, .withdrawn)
    }

    func testEarlyExitKeepsAnUndemonstratedReceiptOutOfCampaignAndComparison() throws {
        let battle = Battle(seed: 1, startingAbilityTrial: .stun)
        battle.withdraw()
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.abilityTrial, WorkshopAbilityTrialResult(trial: .stun, didDemonstrate: false))
        XCTAssertEqual(result.scrap, 0)
        XCTAssertEqual(result.level, 1)
        var profile = PilotProgress()
        XCTAssertFalse(profile.record(result, runID: UUID()))
        XCTAssertEqual(profile.runs, 0)
        var comparison = WorkshopComparison(scenario: .swarm)
        comparison.select(WorkshopAbilityTrial.stun.blueprint, for: .a)
        let attempt = try XCTUnwrap(comparison.run(.a)?.attempt)
        comparison.record(result, for: attempt)
        XCTAssertNil(comparison.result(.a))
    }

    func testOperationRequestTakesPrecedenceOverAnAbilityTrial() {
        let battle = Battle(seed: 1, startingOperation: .distributor, startingAbilityTrial: .stun)
        XCTAssertEqual(battle.snapshot.operation?.id, .distributor)
        XCTAssertNil(battle.snapshot.abilityTrial)
    }

    func testPracticeDeadlineSettlesWithoutCampaignRewardsOrAFalseDemonstration() throws {
        let battle = Battle(seed: 1, startingAbilityTrial: .projectileGuard)
        battle.time = WorkshopAbilityTrial.projectileGuard.duration - frame / 2
        step(battle)
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .withdrawn)
        XCTAssertEqual(result.elapsed, 30, accuracy: 1e-8)
        XCTAssertEqual(result.abilityTrial, WorkshopAbilityTrialResult(trial: .projectileGuard, didDemonstrate: false))
        XCTAssertEqual(result.scrap, 0)
    }

    private func advance(_ battle: Battle, through elapsed: Double, movement: Vector2 = .zero) {
        while battle.time + 1e-8 < elapsed && battle.snapshot.result == nil {
            step(battle, movement: movement)
        }
    }

    private func step(_ battle: Battle, movement: Vector2 = .zero) {
        battle.step(seconds: frame, movement: movement)
    }
}
