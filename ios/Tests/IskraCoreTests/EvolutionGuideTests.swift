import Foundation
import XCTest
@testable import IskraCore

final class EvolutionGuideTests: XCTestCase {
    func testEveryRecipeRevealsWithoutFreeCombatTierAndRoundTrips() throws {
        for family in BuildGoal.families {
            var chassis = ChassisBuild()
            for item in family.definition.requirements {
                chassis.fit(try XCTUnwrap(ChassisModule(part: item.part, rank: item.rank, branch: item.branch)))
            }
            let stats = chassis.stats
            XCTAssertEqual(chassis.form, .combatUnit)
            XCTAssertNil(chassis.resolvedFormAppearance.family)
            chassis.revealsRecipeEarly = true
            XCTAssertEqual(chassis.resolvedFormAppearance.family, family)
            XCTAssertEqual(chassis.stats, stats)
            let unlocked = Set(family.definition.requirements.compactMap {
                $0.part.chassisDefinition.branch($0.branch)?.unlock?.achievement
            })
            let route = FamilyGoalRoute(family: family, chassis: chassis, achievements: unlocked)
            XCTAssertEqual(route.remainingRanks, 0)
            XCTAssertEqual(route.status, .complete)
            let copy = try JSONDecoder().decode(ChassisBuild.self, from: JSONEncoder().encode(chassis))
            XCTAssertEqual(copy, chassis)
            XCTAssertEqual(copy.resolvedFormAppearance.family, family)
        }
    }

    func testGuidePicksCompatibleBranchAndHonorsConflictsAndBans() throws {
        for (robot, expected) in [(RobotID.iskra, ChassisFamily.lancet), (.razryad, .lancet), (.goliath, .fort),
                                  (.osa, .interceptor), (.pepel, .interceptor)] {
            let gun = robot.prototype.startingLoadout(roll: 0)
            var build = ChassisBuild(robot: robot)
            let guide = EvolutionGuide(robot: robot, chassis: build, loadout: gun, goal: nil, achievements: [])
            XCTAssertEqual(guide.family, expected)
            let part = try XCTUnwrap(guide.recipe.first)
            let alternate = try XCTUnwrap(build.availableBranches(for: part.part).first { $0.id != part.branch })
            let choice = ArmoryChoice(kind: .branch(part.part, alternate.id), level: 3)
            XCTAssertFalse(guide.recommends(choice, in: build))
            let ban: Set<String> = ["module/\(part.part.rawValue)"]
            let substitute = EvolutionGuide(robot: robot, chassis: build, loadout: gun, goal: .family(expected),
                                             achievements: [], banished: ban)
            XCTAssertNotEqual(substitute.family, expected)
            build.fit(try XCTUnwrap(ChassisModule(part: part.part, rank: 3, branch: alternate.id)))
            XCTAssertNotEqual(EvolutionGuide(robot: robot, chassis: build, loadout: gun, goal: nil, achievements: []).family, expected)
        }
    }

