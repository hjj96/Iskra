import Foundation
import XCTest
@testable import IskraCore

final class FamilyGoalTests: XCTestCase {
    private let fort = BuildGoal.family(.fort)

    func testSelectableFamiliesHaveStableIDsAndNativePreviewsOnAllSixRobots() throws {
        XCTAssertEqual(BuildGoal.families, ProgressionMap.families().map(\.id))
        XCTAssertNil(BuildGoal(id: "family:unknown"))
        for family in ChassisFamily.allCases where !BuildGoal.families.contains(family) {
            XCTAssertNil(BuildGoal(id: "family:\(family.rawValue)"))
            XCTAssertFalse(BuildGoal.family(family).isAvailable(achievements: []))
            XCTAssertNil(DevelopmentNode.family(family).buildGoal)
        }
        for family in BuildGoal.families {
            let goal = BuildGoal.family(family)
            XCTAssertTrue(BuildGoal.catalog.contains(goal))
            XCTAssertEqual(DevelopmentNode.family(family).buildGoal, goal)
            XCTAssertEqual(try JSONDecoder().decode(BuildGoal.self, from: JSONEncoder().encode(goal)), goal)
            let unlocks = Set(family.definition.requirements.compactMap {
                $0.part.chassisDefinition.branch($0.branch)?.unlock?.achievement
            })
            if !unlocks.isEmpty { XCTAssertFalse(goal.isAvailable(achievements: [])) }
            for robot in RobotID.allCases {
                let base = ChassisBuild(robot: robot)
                let route = FamilyGoalRoute(family: family, chassis: base, achievements: unlocks)
                let model = try XCTUnwrap(route.preview(on: base))
                XCTAssertEqual(model.totalRanks, ChassisForm.assault.threshold)
                XCTAssertEqual(model.resolvedFormAppearance.family, family)
                XCTAssertTrue(model.eligibleFamilies().contains(family))
                XCTAssertEqual(base, ChassisBuild(robot: robot))
                XCTAssertEqual(route.steps.count, 2)
                XCTAssertTrue(route.steps.allSatisfy { model[$0.id].branch == $0.requirement.branch })
                XCTAssertEqual(model.modules.filter { $0.branch != nil }.count, 2)
            }
        }
    }

