import Foundation
import XCTest
@testable import IskraCore

final class DevelopmentProgressTests: XCTestCase {
    func testHangarUsesSettledBranchGateAndKeepsArchivedBranchesDistinct() throws {
        let empty = DevelopmentProgress(profile: PilotProgress())
        let gate = try XCTUnwrap(ChassisPart.core.chassisDefinition.branch(.e)?.unlock)
        XCTAssertEqual(empty.status(for: .branch(.core, .e)).state, .locked)
        XCTAssertEqual(empty.status(for: .branch(.core, .e)).detail, gate.detail)
        XCTAssertEqual(empty.status(for: .branch(.core, .d)).state, .archived)

        let oldData = Data(#"{"schemaVersion":2,"bestByMap":{"cryo":4},"clearedMaps":["rust"],"prototypeMilestones":["evolve1"]}"#.utf8)
        let profile = try JSONDecoder().decode(PilotProgress.self, from: oldData)
        let progress = DevelopmentProgress(profile: profile)
        let evolution = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        XCTAssertEqual(progress.mode, .reference)
        XCTAssertEqual(profile.chassisAchievementIDs, ["spillwaySluice"])
        XCTAssertEqual(progress.status(for: .branch(.core, .e)).state, .available)
        XCTAssertEqual(progress.status(for: .evolution(evolution)).state, .reference)
        XCTAssertEqual(progress.status(for: .evolution(evolution)).requiredRank, Armory.campaignLevelLimit)
        XCTAssertFalse(progress.status(for: .evolution(evolution)).known)
    }

    func testEvolutionMovesFromReadyToOfferedToInstalledAndPersistsOnlyTheChosenPath() throws {
        let first = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let plan = try XCTUnwrap(WeaponID.blaster.evolutions.last)
        XCTAssertNotEqual(first, plan)
        let battle = try blasterBattle(level: Armory.campaignLevelLimit)
        XCTAssertTrue(battle.setEvolutionPlan(plan))
        var tracker = EncounterTracker(source: .campaign(.rust))

        var progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.status(for: .evolution(plan)).state, .awaitingTrophy)
        XCTAssertTrue(progress.status(for: .evolution(plan)).isPlanned)
        XCTAssertEqual(progress.nextEvolution?.evolution, plan)
        XCTAssertEqual(progress.nextEvolution?.remainingSteps, 0)
        XCTAssertNil(tracker.observe(battle.snapshot))

        battle.drop(.trophy, at: .zero, value: 1)
        battle.step(seconds: 1 / 60, movement: .zero)
        progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.status(for: .evolution(plan)).state, .offered)
        XCTAssertEqual(progress.status(for: .evolution(first)).state, .offered)