    func testStandaloneSerpentGoalOwnsItsFreeRankAndRecommendationUntilInstalled() throws {
        let earned: Set<String> = [EvolutionGuide.serpentUnlock]
        let kit = RobotID.iskra.prototype.startingLoadout(roll:0)
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part:.legs, rank:2, branch:nil)))
        func guide(_ rewards: Set<String>, ban: Set<String> = []) -> EvolutionGuide {
            EvolutionGuide(robot:.iskra, chassis:chassis, loadout:kit, goal:.part(.legs,.g),
                           achievements:rewards, banished:ban)
        }
        let drive = guide(earned)
        XCTAssertNil(drive.family)
        XCTAssertEqual(drive.branch(for:.legs),.g)
        XCTAssertTrue(drive.recommends(ArmoryChoice(kind:.branch(.legs,.g), level:3), in:chassis))
        XCTAssertEqual(drive.reward(after:1, chassis:chassis,loadout:kit,achievements:earned,banished:[]), .chassis(.legs))
        XCTAssertNotEqual(guide([]).branch(for:.legs),.g)
        XCTAssertNil(guide(earned,ban:["module/legs"]).branch(for:.legs))
        chassis.fit(try XCTUnwrap(ChassisModule(part:.legs, rank:3, branch:.g)))
        XCTAssertNotEqual(guide(earned).branch(for:.legs),.g)
        XCTAssertEqual(chassis.evolutionMove,.serpent)
    }

    func testSalvageFirstFreeBranchThenNormalLevelNotSpentOrDuplicated() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 2)))
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .a)))
        let battle = field(build)
        try defeatFirstBoss(in: battle)
        XCTAssertTrue(battle.snapshot.hammerSalvagePending)
        XCTAssertFalse(battle.snapshot.choosingRewardBranch)
        XCTAssertTrue(battle.installHammerDrive(.legs))
        let offer = battle.snapshot
        XCTAssertTrue(offer.choosingRewardBranch)
        XCTAssertEqual(offer.choosingChassisPart, .core)
        XCTAssertFalse(offer.canRerollArmoryChoices)
        XCTAssertTrue(offer.banishableArmoryChoices.isEmpty)
        battle.cancelChassisBranchChoice()
        XCTAssertTrue(battle.snapshot.choosingRewardBranch)
        let pick = try XCTUnwrap(offer.armoryChoices.first { $0.kind == .branch(.core, .a) })
        battle.choose(pick)
        battle.choose(pick)
        XCTAssertEqual(battle.snapshot.chassis?[.core].rank, 3)
        XCTAssertEqual(battle.snapshot.chassis?.hammerDrive, .legs)
        XCTAssertEqual(battle.snapshot.evolutionReward?.item, .part(.core, 3))
        XCTAssertEqual(battle.snapshot.hud.level, 1)
        XCTAssertTrue(battle.snapshot.chassisAssembly?.isFreeReward == true)
        var reveal = false
        let now = battle.time
        for _ in 0..<420 where battle.snapshot.chassisAssembly != nil {
            if let stage = battle.snapshot.chassisAssembly, stage.isRecipeReveal {
                reveal = true
                XCTAssertNil(stage.before.resolvedFormAppearance.family)
                XCTAssertEqual(stage.after.resolvedFormAppearance.family, .fort)
                XCTAssertEqual(stage.beforeForm, stage.afterForm)
            }
            battle.step(seconds: 1.0 / 60, movement: .zero)
        }
        XCTAssertEqual(battle.time, now)
        XCTAssertTrue(reveal)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertEqual(battle.snapshot.chassis?.resolvedFormAppearance.family, .fort)
        battle.drop(.experience, at: battle.position, value: 5)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertFalse(battle.snapshot.choosingRewardBranch)
        XCTAssertEqual(battle.snapshot.hud.level, 2)
    }

    func testSecondBossRedirectsOneRankOnlyOnceAndMaxGunFallsBack() throws {
        var build = ChassisBuild()
        for req in ChassisFamily.fort.definition.requirements {
            build.fit(try XCTUnwrap(ChassisModule(part: req.part, rank: 3, branch: req.branch)))
        }
        let battle = field(build)
        try defeatFirstBoss(in: battle)
        XCTAssertTrue(battle.installHammerDrive(.arms))
        for _ in 0..<250 where battle.snapshot.chassisAssembly != nil {
            battle.step(seconds: 1.0 / 60, movement: .zero)
        }
        XCTAssertEqual(battle.snapshot.chassis?.totalRanks, 7)
        var gun = try XCTUnwrap(battle.snapshot.loadout)
        let plan = try XCTUnwrap(battle.currentEvolutionGuide)
        let mount = try XCTUnwrap(gun.weapons.first)
        XCTAssertEqual(plan.reward(after: 2, chassis: build, loadout: gun, achievements: [], banished: []), .weapon(mount.slot))
        while gun.rankUp(mount.weapon) {}
        XCTAssertEqual(plan.reward(after: 2, chassis: build, loadout: gun, achievements: [], banished: []), .chassis(.legs))
        XCTAssertNil(plan.reward(after: 3, chassis: build, loadout: gun, achievements: [], banished: []))
        XCTAssertNil(plan.reward(after: 2, chassis: build, loadout: gun, achievements: [],
                                 banished: Set(ChassisPart.allCases.map { "module/\($0.rawValue)" })))
    }

    func testAlternateBranchIsNotOverwrittenByGuide() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 2)))
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .a)))
        let battle = field(build)
        try defeatFirstBoss(in: battle)
        XCTAssertTrue(battle.installHammerDrive(.legs))
        battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .branch(.core, .b) }))
        XCTAssertEqual(battle.snapshot.chassis?[.core].branch, .b)
        XCTAssertNil(battle.snapshot.chassis?.resolvedFormAppearance.family)
        XCTAssertNotEqual(battle.currentEvolutionGuide?.family, .fort)
    }

    func testLegacyAndFriendsDontGainFreeRanksOrNewBranch() throws {
        let config = BattleConfiguration(quickSortie: true)
        let data = try JSONEncoder().encode(config)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("evolutionRules"))
        let old = try JSONDecoder().decode(BattleConfiguration.self, from: data)
        XCTAssertNil(old.evolutionRules)
        XCTAssertNil(BattleConfiguration.friendChallenge.evolutionRules)
        let battle = Battle(seed: 6, configuration: old, armoryEnabled: true)
        XCTAssertNil(battle.currentEvolutionGuide)
        try defeatFirstBoss(in: battle)
        XCTAssertNil(battle.snapshot.evolutionReward)
        XCTAssertEqual(battle.snapshot.chassis?.totalRanks, 1)
        let chassis = ChassisBuild()
        XCTAssertFalse(chassis.availableBranches(for: .legs).contains { $0.id == .g })
        XCTAssertTrue(chassis.availableBranches(for: .legs, achievements: [EvolutionGuide.serpentUnlock]).contains { $0.id == .g })
    }

    private func field(_ build: ChassisBuild) -> Battle {
        Battle(robot: .goliath, seed: 56,
               configuration: .init(waveIntervalScale: 1000, quickSortie: true, offersHammerSalvage: true,
                                     evolutionRules: true), armoryEnabled: true, startingChassis: build,
               startingBuildGoal: .family(.fort))
    }

    private func defeatFirstBoss(in battle: Battle) throws {
        battle.time = BattleConfiguration.quickSortieArrivals[0]
        battle.runDirector()
        battle.units.removeAll { $0.boss == nil }
        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
    }
}