    func testFortOffersBothPartsThenOnlyCorrectBranchesThenRemainingRanks() throws {
        var chassis = ChassisBuild()
        let director = BuildGoalDirector()
        func progress(banished: Set<String> = []) -> BuildGoalProgress {
            director.progress(for: fort, loadout: .init(), chassis: chassis, achievements: [],
                              banished: banished, showingChoices: true)
        }
        XCTAssertEqual(progress().familyRoute?.remainingRanks, 9)
        XCTAssertTrue(progress().matches(.init(kind: .module(.core), level: 1)))
        XCTAssertTrue(progress().matches(.init(kind: .module(.legs), level: 1)))
        XCTAssertFalse(progress().matches(.init(kind: .module(.head), level: 1)))
        XCTAssertEqual(progress(banished: ["module/core"]).status, .unavailable)
        chassis.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 2)))
        XCTAssertTrue(progress().matches(.init(kind: .branch(.legs, .a), level: 3)))
        XCTAssertFalse(progress().matches(.init(kind: .branch(.legs, .c), level: 3)))
        XCTAssertTrue(chassis.rankUp(.legs, branch: .a))
        XCTAssertFalse(progress().matches(.init(kind: .module(.legs), level: 4)))
        XCTAssertEqual(progress().familyRoute?.next?.id, .core)
        chassis.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 3, branch: .a)))
        XCTAssertEqual(progress().status, .active)
        XCTAssertEqual(progress().familyRoute?.remainingRanks, 3)
        XCTAssertTrue(progress().matches(.init(kind: .module(.head), level: 1)))
        XCTAssertFalse(progress().matches(.init(kind: .branch(.arms, .a), level: 3)))
        XCTAssertEqual(progress(banished: Set(ChassisPart.allCases.map { "module/\($0.rawValue)" })).status, .unavailable)
        chassis.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .a)))
        XCTAssertEqual(progress().status, .complete)
        XCTAssertEqual(progress().familyRoute?.remainingRanks, 0)
        XCTAssertTrue(progress().familyRoute?.isEquipped == true)
        XCTAssertFalse(progress().matches(.init(kind: .module(.core), level: 4)))
    }

    func testGuidanceTracksOfferedPartAndSelectedBranchInMapAndCombat() throws {
        let quick = Battle(robot: .goliath, seed: 7, configuration: .init(quickSortie: true),
                           armoryEnabled: true, startingBuildGoal: fort)
        XCTAssertTrue(RunBlueprint(snapshot: quick.snapshot).canEquipFamily)
        quick.drop(.experience, at: .zero, value: 40)
        quick.step(seconds: 1.0 / 60, movement: .zero)
        let first = try XCTUnwrap(quick.snapshot.buildGoal?.familyRoute)
        XCTAssertEqual(first.next?.id, .legs)
        XCTAssertTrue(quick.snapshot.armoryChoices.contains { $0.kind == .module(.legs) })
        XCTAssertFalse(quick.snapshot.armoryChoices.contains { $0.kind == .module(.core) })
        let map = RunBlueprint(snapshot: quick.snapshot)
        XCTAssertFalse(map.canEquipFamily)
        let row = try XCTUnwrap(map.families.first { $0.id == .fort })
        XCTAssertEqual(row.goalProgress.familyRoute?.next?.id, .legs)
        XCTAssertTrue(row.nextStep.contains(try XCTUnwrap(first.next?.name)))

        var chassis = ChassisBuild()
        for part in [ChassisPart.legs, .core] {
            chassis.fit(try XCTUnwrap(ChassisModule(part: part, rank: 2)))
        }
        let battle = Battle(seed: 6, startingChassis: chassis, startingBuildGoal: fort)
        battle.drop(.experience, at: .zero, value: 40)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let core = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .module(.core) })
        battle.choose(core)
        XCTAssertEqual(battle.snapshot.choosingChassisPart, .core)
        XCTAssertEqual(battle.snapshot.buildGoal?.familyRoute?.next?.id, .core)
        let branch = try XCTUnwrap(battle.snapshot.armoryChoices.first { battle.snapshot.buildGoal?.matches($0) == true })
        XCTAssertEqual(branch.kind, .branch(.core, .a))
        battle.choose(branch)
        XCTAssertNotNil(battle.snapshot.chassisAssembly)
        XCTAssertFalse(RunBlueprint(snapshot: battle.snapshot).canEquipFamily)
    }

    func testIncompatibleBuildIsExplainedWithoutReplacingOtherPartsOrTheGoal() throws {
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .c)))
        chassis.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 5, branch: .b)))
        chassis.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 2)))
        let battle = Battle(seed: 14, startingChassis: chassis, startingBuildGoal: .weapon(.blaster))
        let current = try XCTUnwrap(battle.snapshot.chassis)
        let attempt = try XCTUnwrap(battle.buildGoalProgress(for: fort))
        XCTAssertEqual(attempt.status, .unavailable)
        XCTAssertNotNil(attempt.reason)
        XCTAssertNil(attempt.familyRoute?.preview(on: current))
        XCTAssertFalse(battle.setBuildGoal(fort))
        XCTAssertEqual(battle.snapshot.buildGoal?.goal, .weapon(.blaster))
        XCTAssertEqual(battle.snapshot.chassis, current)
    }

    func testChangingAndClearingGoalsPreservesTheCurrentChoiceAndSurvivesRestore() throws {
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 7,
                                            configuration: .init(quickSortie: true), startingBuildGoal: fort)
        let battle = setup.makeBattle(runID: UUID())
        for _ in 0..<90 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        let current = battle.snapshot
        let map = RunBlueprint(snapshot: current)
        let card = try XCTUnwrap(map.families.first(where: { $0.id == .fort }))
        XCTAssertEqual(map.goal, card.goalProgress)
        XCTAssertEqual(map.goal?.goal, fort)
        XCTAssertTrue(battle.setBuildGoal(.weapon(.blaster)))
        XCTAssertTrue(battle.setBuildGoal(nil))
        XCTAssertNil(battle.snapshot.buildGoal)
        XCTAssertTrue(battle.setBuildGoal(.family(.lancet)))
        XCTAssertEqual(battle.snapshot.armoryChoices, current.armoryChoices)
        XCTAssertEqual(battle.snapshot.chassis, current.chassis)
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        let restored = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(checkpoint)).restore()
        XCTAssertEqual(restored.snapshot.buildGoal, battle.snapshot.buildGoal)
        XCTAssertEqual(restored.snapshot.buildGoal?.goal, .family(.lancet))
        XCTAssertEqual(restored.snapshot.chassis, current.chassis)
    }

    func testPreviewPreservesExistingPartsAndDriveAndDoesNotForceSelection() throws {
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part: .arms, rank: 5, branch: .a, variant: "wide-bore")))
        chassis.snakeDrive = .back
        chassis.setFormAppearance(.base)
        let route = FamilyGoalRoute(family: .fort, chassis: chassis, achievements: [])
        let preview = try XCTUnwrap(route.preview(on: chassis))
        XCTAssertEqual(preview[.arms], chassis[.arms])
        XCTAssertEqual(preview.snakeDrive, .back)
        XCTAssertEqual(preview.resolvedFormAppearance.family, .fort)
        XCTAssertNil(chassis.resolvedFormAppearance.family)
        XCTAssertNil(chassis[.legs].branch)
        XCTAssertEqual(chassis.totalRanks, 5)
    }
}
