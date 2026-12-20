import XCTest
@testable import IskraCore

final class ProgressionMapTests: XCTestCase {
    func testExpeditionRecipesMatchTheLiveStandardRules() throws {
        let battle = Battle(seed: 14, startingSupplementalExpedition: .foundry)
        let progress = DevelopmentProgress(snapshot: battle.snapshot)
        XCTAssertEqual(progress.mode, .expedition)
        XCTAssertEqual(progress.armoryProgression, .expedition)
        XCTAssertNil(progress.nextEditionOdds)
        for weapon in WeaponID.allCases {
            let entry = ProgressionMap.weapon(weapon)
            let recipe = try XCTUnwrap(entry.recipe(progression: progress.armoryProgression))
            XCTAssertEqual(recipe.weaponLevel, 8)
            XCTAssertEqual(recipe.evolutions, Array(weapon.evolutions.prefix(1)))
            XCTAssertEqual(recipe.catalysts, [weapon.definition.operationCatalyst])
            XCTAssertEqual(entry.levels(progression: .expedition).last?.level, 8)
            XCTAssertEqual(progress.status(for: .weapon(weapon)).requiredRank, 8)
        }
    }

    func testPartSectionsAndWeaponRowsFollowTheAuthoredOrder() {
        let parts = ProgressionMap.parts
        XCTAssertEqual(parts.map(\.part), [.core, .legs, .arms, .head, .back])
        XCTAssertEqual(ProgressionMap.weapons.map(\.weapon), [
            .blaster, .drones, .arc, .missiles, .flamer, .mines, .gravity, .cryo, .rail,
            .saw, .nanites, .shock, .magnet, .volt, .beltgun, .cannon, .grenadeLauncher, .deflector,
        ])
        XCTAssertEqual(parts.map { $0.weapons.map(\.weapon) }, [
            [.gravity, .nanites, .deflector],
            [.mines, .saw, .shock, .volt],
            [.blaster, .cryo, .magnet, .beltgun, .cannon, .grenadeLauncher],
            [.arc, .missiles],
            [.drones, .flamer, .rail],
        ])
        XCTAssertTrue(parts.allSatisfy { $0.ranks.map(\.rank) == [1, 2] })
        XCTAssertEqual(parts.flatMap(\.branches).count, 20)
        XCTAssertEqual(parts.flatMap { $0.branches(includeArchived: true) }.count, 31)
    }

    func testBranchRoutesUseTypedGoalsAndKeepArchivedDraftPreviews() throws {
        let branches = ProgressionMap.parts.flatMap(\.branches)
        XCTAssertTrue(branches.allSatisfy { $0.ranks.map(\.rank) == [3, 4, 5] })
        XCTAssertEqual(Set(branches.compactMap(\.goal)), Set(BuildGoal.catalog.filter {
            if case .part = $0 { return true }
            return false
        }))
        let stabilizer = try XCTUnwrap(ProgressionMap.branch(.core, .e))
        let lockedGoal = try XCTUnwrap(stabilizer.goal)
        XCTAssertFalse(lockedGoal.isAvailable(achievements: []))
        XCTAssertTrue(lockedGoal.isAvailable(achievements: ["spillwaySluice"]))
        XCTAssertEqual(stabilizer.preview(), .branch(.core, .e, rank: 3))
        XCTAssertEqual(stabilizer.preview(rank: 5), .branch(.core, .e, rank: 5))
        XCTAssertNil(stabilizer.preview(rank: 2))
        let archived = try XCTUnwrap(ProgressionMap.branch(.legs, .d))
        XCTAssertNil(archived.goal)
        XCTAssertEqual(archived.node.preview, .branch(.legs, .d, rank: 3))
        XCTAssertNil(DevelopmentNode.branch(.arms, .j).preview)
        XCTAssertEqual(DevelopmentNode.part(.head).preview, .module(.head, rank: 0))
    }

