import XCTest
@testable import IskraCore

final class RunBlueprintTests: XCTestCase {
    func testSlotsMatchLiveMountsAndLinksWithoutChangingTheBattle() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, in: .armL))
        XCTAssertTrue(loadout.equip(.drones, in: .shR))
        XCTAssertTrue(loadout.equip(.beltgun, in: .armR))
        let battle = Battle(seed: 70, startingLoadout: loadout)
        let before = battle.snapshot
        let map = RunBlueprint(snapshot: before)
        XCTAssertEqual(map.slots.map(\.id), MountSlot.allCases)
        XCTAssertEqual(map.modules.map(\.module), before.chassis?.modules)
        for slot in map.slots {
            XCTAssertEqual(slot.mount, loadout[slot.id])
            XCTAssertEqual(slot.weapons.map(\.id), WeaponID.allCases.filter { $0.canMount(in: slot.id) })
        }
        let blaster = try XCTUnwrap(map.weapons.first { $0.id == .blaster })
        XCTAssertEqual(blaster.link, .support)
        XCTAssertTrue(blaster.linkActive)
        XCTAssertFalse(map.weapons.contains { $0.mount == nil && $0.linkActive })
        // Both wrists are busy. The spare left shoulder can take a lens but not a saw fork.
        let open = try XCTUnwrap(map.weapons.first { $0.id == .cryo })
        XCTAssertEqual(open.progress.status, .active)
        XCTAssertTrue(try XCTUnwrap(open.nextStep).contains(WeaponID.cryo.displayName))
        XCTAssertEqual(loadout.firstAvailableSlot(for: .cryo), .shL)
        let blocked = try XCTUnwrap(map.weapons.first { $0.id == .saw })
        XCTAssertEqual(blocked.progress.status, .unavailable)
        XCTAssertEqual(blocked.nextStep, blocked.progress.reason)
        XCTAssertFalse(blocked.canPlan)
        XCTAssertEqual(before, battle.snapshot)
    }

    func testSelectedGoalKeepsRealOfferHistoryAndBanishReason() throws {
        let battle = Battle(seed: 1, permanentUpgrades: PermanentBonuses(upgrades: [.banish: 1]),
                            startingBuildGoal: .weapon(.deflector))
        battle.drop(.experience, at: .zero, value: 200)
        battle.step(seconds: 1 / 60, movement: .zero)
        let snapshot = battle.snapshot
        let map = RunBlueprint(snapshot: snapshot)
        XCTAssertEqual(map.goal?.misses, 1)
        XCTAssertEqual(map.weapons.first { $0.id == .deflector }?.progress, snapshot.buildGoal)
        XCTAssertFalse(map.weapons.contains(where: \.canPlan))
        let rank = try XCTUnwrap(snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        XCTAssertTrue(battle.banish(rank))
        let updated = RunBlueprint(snapshot: battle.snapshot)
        let blaster = try XCTUnwrap(updated.weapons.first { $0.id == .blaster })
        XCTAssertEqual(blaster.progress.status, .unavailable)
        XCTAssertEqual(blaster.progress, battle.buildGoalProgress(for: .weapon(.blaster)))
    }

    func testBanishBlocksPlansOnlyWhenThereIsNoOtherCatalyst() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster))
        XCTAssertTrue(loadout.equip(.cryo))
        let battle = Battle(seed: 84, configuration: .init(quickSortie: true), startingLoadout: loadout,
                            permanentUpgrades: PermanentBonuses(upgrades: [.banish: 1]))
        battle.drop(.experience, at: .zero, value: 5)
        battle.step(seconds: 1 / 60, movement: .zero)
        let arms = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .module(.arms) })
        XCTAssertTrue(battle.banish(arms))
        battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first))
        XCTAssertEqual(battle.snapshot.phase, .playing)
        let map = RunBlueprint(snapshot: battle.snapshot)
        let blocked = try XCTUnwrap(map.modules.first { $0.id == .arms })
        XCTAssertTrue(blocked.nextStep.contains("исключена"))
        XCTAssertTrue(blocked.branches.allSatisfy { $0.status == .unavailable })
        let blaster = try XCTUnwrap(map.weapons.first { $0.id == .blaster })
        XCTAssertFalse(blaster.canPlan)
        XCTAssertNil(blaster.nextLevel)
        XCTAssertTrue(blaster.nextStep.contains("исключено"))
        let cryo = try XCTUnwrap(map.weapons.first { $0.id == .cryo })
        XCTAssertTrue(cryo.canPlan)
        XCTAssertEqual(cryo.nextLevel, (cryo.mount?.level ?? 0) + 1)
        XCTAssertEqual(cryo.catalystProgress.filter(\.isViable).map(\.part), [.back])
    }

    func testAlternateCatalystAndPlannedPathTrackTrophyAndInstalledChoice() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.cryo, level: Armory.campaignLevelLimit))
        var chassis = ChassisBuild()
        XCTAssertTrue(chassis.rankUp(.back))
        XCTAssertTrue(chassis.rankUp(.back))
        let battle = Battle(seed: 71, startingLoadout: loadout, startingChassis: chassis)
        func cryo() throws -> RunBlueprint.Weapon {
            try XCTUnwrap(RunBlueprint(snapshot: battle.snapshot).weapons.first { $0.id == .cryo })
        }
        let start = try cryo()
        XCTAssertEqual(start.evolutions, [.zero, .cryofork])
        XCTAssertTrue(start.canPlan)
        XCTAssertEqual(start.progress.catalyst, .back)
        XCTAssertEqual(start.catalysts.map(\.rank), [0, 2])
        XCTAssertFalse(start.recipeReady)
        XCTAssertTrue(battle.setEvolutionPlan(.cryofork))
        XCTAssertTrue(chassis.rankUp(.back, branch: .c))
        battle.applyChassis(chassis)
        let ready = try cryo()
        XCTAssertEqual(ready.plan, .cryofork)
        XCTAssertTrue(ready.recipeReady)
        XCTAssertFalse(ready.canEvolve)
        XCTAssertEqual(ready.catalystProgress.filter(\.isMet).map(\.part), [.back])
        XCTAssertTrue(ready.nextStep.contains("трофей"))
        battle.drop(.trophy, at: .zero, value: 1)
        battle.step(seconds: 1 / 60, movement: .zero)
        let offered = try cryo()
        XCTAssertTrue(offered.canEvolve)
        XCTAssertFalse(offered.canPlan)
        battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first))
        let installed = try cryo()
        XCTAssertNil(installed.plan)
        XCTAssertEqual(installed.mount?.evolution, .cryofork)
        XCTAssertFalse(installed.recipeReady)
        XCTAssertFalse(installed.canPlan)
        XCTAssertTrue(installed.nextStep.contains(EvolutionID.cryofork.displayName))
    }

    func testBranchesSeparateAchievementLocksFromConflictsAndExcludeWorkshopOnlyParts() throws {
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a)))
        let battle = Battle(seed: 72, armoryEnabled: true, startingChassis: chassis)
        let map = RunBlueprint(snapshot: battle.snapshot)
        let branches = map.modules.flatMap(\.branches)
        XCTAssertEqual(branches.first { $0.goal == .part(.core, .e) }?.status, .locked)
        XCTAssertEqual(branches.first { $0.goal == .part(.arms, .a) }?.status, .complete)
        XCTAssertEqual(branches.first { $0.goal == .part(.arms, .c) }?.status, .unavailable)
        XCTAssertFalse(branches.contains { $0.goal == .part(.legs, .g) || $0.goal == .part(.core, .d) })
        let unlocked = RunBlueprint(snapshot: battle.snapshot, achievements: ["spillwaySluice"])
        XCTAssertEqual(unlocked.modules.flatMap(\.branches).first { $0.goal == .part(.core, .e) }?.status, .active)
    }

    func testFamilyNeedsBothBranchesAndAssaultThresholdBeforeSelection() throws {
        var chassis = ChassisBuild()
        for part in [ChassisPart.legs, .core] {
            chassis.fit(try XCTUnwrap(ChassisModule(part: part, rank: 3, branch: .a)))
        }
        let battle = Battle(seed: 73, armoryEnabled: true, startingChassis: chassis)
        let map = RunBlueprint(snapshot: battle.snapshot)
        XCTAssertEqual(map.families.map(\.id), ProgressionMap.families().map(\.id))
        let fort = try XCTUnwrap(map.families.first { $0.id == .fort })
        XCTAssertEqual(fort.status, .active)
        XCTAssertEqual(fort.requirements.map(\.status), [.complete, .complete])
        XCTAssertTrue(fort.nextStep.contains("6/9"))
        XCTAssertEqual(map.families.first { $0.id == .carousel }?.status, .unavailable)
        chassis.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .a)))
        battle.applyChassis(chassis)
        let upgraded = RunBlueprint(snapshot: battle.snapshot)
        XCTAssertEqual(upgraded.families.filter(\.isSelected).map(\.id), [.fort])
        XCTAssertEqual(upgraded.families.first { $0.id == .fort }?.status, .complete)
    }

    func testOperationsAndExpeditionsFollowTheirOwnRecipesAndTrophyRules() throws {
        for battle in [Battle(seed: 74, startingOperation: .beacon),
                       Battle(seed: 75, startingSupplementalExpedition: .dock)] {
            var loadout = RobotLoadout()
            XCTAssertTrue(loadout.equip(.cryo, level: Armory.operationLevelLimit))
            battle.armoryLoadout = loadout
            var chassis = ChassisBuild()
            chassis.fit(try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a)))
            battle.applyChassis(chassis)
            let map = RunBlueprint(snapshot: battle.snapshot, achievements: ["spillwaySluice"])
            let operation = battle.snapshot.operation != nil
            XCTAssertFalse(map.canSetGoal)
            XCTAssertEqual(map.progression, operation ? .operation : .expedition)
            XCTAssertEqual(map.weapons.contains { $0.id == .deflector }, !operation)
            let cryo = try XCTUnwrap(map.weapons.first { $0.id == .cryo })
            XCTAssertEqual(cryo.recipe.weaponLevel, Armory.operationLevelLimit)
            XCTAssertEqual(cryo.evolutions, [.zero])
            XCTAssertEqual(cryo.catalysts.map(\.part), [.arms])
            XCTAssertFalse(cryo.canPlan)
            XCTAssertTrue(cryo.recipeReady)
            XCTAssertTrue(cryo.nextStep.contains(operation ? "контейнер" : "трофей"))
        }
    }

    func testPracticeCompletedAndUnarmedRunsDoNotOfferCampaignActions() {
        let unarmed = RunBlueprint(snapshot: Battle(seed: 76).snapshot)
        XCTAssertFalse(unarmed.canSetGoal)
        XCTAssertFalse(unarmed.hasChassis)
        XCTAssertTrue(unarmed.slots.isEmpty)
        let practice = RunBlueprint(snapshot: Battle(seed: 77, sandbox: true).snapshot)
        XCTAssertEqual(practice.mode, .practice)
        XCTAssertFalse(practice.canSetGoal)
        XCTAssertFalse(practice.weapons.contains(where: \.canPlan))
        let battle = Battle(seed: 78, armoryEnabled: true)
        XCTAssertTrue(RunBlueprint(snapshot: battle.snapshot).canSetGoal)
        battle.withdraw()
        let ended = RunBlueprint(snapshot: battle.snapshot)
        XCTAssertFalse(ended.canSetGoal)
        XCTAssertFalse(ended.weapons.contains(where: \.canPlan))
    }
}
