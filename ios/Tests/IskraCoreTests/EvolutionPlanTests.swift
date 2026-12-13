import XCTest
@testable import IskraCore

final class EvolutionPlanTests: XCTestCase {
    func testPlanCanBeChangedBeforeTheWeaponMeetsItsRecipe() {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, level: 1))
        let battle = Battle(seed: 41, startingLoadout: loadout, startingBuildGoal: .weapon(.beltgun))
        XCTAssertTrue(battle.snapshot.evolutionPlans.isEmpty)
        XCTAssertTrue(battle.setEvolutionPlan(.needleline))
        XCTAssertEqual(battle.snapshot.evolutionPlans, [.blaster: .needleline])
        XCTAssertTrue(battle.setEvolutionPlan(.annihilator))
        XCTAssertEqual(battle.snapshot.evolutionPlans, [.blaster: .annihilator])
        XCTAssertEqual(battle.snapshot.loadout, loadout)
        XCTAssertEqual(battle.snapshot.goldTrophies, 0)
        XCTAssertEqual(battle.snapshot.buildGoal?.goal, .weapon(.beltgun))
    }

    func testBankedTrophyUsesThePlanAsFirstPathAndKeepsTheAlternative() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, level: 12))
        let battle = Battle(seed: 42, startingLoadout: loadout, startingChassis: ChassisBuild())
        XCTAssertTrue(battle.setEvolutionPlan(.needleline))
        battle.drop(.trophy, at: .zero, value: 1)
        advance(battle)
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)
        XCTAssertEqual(battle.snapshot.evolutionPlans, [.blaster: .needleline])

        battle.applyChassis(try readyArms())
        advance(battle)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertEqual(battle.snapshot.armoryChoices.map(\.kind), [.evolve(.blaster, .needleline), .evolve(.blaster, .annihilator)])
        XCTAssertFalse(battle.setEvolutionPlan(.annihilator))
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)

        let override = try XCTUnwrap(battle.snapshot.armoryChoices.last)
        battle.choose(override)
        XCTAssertEqual(battle.snapshot.loadout?[.blaster]?.evolution, .annihilator)
        XCTAssertEqual(battle.snapshot.goldTrophies, 0)
        XCTAssertTrue(battle.snapshot.evolutionPlans.isEmpty)
        XCTAssertFalse(battle.setEvolutionPlan(.needleline))
    }

    func testBuildGoalKeepsWeaponPriorityAndOnlyInstalledPlanClears() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, in: .armR, level: 12))
        XCTAssertTrue(loadout.equip(.beltgun, in: .armL, level: 12))
        let battle = Battle(seed: 43, startingLoadout: loadout, startingChassis: try readyArms(), startingBuildGoal: .weapon(.beltgun))
        XCTAssertTrue(battle.setEvolutionPlan(.needleline))
        XCTAssertTrue(battle.setEvolutionPlan(.crossbelt))
        battle.drop(.trophy, at: .zero, value: 2)
        advance(battle)
        XCTAssertEqual(battle.snapshot.armoryChoices.map(\.kind), [
            .evolve(.beltgun, .crossbelt), .evolve(.beltgun, .burstBelt),
            .evolve(.blaster, .needleline), .evolve(.blaster, .annihilator)
        ])
        battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first))
        XCTAssertEqual(battle.snapshot.evolutionPlans, [.blaster: .needleline])
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)
        XCTAssertEqual(battle.snapshot.armoryChoices.first?.kind, .evolve(.blaster, .needleline))
    }

    func testPlanRejectsUnfittedWeaponsAndNonCampaignContexts() {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, level: 1))
        let live = Battle(seed: 44, startingLoadout: loadout)
        XCTAssertFalse(live.setEvolutionPlan(.crossbelt))
        XCTAssertTrue(live.snapshot.evolutionPlans.isEmpty)
        let sandbox = Battle(seed: 44, startingLoadout: loadout, sandbox: true)
        XCTAssertFalse(sandbox.setEvolutionPlan(.needleline))
        let operation = Battle(seed: 44, startingLoadout: loadout, startingOperation: .beacon)
        XCTAssertFalse(operation.setEvolutionPlan(.needleline))
        live.withdraw()
        XCTAssertFalse(live.setEvolutionPlan(.needleline))
    }

    private func readyArms() throws -> ChassisBuild {
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a))
        return try XCTUnwrap(ChassisBuild(modules: [arms]))
    }

    private func advance(_ battle: Battle) {
        battle.step(seconds: 1.0 / 60, movement: .zero)
    }
}
