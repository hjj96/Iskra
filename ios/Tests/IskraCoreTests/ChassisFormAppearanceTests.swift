import Foundation
import XCTest
@testable import IskraCore

final class ChassisFormAppearanceTests: XCTestCase {
    func testWorkshopFamilyUsesDraftThresholdAndProfilesStayVisual() {
        var build = ChassisBuild().forWorkshop()
        XCTAssertTrue(build.selectWorkshopFamily(.mirror))
        XCTAssertEqual(build.totalRanks, 9)
        XCTAssertEqual(build.modules.map(\.rank), [2, 2, 2, 2, 1])
        XCTAssertTrue(build.eligibleFamilies(includeArchived: true).isEmpty)
        XCTAssertEqual(build.resolvedFormAppearance.family, .mirror)
        XCTAssertFalse(build.selectFormProfile(.b))

        XCTAssertTrue(build.setWorkshopForm(.colossus))
        let stats = build.stats
        let installed = build.modules
        XCTAssertTrue(build.selectFormProfile(.b))
        XCTAssertEqual(build.resolvedFormAppearance.profile, .b)
        XCTAssertEqual(build.stats, stats)
        XCTAssertEqual(build.modules, installed)

        XCTAssertTrue(build.setWorkshopForm(.assault))
        XCTAssertEqual(build.formAppearance.profile, .b)
        XCTAssertEqual(build.resolvedFormAppearance.profile, .a)
        XCTAssertTrue(build.setWorkshopForm(.colossus))
        XCTAssertEqual(build.resolvedFormAppearance.profile, .b)
    }

    func testFamilySelectionInLiveBattleUsesCurrentBranchesAndKeepsCombatState() throws {
        let parts: [(ChassisPart, ChassisBranchID)] = [(.core, .a), (.legs, .a), (.arms, .a), (.head, .c), (.back, .c)]
        let modules = try parts.map { try XCTUnwrap(ChassisModule(part: $0.0, rank: 3, branch: $0.1)) }
        let build = try XCTUnwrap(ChassisBuild(modules: modules))
        let battle = Battle(seed: 91, armoryEnabled: true, startingChassis: build)
        XCTAssertEqual(battle.snapshot.chassis?.resolvedFormAppearance.family, .fort)
        XCTAssertTrue(battle.selectChassisFormProfile(.b))
        XCTAssertFalse(battle.selectChassisFamily(.interceptor))

        battle.step(seconds: 0.1, movement: .zero, dash: true)
        let before = battle.snapshot
        XCTAssertTrue(battle.selectChassisFamily(.lancet))
        let after = battle.snapshot
        XCTAssertEqual(after.chassis?.resolvedFormAppearance, ChassisFormAppearance(family: .lancet))
        XCTAssertEqual(after.chassis?.modules, modules)
        XCTAssertEqual(after.chassis?.stats, build.stats)
        XCTAssertEqual(after.hud, before.hud)
        XCTAssertEqual(after.dashCharges, before.dashCharges)
        XCTAssertEqual(after.dashProgress, before.dashProgress)
        XCTAssertEqual(after.playerPosition, before.playerPosition)
        XCTAssertTrue(battle.selectChassisFormProfile(.b))
        XCTAssertEqual(battle.snapshot.chassis?.resolvedFormAppearance.profile, .b)
        battle.withdraw()
        XCTAssertFalse(battle.selectChassisFormProfile(.a))
    }

    func testNamedDraftRoundTripAndLegacyAppearanceDefaults() throws {
        var build = ChassisBuild(robot: .pepel).forWorkshop()
        XCTAssertTrue(build.selectWorkshopFamily(.carousel))
        XCTAssertTrue(build.setWorkshopForm(.omega))
        XCTAssertTrue(build.selectFormProfile(.b))
        let blueprint = try XCTUnwrap(WorkshopBlueprint(name: "Караул", robot: .pepel, loadout: .init(), chassis: build))
        var profile = PilotProgress()
        XCTAssertTrue(profile.saveBlueprint(.init(), chassis: build, robot: .pepel))
        XCTAssertTrue(profile.saveWorkshopBuild(blueprint))
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(restored.workshopChassis?.resolvedFormAppearance, ChassisFormAppearance(family: .carousel, profile: .b))
        XCTAssertEqual(restored.savedWorkshopBuilds.first, blueprint)

        let legacy = try JSONDecoder().decode(ChassisBuild.self, from: Data(#"{"modules":[]}"#.utf8))
        XCTAssertEqual(legacy.formAppearance, .automatic)
        XCTAssertEqual(legacy.forWorkshop().formAppearance, .base)
    }
}