    func testRecipesCoverAllEvolutionsAndSeparateCampaignCatalystAlternatives() throws {
        let weapons = ProgressionMap.weapons
        let recipes = try weapons.map { try XCTUnwrap($0.recipe()) }
        XCTAssertEqual(recipes.flatMap(\.evolutions).count, 35)
        XCTAssertEqual(Set(recipes.flatMap(\.evolutions)), Set(EvolutionID.allCases))
        XCTAssertTrue(recipes.allSatisfy { $0.weaponLevel == 12 && $0.catalystRank == 3 })
        XCTAssertEqual(ProgressionMap.weapon(.cryo).recipe()?.catalysts, [.arms, .back])
        XCTAssertEqual(ProgressionMap.weapon(.volt).recipe()?.catalysts, [.legs, .head])
        XCTAssertEqual(ProgressionMap.weapon(.grenadeLauncher).recipe()?.catalysts, [.arms, .legs])
        XCTAssertNil(ProgressionMap.weapon(.grenadeLauncher).recipe(campaign: false))
        XCTAssertNil(ProgressionMap.weapon(.deflector).recipe(campaign: false))

        let gun = ProgressionMap.weapon(.cryo)
        let operation = try XCTUnwrap(gun.recipe(campaign: false))
        XCTAssertEqual(operation.weaponLevel, 8)
        XCTAssertEqual(operation.catalysts, [.arms])
        XCTAssertEqual(operation.evolutions, [.zero])
        XCTAssertEqual(operation.preview(.zero), .evolution(.zero, level: 8))
        XCTAssertNil(operation.preview(.cryofork))
        XCTAssertEqual(gun.recipe()?.preview(.cryofork), .evolution(.cryofork))
        XCTAssertEqual(gun.levels().map(\.level), Array(2...12))
        XCTAssertEqual(gun.levels(campaign: false).map(\.level), Array(2...8))
        for weapon in weapons {
            for evolution in weapon.weapon.evolutions {
                let node = DevelopmentNode.evolution(evolution)
                XCTAssertEqual(node.part, weapon.part)
                XCTAssertEqual(node.buildGoal, weapon.goal)
                XCTAssertEqual(node.preview, .evolution(evolution, level: 12))
            }
        }
    }

    func testFamiliesPreserveTheCommonAssaultOriginAndTwoLaterPaths() {
        let forms = ProgressionMap.forms
        XCTAssertEqual(forms.map(\.threshold), [0, 4, 9, 15, 22])
        XCTAssertEqual(ProgressionMap.maximumTotalRanks, 25)
        let active = ProgressionMap.families()
        XCTAssertEqual(active.map(\.family), [.carousel, .fort, .trapper, .lighthouse, .lancet, .interceptor])
        let all = ProgressionMap.families(includeArchived: true)
        XCTAssertEqual(all.map(\.family), ChassisFamily.allCases)
        for family in all {
            XCTAssertEqual(family.requirements.map(\.rank), [3, 3])
            XCTAssertEqual(family.requirementNodes.count, 2)
            XCTAssertEqual(family.paths(for: .combatUnit), [])
            XCTAssertEqual(family.paths(for: .assault), [.a])
            XCTAssertEqual(family.paths(for: .colossus), [.a, .b])
            XCTAssertEqual(family.paths(for: .omega), [.a, .b])
            XCTAssertEqual(family.definition.modelDescription(for: .assault, path: .a),
                           family.definition.modelDescription(for: .assault, path: .b))
            XCTAssertNotEqual(family.definition.modelDescription(for: .colossus, path: .a),
                              family.definition.modelDescription(for: .colossus, path: .b))
            XCTAssertNil(family.preview(form: .assault, path: .b))
        }
        let lighthouse = ProgressionMap.family(.lighthouse)
        XCTAssertEqual(lighthouse.requirementNodes, [.branch(.core, .c), .branch(.head, .b)])
        XCTAssertEqual(lighthouse.preview(form: .omega, path: .b), .form(.omega, family: .lighthouse, path: .b))
    }

    func testEditionGatesAndExistingWeaponAndTechniqueLinksUseTheSameNodes() throws {
        let blaster = ProgressionMap.weapon(.blaster)
        let weaponEditions = try XCTUnwrap(blaster.editionTrack)
        XCTAssertEqual(weaponEditions.group, "blaster")
        XCTAssertEqual(weaponEditions.minimumRank, 4)
        XCTAssertFalse(weaponEditions.isEligible(at: 3))
        XCTAssertTrue(weaponEditions.isEligible(at: 4))
        XCTAssertEqual(weaponEditions.editions, blaster.definition.variants)
        XCTAssertEqual(blaster.links, [.support])
        XCTAssertEqual(Set(ProgressionMap.weapons.flatMap(\.links)), Set(WeaponLink.allCases))

        let bastion = try XCTUnwrap(ProgressionMap.branch(.core, .a))
        let moduleEditions = try XCTUnwrap(bastion.editionTrack)
        XCTAssertEqual(moduleEditions.group, "bastion")
        XCTAssertEqual(moduleEditions.minimumRank, 3)
        XCTAssertFalse(moduleEditions.isEligible(at: 2))
        XCTAssertTrue(moduleEditions.isEligible(at: 3))
        XCTAssertEqual(moduleEditions.editions, bastion.definition.variants)

        XCTAssertEqual(ProgressionMap.techniques.map(\.technique), WeaponTechnique.allCases)
        XCTAssertEqual(ProgressionMap.weapon(.volt).techniques.first?.module, .branch(.back, .g))
        XCTAssertEqual(ProgressionMap.branch(.legs, .f)?.techniques.first?.weapon, .grenadeLauncher)
        let capture = try XCTUnwrap(ProgressionMap.weapon(.cryo).techniques.first)
        XCTAssertEqual(capture.module, .branch(.head, .e))
        XCTAssertEqual(capture.auxiliaryModule, .branch(.back, .j))
        XCTAssertEqual(ProgressionMap.branch(.back, .j)?.techniques, [capture])
    }
}