extension EvolutionGuideTests {
    func testGuidedStartsCoverEveryRecipeWithoutOverridingAnExplicitTarget() throws {
        var seen = Set<ChassisFamily>()
        for robot in [RobotID.iskra, .razryad, .goliath, .osa, .pepel] {
            for seed in [UInt64(41), 42] {
                let start = SharedSortie(seed: seed, robot: robot)
                let battle = start.setup.makeBattle(runID: UUID())
                let guide = try XCTUnwrap(battle.currentEvolutionGuide)
                let weapon = try XCTUnwrap(guide.weapon)
                seen.insert(try XCTUnwrap(guide.family))
                XCTAssertTrue(guide.recipe.contains { weapon.catalysts(campaign: true).contains($0.part) })
                XCTAssertEqual(guide, start.setup.makeBattle(runID: UUID()).currentEvolutionGuide)
                for target in BuildGoal.families {
                    let chosen = SharedSortie(seed: seed, robot: robot, goal: .family(target))
                    XCTAssertEqual(chosen.setup.makeBattle(runID: UUID()).currentEvolutionGuide?.family, target)
                }
            }
        }
        XCTAssertEqual(seen, Set(BuildGoal.families))
    }

    func testOnlyDefeatingTheSerpentUnlocksTheRouteAcrossAllPickers() throws {
        let goal = BuildGoal.part(.legs, .g)
        var pilot = PilotProgress()
        let n = try XCTUnwrap(MapID.rust.data.bosses.firstIndex(of: .serpent))
        for count in [n, n + 1] {
            let report = BattleResult(phase: .defeated, map: .rust, robot: .iskra, elapsed: 301, kills: 70,
                                      bossesDefeated: count, scrap: 10, level: 8)
            XCTAssertTrue(pilot.record(report, runID: UUID()))
            let unlocked = count > n
            let achievements = pilot.fieldAchievementIDs
            XCTAssertEqual(goal.isAvailable(achievements: achievements), unlocked)
            XCTAssertEqual(BuildGoal.catalog(achievements: achievements).contains(goal), unlocked)
            let development = DevelopmentProgress(profile: pilot)
            XCTAssertEqual(development.fieldBranches(.init(part: .legs)).contains { $0.goal == goal }, unlocked)
            let field = Battle(seed: 41, configuration: .init(evolutionRules: true), armoryEnabled: true,
                               chassisAchievements: achievements)
            XCTAssertEqual(field.setBuildGoal(goal), unlocked)
            let page = RunBlueprint(snapshot: field.snapshot, achievements: achievements)
            XCTAssertEqual(page.modules.flatMap(\.branches).contains { $0.goal == goal }, unlocked)
        }
        XCTAssertEqual(try JSONDecoder().decode(BuildGoal.self, from: JSONEncoder().encode(goal)), goal)
        XCTAssertNil(SharedSortie(seed: 72, robot: .iskra, goal: goal).goal)
    }
}
