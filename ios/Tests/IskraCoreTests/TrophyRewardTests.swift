import XCTest
@testable import IskraCore

final class TrophyRewardTests: XCTestCase {
    private let frame = 1.0 / 60
    private let quiet = BattleConfiguration(waveIntervalScale: 1_000)

    func testFinalBossAppliesTwoReadyPathsInGoalOrderBeforeSettlement() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, in: .armR, level: 12))
        XCTAssertTrue(weapons.equip(.drones, in: .shL, level: 12))
        XCTAssertTrue(weapons.equip(.beltgun, in: .armL, level: 12))
        let battle = Battle(seed: 41, configuration: quiet, startingLoadout: weapons, startingChassis: ChassisBuild(),
                            startingBuildGoal: .weapon(.beltgun))
        XCTAssertTrue(battle.setEvolutionPlan(.needleline))
        XCTAssertTrue(battle.setEvolutionPlan(.wingpair))
        battle.drop(.trophy, at: .zero, value: 1)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)
        battle.applyChassis(try chassis([(.arms, 3, .a), (.back, 3, .a)]))

        for boss in MapID.rust.data.bosses.dropLast() { try defeat(boss, in: battle) }
        let priorScrap = battle.snapshot.hud.scrap
        let priorLoadout = battle.snapshot.loadout
        try defeat(XCTUnwrap(MapID.rust.data.bosses.last), in: battle)

        let snapshot = battle.snapshot
        let result = try XCTUnwrap(snapshot.result)
        let reward = try XCTUnwrap(result.finalTrophy)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(reward.items, [.evolution(weapon: .beltgun, evolution: .crossbelt),
                                      .evolution(weapon: .blaster, evolution: .needleline)])
        let winning = try XCTUnwrap(result.winningBuild)
        let awarded = try XCTUnwrap(result.lastCombatBuild)
        XCTAssertEqual(winning.location, .campaign(.rust))
        XCTAssertEqual(winning.loadout, priorLoadout)
        XCTAssertNil(winning.loadout[.beltgun]?.evolution)
        XCTAssertNil(winning.loadout[.blaster]?.evolution)
        XCTAssertEqual(awarded.loadout[.beltgun]?.evolution, .crossbelt)
        XCTAssertEqual(awarded.loadout[.blaster]?.evolution, .needleline)
        for build in [winning, awarded] {
            let saved = try XCTUnwrap(WorkshopRunBuild(build: build).named("Проверка"))
            XCTAssertEqual(saved.loadout, build.loadout)
            XCTAssertEqual(saved.chassis, build.chassis)
            let practice = Battle(map: .rust, robot: build.robot, seed: 1, startingLoadout: build.loadout,
                                  sandbox: true, startingChassis: build.chassis)
            XCTAssertTrue(practice.snapshot.isPractice)
            XCTAssertEqual(practice.snapshot.loadout, build.loadout)
            XCTAssertEqual(practice.snapshot.chassis, build.chassis)
            practice.withdraw()
            XCTAssertNil(practice.snapshot.result?.winningBuild)
            XCTAssertNil(practice.snapshot.result?.lastCombatBuild)
            XCTAssertEqual(practice.snapshot.result?.scrap, 0)
        }
        XCTAssertTrue((25...45).contains(reward.scrap))
        XCTAssertEqual(result.scrap, priorScrap + 38 + reward.scrap + (snapshot.editionSettlement?.scrap ?? 0))
        XCTAssertEqual(snapshot.loadout?[.blaster]?.slot, .armR)
        XCTAssertEqual(snapshot.loadout?[.blaster]?.evolution, .needleline)
        XCTAssertEqual(snapshot.loadout?[.beltgun]?.slot, .armL)
        XCTAssertEqual(snapshot.loadout?[.beltgun]?.evolution, .crossbelt)
        XCTAssertEqual(snapshot.loadout?[.drones], weapons[.drones])
        XCTAssertEqual(snapshot.evolutionPlans, [.drones: .wingpair])
        XCTAssertEqual(snapshot.goldTrophies, 1)
        XCTAssertEqual(snapshot.pickups.filter { $0.kind == .trophy }.count, 4)
        battle.reapDestroyedUnits()
        battle.withdraw()
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.result, result)
        XCTAssertEqual(battle.snapshot.hud.scrap, snapshot.hud.scrap)
    }

    func testFinalOverdriveKillWaitsForRevealBeforeSettlingVictory() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 12))
        let battle = Battle(seed: 41, configuration: quiet, startingLoadout: weapons)
        for boss in MapID.rust.data.bosses.dropLast() { try defeat(boss, in: battle) }
        let last = try XCTUnwrap(MapID.rust.data.bosses.last)
        battle.deployBoss(last)
        let target = try XCTUnwrap(battle.units.firstIndex { $0.boss == last })
        battle.units[target].phaseUntil = battle.time
        battle.units[target].position = BattlePoint(x: 30, y: 0)
        battle.units[target].health = 1
        battle.applyRelayPlayerReward(.overdrive)
        XCTAssertEqual(battle.snapshot.hud.overdriveProgress, 1)

        battle.step(seconds: 0.55, movement: .zero, overdrive: true)
        let committed = battle.snapshot
        XCTAssertEqual(committed.hud.bossesDefeated, MapID.rust.data.bosses.count)
        XCTAssertEqual(committed.phase, .playing)
        XCTAssertTrue(committed.isOverdriven)
        XCTAssertEqual(try XCTUnwrap(committed.overdriveTransitionElapsed), 0.55, accuracy: 1e-8)
        XCTAssertNil(committed.result)

        battle.step(seconds: 0.29, movement: Vector2(x: 1))
        XCTAssertNil(battle.snapshot.result)
        XCTAssertEqual(battle.snapshot.playerPosition, committed.playerPosition)
        battle.step(seconds: 0.02, movement: Vector2(x: 1))
        let mounting = battle.snapshot
        XCTAssertEqual(mounting.phase, .playing)
        XCTAssertNil(mounting.overdriveTransitionElapsed)
        XCTAssertNil(mounting.result)
        XCTAssertEqual(try XCTUnwrap(mounting.chassisAssembly).startedAt, 0.85, accuracy: 1e-8)
        XCTAssertEqual(mounting.playerPosition, committed.playerPosition)
        XCTAssertEqual(mounting.hud.elapsed, committed.hud.elapsed)

        for _ in 0..<600 {
            guard battle.snapshot.chassisAssembly != nil else { break }
            battle.step(seconds: frame, movement: Vector2(x: 1))
        }
        let finished = battle.snapshot
        XCTAssertEqual(finished.phase, .victory)
        XCTAssertNil(finished.overdriveTransitionElapsed)
        XCTAssertEqual(finished.playerPosition, committed.playerPosition)
        XCTAssertEqual(finished.hud.elapsed, committed.hud.elapsed)
        XCTAssertNotNil(finished.result?.finalTrophy)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.result, finished.result)
    }

    func testFinalTrophyUsesOneOrderedMontageInFullCompactAndReducedMotion() throws {
        let keys: Set<String> = ["part/core/-/1", "form/iskra/-/A/1", "part/back/-/2"]
        let cases: [(seen: Set<String>, reduced: Bool, starts: [Int], locks: [Int], finish: Int)] = [
            ([], false, [0, 107, 265], [78, 189, 343], 372),
            (keys, false, [0, 41, 93], [29, 70, 122], 134),
            ([], true, [0, 44, 88], [32, 67, 120], 132)
        ]
        for (seen, reduced, starts, locks, finish) in cases {
            let battle = try beginFinalTrophyMontage(discovered: seen)
            battle.setChassisAssemblyReducedMotion(reduced)
            let initial = battle.snapshot
            XCTAssertEqual(initial.phase, .playing)
            XCTAssertNil(initial.result)
            XCTAssertEqual(initial.chassis?[.back].rank, 1)
            XCTAssertEqual(initial.discoveredChassisAssemblies, seen)
            let startTime = initial.visualTime
            var stages: [ChassisAssembly] = []
            var launches: [Int] = []
            var commits: [ChassisAssemblyCommit] = []
            var impacts: [Int] = []
            for tick in 0...finish {
                if tick > 0 { battle.step(seconds: frame, movement: Vector2(x: 1), dash: true, overdrive: true) }
                let snapshot = battle.snapshot
                XCTAssertEqual(snapshot.visualTime, startTime + Double(tick) * frame, accuracy: 1e-8)
                XCTAssertEqual(snapshot.playerPosition, initial.playerPosition)
                XCTAssertEqual(snapshot.hud.elapsed, initial.hud.elapsed)
                XCTAssertEqual(snapshot.hud.scrap, initial.hud.scrap)
                XCTAssertEqual(snapshot.phase, tick == finish ? .victory : .playing)
                if let stage = snapshot.chassisAssembly, stages.last?.id != stage.id {
                    stages.append(stage)
                    launches.append(tick)
                    XCTAssertEqual(stage.startedAt, snapshot.visualTime, accuracy: 1e-8)
                    XCTAssertEqual(stage.elapsed, 0, accuracy: 1e-8)
                }
                if let commit = snapshot.chassisAssemblyCommit, commits.last?.id != commit.id {
                    commits.append(commit)
                    impacts.append(tick)
                }
            }

            XCTAssertEqual(launches, starts)
            XCTAssertEqual(impacts, locks)
            XCTAssertEqual(stages.map(\.kind), [.module(.core), .form, .module(.back)])
            XCTAssertEqual(stages.map(\.montageIndex), [1, 2, 3])
            XCTAssertEqual(stages.map(\.montageCount), [3, 3, 3])
            XCTAssertEqual(stages.map(\.compact), Array(repeating: !seen.isEmpty, count: 3))
            XCTAssertEqual(stages.map(\.beforeForm), [.prototype, .prototype, .combatUnit])
            XCTAssertEqual(stages.map(\.afterForm), [.prototype, .combatUnit, .combatUnit])
            XCTAssertEqual(stages.map { $0.before[.back].rank }, [1, 1, 1])
            XCTAssertEqual(stages.map { $0.after[.back].rank }, [1, 1, 2])
            XCTAssertEqual(commits.map(\.kind), [.module(.core), .form, .module(.back)])
            XCTAssertEqual(commits.map(\.radius), [150, 380, 150])
            XCTAssertNil(battle.snapshot.chassisAssembly)
            XCTAssertEqual(battle.snapshot.discoveredChassisAssemblies, keys)
            let result = try XCTUnwrap(battle.snapshot.result)
            XCTAssertEqual(result.finalTrophy?.items, [.chassisRank(part: .core, rank: 1, branch: nil),
                                                        .chassisRank(part: .back, rank: 2, branch: nil)])
            XCTAssertEqual(result.lastCombatBuild?.chassis[.back].rank, 2)
            battle.reapDestroyedUnits()
            battle.withdraw()
            battle.step(seconds: frame, movement: .zero)
            XCTAssertEqual(battle.snapshot.result, result)
            XCTAssertEqual(battle.snapshot.hud.scrap, initial.hud.scrap)
        }
    }

    func testWithdrawalKeepsFinalTrophyEvenWhenOnlyItsFirstStageWasSeen() throws {
        let battle = try beginFinalTrophyMontage()
        let scrap = battle.snapshot.hud.scrap
        for _ in 0..<107 { battle.step(seconds: frame, movement: .zero) }
        XCTAssertEqual(battle.snapshot.chassisAssembly?.kind, .form)
        XCTAssertEqual(battle.snapshot.discoveredChassisAssemblies, ["part/core/-/1"])

        battle.withdraw()
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertNil(battle.snapshot.chassisAssembly)
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit?.kind, .module(.core))
        XCTAssertEqual(battle.snapshot.discoveredChassisAssemblies, ["part/core/-/1"])
        XCTAssertEqual(result.lastCombatBuild?.chassis[.core].rank, 1)
        XCTAssertEqual(result.lastCombatBuild?.chassis[.back].rank, 2)
        XCTAssertEqual(result.lastCombatBuild?.chassis.form, .combatUnit)
        XCTAssertEqual(result.winningBuild?.chassis[.core].rank, 0)
        XCTAssertEqual(result.winningBuild?.chassis[.back].rank, 1)
        XCTAssertEqual(result.winningBuild?.chassis.form, .prototype)
        XCTAssertEqual(result.finalTrophy?.items.count, 2)
        XCTAssertEqual(battle.snapshot.hud.scrap, scrap)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result, result)
    }

    func testFinalChestFillerUsesTheExtraScannerRewardAndRetainsBranches() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 11))
        var build = try chassis([(.core, 2, nil), (.legs, 2, nil), (.arms, 4, .a), (.head, 5, .b), (.back, 3, .a)])
        let reward = TrophyRewards.apply(to: &weapons, chassis: &build, kind: .campaignFinal,
                                         plans: [.blaster: .needleline], goal: nil, luck: 1, random: { 0 })
        XCTAssertEqual(reward.items, [.weaponRank(weapon: .blaster, level: 12),
                                      .chassisRank(part: .arms, rank: 5, branch: .a),
                                      .chassisRank(part: .back, rank: 4, branch: .a)])
        XCTAssertEqual(reward.rawScrap, 25)
        XCTAssertNil(weapons[.blaster]?.evolution)
        XCTAssertEqual(build[.core].rank, 2)
        XCTAssertEqual(build[.legs].rank, 2)
    }

    func testPracticeBossSequenceDoesNotEarnAFinalTrophy() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 12))
        let battle = Battle(seed: 41, configuration: quiet, startingLoadout: weapons, sandbox: true,
                            startingChassis: try chassis([(.arms, 3, .a)]))
        for boss in MapID.rust.data.bosses { try defeat(boss, in: battle) }
        XCTAssertEqual(battle.snapshot.result?.phase, .victory)
        XCTAssertNil(battle.snapshot.result?.finalTrophy)
        XCTAssertEqual(battle.snapshot.loadout, weapons)
    }

    func testFinalChestFitsAnUnmatchedEditionBeforeItCanBeSalvaged() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 3))
        let build = try chassis(ChassisPart.allCases.map { ($0, 2, nil) })
        let legendary = try seed(for: .legendary, source: .boss(1))
        let standard = try seed(for: .standard, source: .boss(5))
        let battle = Battle(seed: 45, configuration: quiet, startingLoadout: weapons, startingChassis: build)
        for (index, boss) in MapID.rust.data.bosses.enumerated() {
            try defeat(boss, in: battle, rewardSeed: index == 0 ? legendary : standard)
            if index == 0 {
                XCTAssertEqual(battle.snapshot.editionReserve?.rarity, .legendary)
                XCTAssertNil(battle.snapshot.editionComparison)
            }
        }
        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.result?.finalTrophy?.items,
                       [.weaponRank(weapon: .blaster, level: 4), .weaponRank(weapon: .blaster, level: 5)])
        XCTAssertEqual(snapshot.loadout?[.blaster]?.variant, "heavy-kernel")
        XCTAssertNil(snapshot.result?.winningBuild?.loadout[.blaster]?.variant)
        XCTAssertEqual(snapshot.result?.winningBuild?.loadout[.blaster]?.level, 3)
        XCTAssertEqual(snapshot.result?.lastCombatBuild?.loadout[.blaster]?.variant, "heavy-kernel")
        XCTAssertEqual(snapshot.result?.lastCombatBuild?.loadout[.blaster]?.level, 5)
        XCTAssertEqual(snapshot.editionSettlement?.finds.first?.source, .boss(1))
        XCTAssertEqual(snapshot.editionSettlement?.scrap, 0)
    }

    func testOperationFieldEliteChestEvolvesThePrimaryPathAtPickupAndDoesNotBank() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, in: .armR, level: 8))
        XCTAssertTrue(weapons.equip(.beltgun, in: .armL, level: 8))
        XCTAssertTrue(weapons.equip(.grenadeLauncher, in: .shR, level: 8))
        battle.armoryLoadout = weapons
        battle.applyChassis(try chassis([(.arms, 3, .a)]))
        battle.time = CampaignFieldRewards.eliteTimes[0] - frame
        battle.step(seconds: frame, movement: .zero)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.fieldElite != nil && $0.health > 0 })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
        let chest = try XCTUnwrap(battle.loot.first { $0.kind == .trophy })
        XCTAssertFalse(battle.loot.contains { $0.kind == .supply })
        XCTAssertNil(battle.snapshot.operationTrophy)
        XCTAssertNil(battle.snapshot.loadout?[.blaster]?.evolution)

        battle.position = chest.position
        battle.gatherLoot(frame)
        let snapshot = battle.snapshot
        let receipt = try XCTUnwrap(snapshot.operationTrophy)
        XCTAssertEqual(receipt.id, chest.id)
        XCTAssertEqual(receipt.visualTime, snapshot.visualTime)
        XCTAssertEqual(receipt.reward.items.first, .evolution(weapon: .blaster, evolution: .annihilator))
        XCTAssertEqual(receipt.reward.items.filter {
            if case .evolution = $0 { return true }
            return false
        }.count, 1)
        XCTAssertTrue((6...14).contains(receipt.reward.scrap))
        XCTAssertEqual(snapshot.loadout?[.blaster]?.level, 8)
        XCTAssertEqual(snapshot.loadout?[.blaster]?.evolution, .annihilator)
        XCTAssertNil(snapshot.loadout?[.beltgun]?.evolution)
        XCTAssertNil(snapshot.loadout?[.grenadeLauncher]?.evolution)
        XCTAssertEqual(snapshot.goldTrophies, 0)
        XCTAssertTrue(snapshot.editionFinds.isEmpty)
        battle.gatherLoot(frame)
        XCTAssertEqual(battle.snapshot.operationTrophy, receipt)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result?.operation?.outcome, .withdrawn)
        XCTAssertEqual(battle.snapshot.result?.scrap, 0)
        XCTAssertNil(battle.snapshot.result?.finalTrophy)
    }

    func testOperationChestSpentBeforeCatalystCannotEvolveLater() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 8))
        battle.armoryLoadout = weapons
        battle.applyChassis(try chassis([(.arms, 2, nil)]))
        battle.drop(.trophy, at: .zero, value: 1)
        battle.gatherLoot(frame)
        let receipt = try XCTUnwrap(battle.snapshot.operationTrophy)
        XCTAssertTrue(receipt.reward.items.allSatisfy {
            if case .chassisRank = $0 { return true }
            return false
        })
        XCTAssertEqual(battle.snapshot.chassis?[.arms].rank, 2)

        battle.applyChassis(try chassis([(.arms, 3, .a)]))
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertNil(battle.snapshot.loadout?[.blaster]?.evolution)
        XCTAssertEqual(battle.snapshot.goldTrophies, 0)
        XCTAssertEqual(battle.snapshot.operationTrophy, receipt)
    }

    func testOperationChestHoldsCombatThroughThePartAndFormLocks() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        battle.armoryLoadout = RobotLoadout()
        battle.applyChassis(try chassis([(.legs, 1, nil), (.head, 1, nil), (.back, 1, nil)]))
        battle.random = BattleRandom(seed: 94)
        battle.drop(.trophy, at: battle.position, value: 1)
        battle.gatherLoot(frame)

        let initial = battle.snapshot
        let receipt = try XCTUnwrap(initial.operationTrophy)
        XCTAssertEqual(receipt.reward.items, [.chassisRank(part: .core, rank: 1, branch: nil)])
        XCTAssertEqual(initial.chassisAssembly?.montageCount, 2)
        XCTAssertEqual(initial.chassisAssembly?.kind, .module(.core))
        XCTAssertEqual(initial.chassisAssembly?.displayChassis[.core].rank, 0)
        for _ in 0..<78 { battle.step(seconds: frame, movement: Vector2(x: 1)) }
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit?.kind, .module(.core))
        XCTAssertEqual(battle.snapshot.chassisAssembly?.displayChassis[.core].rank, 1)
        for _ in 78..<189 { battle.step(seconds: frame, movement: Vector2(x: 1)) }
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit?.kind, .form)
        XCTAssertEqual(battle.snapshot.chassisAssembly?.displayForm, .combatUnit)
        for _ in 189..<265 { battle.step(seconds: frame, movement: Vector2(x: 1)) }
        XCTAssertNil(battle.snapshot.chassisAssembly)
        XCTAssertEqual(battle.snapshot.playerPosition, initial.playerPosition)
        XCTAssertEqual(battle.snapshot.hud.elapsed, initial.hud.elapsed)
        XCTAssertEqual(battle.snapshot.operation?.elapsed, initial.operation?.elapsed)
        XCTAssertEqual(battle.snapshot.operationTrophy, receipt)
        XCTAssertTrue(battle.snapshot.discoveredChassisAssemblies.isEmpty)

        battle.step(seconds: frame, movement: Vector2(x: 1))
        XCTAssertGreaterThan(battle.snapshot.hud.elapsed, initial.hud.elapsed)
        XCTAssertNotEqual(battle.snapshot.playerPosition, initial.playerPosition)
        XCTAssertEqual(battle.snapshot.operationTrophy, receipt)
        XCTAssertEqual(battle.snapshot.hud.scrap, initial.hud.scrap)
    }

    func testInterceptLeaderKeepsObjectiveCreditAndDropsOnlyItsSpecialScrap() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .intercept)
        battle.time = 130 - frame
        battle.step(seconds: frame, movement: .zero)
        let leader = try XCTUnwrap(battle.units.firstIndex { $0.kind == .saucer })
        battle.units[leader].health = 0
        battle.reapDestroyedUnits()
        battle.reapDestroyedUnits()
        let awards = battle.loot.filter { $0.kind == .scrap && $0.value == 5 }
        XCTAssertEqual(awards.count, 1)
        XCTAssertTrue(awards.first?.sectorScaledScrap == true)
        XCTAssertFalse(battle.loot.contains { $0.kind == .trophy })
        XCTAssertEqual(battle.snapshot.operation?.progress, 1)
        XCTAssertNil(battle.snapshot.operationTrophy)
        XCTAssertNil(battle.snapshot.result)
    }

    private func chassis(_ parts: [(ChassisPart, Int, ChassisBranchID?)]) throws -> ChassisBuild {
        let modules = try parts.map { part, rank, branch in
            try XCTUnwrap(ChassisModule(part: part, rank: rank, branch: branch))
        }
        return try XCTUnwrap(ChassisBuild(modules: modules))
    }

    private func beginFinalTrophyMontage(discovered: Set<String> = []) throws -> Battle {
        let build = try chassis([(.legs, 1, nil), (.head, 1, nil), (.back, 1, nil)])
        let battle = Battle(seed: 94, configuration: quiet, startingLoadout: RobotLoadout(), startingChassis: build,
                            discoveredChassisAssemblies: discovered)
        // Each boss has a standard edition roll. The last chest then draws core and back.
        for boss in MapID.rust.data.bosses { try defeat(boss, in: battle, rewardSeed: 94) }
        return battle
    }

    private func defeat(_ boss: BossID, in battle: Battle, rewardSeed: UInt64? = nil) throws {
        battle.deployBoss(boss)
        let target = try XCTUnwrap(battle.units.firstIndex { $0.boss == boss && $0.health > 0 })
        battle.units[target].health = 0
        if let rewardSeed { battle.random = BattleRandom(seed: rewardSeed) }
        battle.reapDestroyedUnits()
    }

    private func seed(for rarity: WeaponRarity, source: CampaignEditionSource) throws -> UInt64 {
        try XCTUnwrap((0..<2_048).lazy.map(UInt64.init).first { seed in
            var random = BattleRandom(seed: seed)
            return CampaignRewards.rollEdition(from: source, roll: random.next()) == rarity
        })
    }
}
