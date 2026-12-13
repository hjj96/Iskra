import Foundation
import XCTest
@testable import IskraCore

final class WorkshopReadyBuildTests: XCTestCase {
    func testReadyRobotsHaveDistinctEquipmentAndLaunchVerbatimIntoPractice() throws {
        let catalog = WorkshopReadyBuild.catalog
        XCTAssertEqual(catalog.map(\.id), [.tank, .rocket, .snake, .fire, .pulse, .speed])
        XCTAssertEqual(Set(catalog.map { $0.blueprint.id }).count, 6)
        let signatures: [(ChassisPart, ChassisBranchID, MountSlot, WeaponID, MapID)] = [
            (.core, .a, .armL, .cannon, .rust),
            (.legs, .e, .shR, .missiles, .orbit),
            (.legs, .g, .back, .nanites, .hive),
            (.core, .b, .armL, .flamer, .rust),
            (.core, .c, .chest, .shock, .cryo),
            (.legs, .f, .armR, .trigon, .neon),
        ]
        for (build, (part, branch, slot, weapon, map)) in zip(catalog, signatures) {
            let blueprint = build.blueprint
            XCTAssertEqual(build.map, map)
            XCTAssertTrue(blueprint.chassis.hasBranch(part, branch))
            XCTAssertTrue(blueprint.chassis.modules.allSatisfy { $0.finish == build.id })
            XCTAssertEqual(blueprint.loadout[slot]?.weapon, weapon)
            XCTAssertEqual(blueprint.loadout[slot]?.stage, 3)

            let battle = Battle(map: build.map, robot: blueprint.robot, seed: 126, startingLoadout: blueprint.loadout,
                                sandbox: true, startingChassis: blueprint.chassis)
            XCTAssertTrue(battle.snapshot.isPractice)
            XCTAssertEqual(battle.snapshot.loadout, blueprint.loadout)
            XCTAssertEqual(battle.snapshot.chassis, blueprint.chassis)
            for _ in 0..<45 { battle.step(seconds: 1.0 / 60, movement: .zero) }
            XCTAssertFalse(battle.snapshot.enemies.isEmpty)
            battle.withdraw()
            let result = try XCTUnwrap(battle.snapshot.result)
            XCTAssertEqual(result.map, map)
            XCTAssertEqual(result.robot, blueprint.robot)
            var profile = PilotProgress()
            let unchanged = profile
            XCTAssertFalse(profile.record(result, runID: UUID()))
            XCTAssertEqual(profile, unchanged)
        }
    }

    func testMixedPartsKeepTheirOwnFinishAndRoundTripIndependently() throws {
        let catalog = WorkshopReadyBuild.catalog
        let tank = try XCTUnwrap(catalog.first { $0.id == .tank }?.blueprint)
        let snake = try XCTUnwrap(catalog.first { $0.id == .snake }?.blueprint)
        let speed = try XCTUnwrap(catalog.first { $0.id == .speed }?.blueprint)
        var chassis = tank.chassis
        chassis.fit(snake.chassis[.legs])
        chassis.fit(speed.chassis[.back])
        let hybrid = try XCTUnwrap(WorkshopBlueprint(name: "Бастион с хвостом", robot: tank.robot,
                                                     loadout: tank.loadout, chassis: chassis))
        let data = try JSONEncoder().encode(hybrid)
        let saved = try JSONDecoder().decode(WorkshopBlueprint.self, from: data)

        XCTAssertEqual(saved.loadout, tank.loadout)
        XCTAssertEqual(saved.chassis[.head], tank.chassis[.head])
        XCTAssertEqual(saved.chassis[.core], tank.chassis[.core])
        XCTAssertEqual(saved.chassis[.arms], tank.chassis[.arms])
        XCTAssertEqual(saved.chassis[.legs], snake.chassis[.legs])
        XCTAssertEqual(saved.chassis[.back], speed.chassis[.back])
        XCTAssertEqual(saved.chassis[.back].rank, 0)
        XCTAssertEqual(tank.chassis[.legs].branch, .a)
    }

    func testBastionSnakeAlternateOpensTheSameFitInWorkshopAndBattle() throws {
        let tank = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .tank }?.blueprint)
        let snake = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .snake }?.blueprint)
        let alternate = WorkshopReadyBuild.bastionSnake
        let blueprint = alternate.blueprint

        XCTAssertNotEqual(blueprint.id, tank.id)
        XCTAssertEqual(blueprint.robot, tank.robot)
        XCTAssertEqual(blueprint.chassis.formAppearance, .base)
        for part in ChassisPart.allCases {
            XCTAssertEqual(blueprint.chassis[part], part == .legs ? snake.chassis[part] : tank.chassis[part])
        }
        XCTAssertEqual(blueprint.loadout.weapons.map(\.slot), [.armL, .armR, .shR, .back])
        XCTAssertEqual(blueprint.loadout.weapons.map(\.weapon), [.cannon, .beltgun, .missiles, .nanites])

        let battle = Battle(map: alternate.map, robot: blueprint.robot, seed: 126, startingLoadout: blueprint.loadout,
                            sandbox: true, startingChassis: blueprint.chassis)
        XCTAssertEqual(battle.snapshot.chassis, blueprint.chassis)
        XCTAssertEqual(battle.snapshot.loadout, blueprint.loadout)
        let code = try WorkshopBlueprintExchange.code(robot: blueprint.robot, loadout: blueprint.loadout, chassis: blueprint.chassis)
        let imported = try WorkshopBlueprintExchange.decode(code)
        XCTAssertEqual(imported.chassis, blueprint.chassis)
        for slot in MountSlot.allCases { XCTAssertEqual(imported.loadout[slot], blueprint.loadout[slot]) }
    }
}