        let choice = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .evolve(.blaster, plan) })
        battle.choose(choice)
        progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.status(for: .evolution(plan)).state, .installed)
        XCTAssertEqual(progress.status(for: .evolution(first)).state, .alternate)
        XCTAssertNil(progress.nextEvolution)

        let receipt = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(receipt.evolutions, [plan])
        XCTAssertNil(tracker.observe(battle.snapshot))
        var pilot = PilotProgress()
        XCTAssertTrue(pilot.recordEncounters(receipt))
        XCTAssertEqual(pilot.scrap, 0)
        var restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(pilot))
        XCTAssertEqual(restored.discoveredEvolutions, [plan])
        XCTAssertFalse(restored.recordEncounters(receipt))
        XCTAssertTrue(DevelopmentProgress(profile: restored).status(for: .evolution(plan)).known)
        XCTAssertFalse(DevelopmentProgress(profile: restored).status(for: .evolution(first)).known)
    }

    func testBanishOfActualLevelOfferBlocksTheMatchingEvolution() throws {
        let goal = BuildGoal.weapon(.blaster)
        let battle = Battle(seed: 21, permanentUpgrades: PermanentBonuses(upgrades: [.banish: 1]), startingBuildGoal: goal)
        battle.drop(.experience, at: .zero, value: 40)
        battle.step(seconds: 1 / 60, movement: .zero)
        let choice = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        let evolution = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        XCTAssertEqual(DevelopmentProgress(snapshot: battle.snapshot).status(for: .weapon(.blaster)).state, .offered)

        XCTAssertTrue(battle.banish(choice))
        let progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.status(for: .weapon(.blaster)).state, .blocked)
        XCTAssertEqual(progress.status(for: .evolution(evolution)).state, .blocked)
        XCTAssertNil(progress.nextEvolution)
    }

    func testBanishLeavesOtherCatalystViableAndKeepsAnAlreadyMetCatalyst() throws {
        let evolution = try XCTUnwrap(WeaponID.cryo.evolutions.first)
        for backRank in [2, 3] {
            let battle = try cryoBattleOfferingBackRank(backRank)
            let offer = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .module(.back) })
            XCTAssertTrue(battle.banish(offer))

            let progress = DevelopmentProgress(snapshot: battle.snapshot)
            let state = progress.status(for: .evolution(evolution))
            let first = try XCTUnwrap(state.catalysts.first { $0.part == .back })
            let other = try XCTUnwrap(state.catalysts.first { $0.part == .arms })
            XCTAssertTrue(first.isBanished)
            XCTAssertEqual(first.isMet, backRank == 3)
            XCTAssertEqual(first.isViable, backRank == 3)
            XCTAssertFalse(other.isBanished)
            XCTAssertTrue(other.isViable)
            XCTAssertEqual(state.state, backRank == 3 ? .awaitingTrophy : .inProgress)
            XCTAssertEqual(progress.nextEvolution?.remainingSteps, backRank == 3 ? 0 : 1)
        }
    }

    func testFormsAndFamilyShowActualBuildAndThresholds() throws {
        let family = try XCTUnwrap(ChassisFamily.allCases.first { $0.definition.isActive })
        let modules = try family.definition.requirements.map { item in
            try XCTUnwrap(ChassisModule(part: item.part, rank: item.rank, branch: item.branch))
        }
        var chassis = try XCTUnwrap(ChassisBuild(modules: modules))
        XCTAssertTrue(chassis.setWorkshopForm(.assault))
        chassis.setFormAppearance(.init(family: family))
        let battle = Battle(seed: 18, armoryEnabled: true, startingChassis: chassis)
        let progress = DevelopmentProgress(snapshot: battle.snapshot)

        XCTAssertEqual(progress.totalRanks, ChassisForm.assault.threshold)
        XCTAssertEqual(progress.form, .assault)
        XCTAssertEqual(progress.nextForm, .colossus)
        XCTAssertEqual(progress.status(for: .form(.assault)).state, .installed)
        XCTAssertEqual(progress.status(for: .form(.combatUnit)).state, .reached)
        XCTAssertEqual(progress.status(for: .form(.colossus)).requiredRank, .some(ChassisForm.colossus.threshold))
        XCTAssertEqual(progress.status(for: .family(family)).state, .installed)
    }

    func testOperationsReportNativeRecipeAndDoNotDiscoverInstalledPaths() throws {
        let primary = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let secondary = try XCTUnwrap(WeaponID.blaster.evolutions.last)
        let battle = Battle(seed: 20, startingOperation: .beacon)
        let progress = DevelopmentProgress(snapshot: battle.snapshot, achievements: ["spillwaySluice"])
        XCTAssertEqual(progress.mode, .operation)
        XCTAssertNil(progress.nextEditionOdds)
        XCTAssertEqual(progress.status(for: .weapon(.deflector)).state, .modeExcluded)
        XCTAssertEqual(progress.status(for: .branch(.core, .e)).state, .locked)
        XCTAssertEqual(progress.status(for: .evolution(primary)).requiredRank, Armory.operationLevelLimit)
        XCTAssertEqual(progress.status(for: .evolution(primary)).state, .inProgress)
        XCTAssertEqual(progress.status(for: .evolution(secondary)).state, .modeExcluded)

        let fitted = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: Armory.operationLevelLimit))
        battle.armoryLoadout = try XCTUnwrap(RobotLoadout(weapons: [fitted]))
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: Armory.catalystRank, branch: .a))
        battle.applyChassis(try XCTUnwrap(ChassisBuild(modules: [arms])))
        let ready = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(ready.nextEvolution?.evolution, primary)
        XCTAssertEqual(ready.status(for: .evolution(primary)).state, .awaitingTrophy)
        XCTAssertTrue(ready.status(for: .evolution(primary)).detail?.contains("Для эволюции нужен контейнер элиты.") == true)

        battle.drop(.trophy, at: .zero, value: 1)
        let visible = DevelopmentProgress(snapshot: battle.snapshot).status(for: .evolution(primary))
        XCTAssertTrue(visible.detail?.contains("Подберите контейнер элиты.") == true)
        battle.step(seconds: 1 / 60, movement: .zero)
        let snapshot = battle.snapshot
        XCTAssertNotNil(snapshot.operationTrophy)
        XCTAssertEqual(snapshot.goldTrophies, 0)
        var tracker = EncounterTracker(source: .operation(.beacon))
        XCTAssertNil(tracker.observe(snapshot))
        let installed = DevelopmentProgress(snapshot: snapshot).status(for: .evolution(primary))
        XCTAssertEqual(installed.state, .installed)
        XCTAssertFalse(installed.known)
    }

    func testPracticeShowsEquippedPathWithoutGivingItCampaignKnowledge() throws {
        let given = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let known = try XCTUnwrap(WeaponID.blaster.evolutions.last)
        let fitted = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: Armory.campaignLevelLimit, evolution: given))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [fitted]))
        let battle = Battle(seed: 55, startingLoadout: loadout, sandbox: true)
        let practice = DevelopmentProgress(snapshot: battle.snapshot, isPractice: true, knownEvolutions: [known])
        XCTAssertEqual(practice.mode, .practice)
        XCTAssertEqual(practice.status(for: .evolution(given)).state, .installed)
        XCTAssertFalse(practice.status(for: .evolution(given)).known)
        XCTAssertTrue(practice.status(for: .evolution(known)).known)
        XCTAssertNil(practice.nextEvolution)
    }

    func testExpeditionReportsPrimaryRankEightRecipeAndUsesLooseTrophies() throws {
        let primary = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let alternate = try XCTUnwrap(WeaponID.blaster.evolutions.last)
        let fitted = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: Armory.operationLevelLimit))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [fitted]))
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: Armory.catalystRank, branch: .a))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [arms]))
        let battle = Battle(seed: 55, startingSupplementalExpedition: .dock)
        battle.armoryLoadout = loadout
        battle.applyChassis(chassis)
        let progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.mode, .expedition)
        XCTAssertEqual(progress.armoryProgression, .expedition)
        XCTAssertNil(progress.nextEditionOdds)
        XCTAssertEqual(progress.status(for: .weapon(.deflector)).state, .missing)
        XCTAssertEqual(progress.nextEvolution?.evolution, primary)
        XCTAssertEqual(progress.status(for: .evolution(primary)).requiredRank, Armory.operationLevelLimit)
        XCTAssertEqual(progress.status(for: .evolution(primary)).state, .awaitingTrophy)
        XCTAssertEqual(progress.status(for: .evolution(alternate)).state, .modeExcluded)

        battle.drop(.trophy, at: battle.position, value: 1)
        let pickup = DevelopmentProgress(snapshot: battle.snapshot).status(for: .evolution(primary))
        XCTAssertEqual(pickup.state, .awaitingTrophy)
        XCTAssertTrue(pickup.detail?.contains("Подберите золотой трофей.") == true)
    }

    func testCampaignRarityForecastUsesActualReserveAndFindsForFourthBoss() throws {
        var observations = Set<Bool>()
        for seed in 1...24 where observations.count < 2 {
            let battle = Battle(seed: UInt64(seed), armoryEnabled: true)
            for boss in MapID.rust.data.bosses.prefix(3) {
                battle.deployBoss(boss)
                let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == boss })
                battle.units[index].health = 0
                battle.reapDestroyedUnits()
            }
            let snapshot = battle.snapshot
            let forecast = try XCTUnwrap(DevelopmentProgress(snapshot: snapshot).nextEditionOdds)
            let dry = snapshot.editionFinds.isEmpty && snapshot.editionReserve == nil
            XCTAssertEqual(forecast.bossNumber, 4)
            XCTAssertEqual(forecast.dry, dry)
            XCTAssertEqual(forecast.odds, CampaignRewards.editionOdds(for: .boss(4), dry: dry))
            observations.insert(dry)
        }
        XCTAssertEqual(observations, [false, true])
    }

    private func blasterBattle(level: Int) throws -> Battle {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: level))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let module = try XCTUnwrap(ChassisModule(part: .arms, rank: ChassisBuild.branchRank, branch: .a))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [module]))
        return Battle(seed: 20, startingLoadout: loadout, startingChassis: chassis)
    }

    private func cryoBattleOfferingBackRank(_ rank: Int) throws -> Battle {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .cryo, slot: .armR, level: Armory.campaignLevelLimit))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let back = try XCTUnwrap(ChassisModule(part: .back, rank: rank, branch: rank >= ChassisBuild.branchRank ? .b : nil))
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: 2))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [back, arms]))
        var offered: Battle?
        for seed in UInt64(1)...16 {
            let battle = Battle(seed: seed, startingLoadout: loadout, permanentUpgrades: PermanentBonuses(upgrades: [.banish: 1]),
                                startingChassis: chassis)
            battle.drop(.experience, at: .zero, value: 40)
            battle.step(seconds: 1 / 60, movement: .zero)
            if battle.snapshot.armoryChoices.contains(where: { $0.kind == .module(.back) }) {
                offered = battle
                break
            }
        }
        return try XCTUnwrap(offered)
    }
}
