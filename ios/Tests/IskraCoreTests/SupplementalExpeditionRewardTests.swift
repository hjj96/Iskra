import XCTest
@testable import IskraCore

final class SupplementalExpeditionRewardTests: XCTestCase {
    private let frame = 1.0 / 60
    private let quiet = BattleConfiguration(waveIntervalScale: 1_000)

    func testStandardExpeditionUsesRankEightAndThePrimaryCatalystForAllWeaponFamilies() {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.grenadeLauncher, in: .shL, level: 7))
        XCTAssertTrue(weapons.rankUp(.grenadeLauncher, progression: .expedition))
        XCTAssertFalse(weapons.rankUp(.grenadeLauncher, progression: .expedition))
        XCTAssertTrue(ArmoryProgression.expedition.permits(.deflector))
        XCTAssertFalse(ArmoryProgression.operation.permits(.deflector))
        XCTAssertEqual(weapons.eligibleEvolutions(of: .grenadeLauncher, catalystRanks: [.legs: 3], progression: .expedition), [])
        XCTAssertEqual(weapons.eligibleEvolutions(of: .grenadeLauncher, catalystRanks: [.arms: 3], progression: .operation), [])
        XCTAssertEqual(weapons.eligibleEvolutions(of: .grenadeLauncher, catalystRanks: [.arms: 3], progression: .expedition), [.barrage])
        XCTAssertFalse(weapons.evolve(.grenadeLauncher, into: .pinpoint, catalystRanks: [.arms: 3], progression: .expedition))
        XCTAssertTrue(weapons.evolve(.grenadeLauncher, into: .barrage, catalystRanks: [.arms: 3], progression: .expedition))
        XCTAssertEqual(weapons[.grenadeLauncher]?.level, 8)
    }

    func testChestSizesUseTheirOwnSourceCountsAndKeepTwoEvolutionLimit() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, in: .armR, level: 8))
        XCTAssertTrue(weapons.equip(.grenadeLauncher, in: .shL, level: 8))
        XCTAssertTrue(weapons.equip(.deflector, in: .chest, level: 8))
        var chassis = try build([(.arms, 3, .a), (.core, 3, .a), (.head, 5, .b)])
        let boss = TrophyRewards.apply(to: &weapons, chassis: &chassis, kind: .expeditionBoss,
                                       plans: [.blaster: .needleline], luck: 1, random: { 0 })
        XCTAssertEqual(Array(boss.items.prefix(2)), [.evolution(weapon: .blaster, evolution: .annihilator),
                                                   .evolution(weapon: .grenadeLauncher, evolution: .barrage)])
        XCTAssertNil(weapons[.deflector]?.evolution)
        XCTAssertEqual(boss.items.count, 6)
        XCTAssertEqual(boss.rawScrap, 25)

        let elite = TrophyRewards.apply(to: &weapons, chassis: &chassis, kind: .expeditionElite,
                                        luck: 1, random: { 0.99 })
        XCTAssertEqual(elite.items.first, .evolution(weapon: .deflector, evolution: .returnshield))
        XCTAssertEqual(elite.items.count, 2)
        XCTAssertEqual(elite.rawScrap, 14)
        XCTAssertEqual(TrophyRewards.Kind.expeditionBoss.upgradeCount(luck: 1, random: { 0.30 }), 3)
        XCTAssertEqual(TrophyRewards.Kind.expeditionElite.upgradeCount(luck: 1, random: { 0.12 }), 1)
    }

    func testOrdinaryScrapAndRepairRollIndependentlyAndUseExpeditionPayout() {
        var rolls = [0.01, 0.999, 0.001].makeIterator()
        let both = SupplementalExpeditionRewards.ordinaryLoot(luck: 1, random: { rolls.next()! })
        XCTAssertEqual(both.scrap, 3)
        XCTAssertTrue(both.repair)
        let neither = SupplementalExpeditionRewards.ordinaryLoot(luck: 1, random: { 0.02 })
        XCTAssertNil(neither.scrap)
        XCTAssertFalse(neither.repair)
        XCTAssertEqual(SupplementalExpeditionRewards.fieldScrap(12, on: .foundry, greed: 1), 30)
        XCTAssertEqual(SupplementalExpeditionRewards.fieldScrap(12, on: .dock, greed: 1), 34)
        XCTAssertEqual(SupplementalExpeditionRewards.settlementBonus(on: .foundry, elapsed: 301, bosses: 1,
                                                                    level: 10, greed: 1.10), 303)
    }

    func testActualEliteDropIsSmallGoldAndCanApplyAStandardEvolutionAtPickup() throws {
        let battle = Battle(seed: 851, configuration: quiet, startingSupplementalExpedition: .dock)
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.grenadeLauncher, in: .shL, level: 8))
        battle.armoryLoadout = weapons
        battle.applyChassis(try build([(.arms, 3, .a)]))
        battle.time = 120
        battle.position = BattlePoint(x: 1_140, y: 1_200)
        battle.deployEnemy(.brute, at: battle.position, elite: CampaignEliteSpawn(kind: .brute, affix: nil))
        let enemy = try XCTUnwrap(battle.units.last?.id)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.id == enemy })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()

        let chest = try XCTUnwrap(battle.snapshot.pickups.first { $0.kind == .trophy })
        XCTAssertGreaterThan(chest.position.x, Battle.halfArena)
        XCTAssertFalse(chest.isLargeTrophy)
        XCTAssertEqual(try XCTUnwrap(battle.loot.first { $0.kind == .experience }).value, 41.6, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.pickups.contains { $0.kind == .supply })
        XCTAssertNil(battle.snapshot.expeditionTrophy)
        battle.position = BattlePoint(x: chest.position.x, y: chest.position.y)
        battle.gatherLoot(frame)
        XCTAssertEqual(battle.snapshot.expeditionTrophy?.id, chest.id)
        XCTAssertEqual(battle.snapshot.expeditionTrophy?.reward.items.first,
                       .evolution(weapon: .grenadeLauncher, evolution: .barrage))
        XCTAssertEqual(battle.snapshot.loadout?[.grenadeLauncher]?.evolution, .barrage)
        XCTAssertNil(battle.snapshot.operationTrophy)
        XCTAssertEqual(battle.snapshot.goldTrophies, 0)
        XCTAssertTrue(battle.snapshot.editionFinds.isEmpty)
    }

    func testBossGoldAndExperienceMustActuallyBeCollected() throws {
        let tuning = BattleConfiguration(bossTimeScale: 0.01, waveIntervalScale: 1_000)
        let battle = Battle(seed: 762, configuration: tuning, startingSupplementalExpedition: .foundry)
        battle.time = 3 - frame
        battle.step(seconds: frame, movement: .zero)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .warden })
        battle.units[boss].health = 0
        battle.reapDestroyedUnits()
        XCTAssertEqual(battle.snapshot.hud.scrap, 0)
        XCTAssertEqual(battle.snapshot.hud.bossesDefeated, 1)
        let trophy = try XCTUnwrap(battle.snapshot.pickups.first { $0.kind == .trophy })
        XCTAssertTrue(trophy.isLargeTrophy)
        let gems = battle.loot.filter { $0.kind == .experience }
        XCTAssertEqual(gems.count, 18)
        XCTAssertEqual(try XCTUnwrap(gems.first?.value), 12.075, accuracy: 1e-8)
        let bossScrap = try XCTUnwrap(battle.loot.first { $0.kind == .scrap })
        XCTAssertTrue((15...30).contains(Int(bossScrap.value)))
        XCTAssertTrue(bossScrap.sectorScaledScrap)
        XCTAssertTrue(battle.snapshot.editionFinds.isEmpty)
        XCTAssertNil(battle.snapshot.expeditionTrophy)
        var expected = try XCTUnwrap(battle.snapshot.chassis)
        battle.position = BattlePoint(x: trophy.position.x, y: trophy.position.y)
        battle.gatherLoot(frame)
        let receipt = try XCTUnwrap(battle.snapshot.expeditionTrophy)
        let reward = receipt.reward
        XCTAssertTrue((63...113).contains(reward.scrap))
        XCTAssertTrue([3, 5].contains(reward.items.count))

        var stages: [ChassisAssembly.Kind] = []
        for case let .chassisRank(part, rank, branch) in reward.items {
            let previousForm = expected.form
            XCTAssertTrue(expected.rankUp(part))
            XCTAssertEqual(expected[part].rank, rank)
            XCTAssertEqual(expected[part].branch, branch)
            stages.append(.module(part))
            if expected.form != previousForm { stages.append(.form) }
        }
        XCTAssertFalse(stages.isEmpty)
        let clock = battle.snapshot.hud.elapsed
        let position = battle.snapshot.playerPosition
        for (index, stage) in stages.enumerated() {
            let current = try XCTUnwrap(battle.snapshot.chassisAssembly)
            XCTAssertEqual(current.kind, stage)
            XCTAssertEqual(current.montageIndex, index + 1)
            XCTAssertEqual(current.montageCount, stages.count)
            for _ in 0..<187 {
                guard battle.snapshot.chassisAssembly?.id == current.id else { break }
                battle.step(seconds: frame, movement: Vector2(x: 1))
            }
        }
        XCTAssertNil(battle.snapshot.chassisAssembly)
        XCTAssertEqual(battle.snapshot.hud.elapsed, clock)
        XCTAssertEqual(battle.snapshot.playerPosition, position)
        XCTAssertEqual(battle.snapshot.chassis, expected)
        XCTAssertEqual(battle.snapshot.expeditionTrophy, receipt)
    }

    func testCargoAndSettlementAwardScaledScrapOnceWithoutCampaignTrophy() throws {
        let battle = Battle(seed: 201, configuration: quiet, startingSupplementalExpedition: .foundry)
        let cache = SupplementalSectorID.foundry.definition.route.cache
        battle.position = BattlePoint(x: cache.x, y: cache.y)
        battle.time = 60
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.scrap, 30)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.scrap, 30)
        battle.withdraw()
        let receipt = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(receipt.scrap, 50)
        XCTAssertNil(receipt.finalTrophy)
        XCTAssertNil(receipt.operation)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result, receipt)
    }

    func testFinalStandardBossLeavesItsGoldOnTheFieldDuringTheVictoryWindow() throws {
        let tuning = BattleConfiguration(bossTimeScale: 0.01, waveIntervalScale: 1_000)
        let battle = Battle(seed: 332, configuration: tuning, startingSupplementalExpedition: .foundry)
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 8))
        battle.armoryLoadout = weapons
        battle.applyChassis(try build([(.arms, 3, .a)]))
        for encounter in SupplementalSectorID.foundry.definition.bossSchedule {
            battle.time = encounter.appearsAt * 0.01 - frame
            battle.step(seconds: frame, movement: .zero)
            let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == encounter.id })
            battle.units[boss].position = BattlePoint(x: 350, y: -280)
            battle.units[boss].health = 0
            battle.reapDestroyedUnits()
        }
        XCTAssertEqual(battle.snapshot.pickups.filter(\.isLargeTrophy).count, 4)
        XCTAssertNil(battle.snapshot.result)
        for _ in 0..<72 { battle.step(seconds: frame, movement: .zero) }
        XCTAssertNil(battle.snapshot.result)
        for _ in 0..<30 { battle.step(seconds: frame, movement: .zero) }
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.bossesDefeated, 4)
        XCTAssertTrue(result.supplementalExpedition?.isComplete == true)
        XCTAssertEqual(result.scrap, 605)
        XCTAssertNil(result.finalTrophy)
        XCTAssertNil(battle.snapshot.expeditionTrophy)
        XCTAssertNil(battle.snapshot.loadout?[.blaster]?.evolution)
    }

    func testMaxedExpeditionBuildOffersSourceFillersAndKeepsArchiveBranchesOutOfLiveDraft() throws {
        let full = try build([(.core, 5, .a), (.legs, 5, .a), (.arms, 5, .a), (.head, 5, .a), (.back, 5, .c)])
        let archived = ChassisBuild().availableBranches(for: .back, achievements: ["foundryWarden"], includeArchived: true)
        XCTAssertTrue(archived.contains { $0.id == .f })
        XCTAssertFalse(ChassisBuild().availableBranches(for: .back, achievements: ["foundryWarden"]).contains { $0.id == .f })
        var weapons = RobotLoadout()
        for (weapon, slot) in [(WeaponID.blaster, MountSlot.armR), (.flamer, .armL), (.missiles, .shR),
                               (.drones, .shL), (.mines, .back), (.deflector, .chest)] {
            XCTAssertTrue(weapons.equip(weapon, in: slot, level: 8))
        }
        let battle = Battle(seed: 350, configuration: quiet, startingSupplementalExpedition: .dock)
        battle.armoryLoadout = weapons
        battle.applyChassis(full)
        battle.drop(.experience, at: .zero, value: 10)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.armoryChoices.count, 3)
        for choice in battle.snapshot.armoryChoices {
            guard case .expeditionFiller = choice.kind else { return XCTFail("Expected a standard filler") }
        }
    }

    private func build(_ parts: [(ChassisPart, Int, ChassisBranchID)]) throws -> ChassisBuild {
        let modules = try parts.map { part, rank, branch in
            try XCTUnwrap(ChassisModule(part: part, rank: rank, branch: branch))
        }
        return try XCTUnwrap(ChassisBuild(modules: modules))
    }
}
