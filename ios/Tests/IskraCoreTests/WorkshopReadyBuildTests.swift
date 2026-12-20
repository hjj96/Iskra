import Foundation
import XCTest
@testable import IskraCore

final class WorkshopReadyBuildTests: XCTestCase {
    func testFrameStudiesRoundTripWithIndependentPartFinishesAndPracticeState() throws {
        let frames = WorkshopShowcase.frames
        let all = frames + WorkshopShowcase.kits
        XCTAssertEqual(frames.map(\.id), [nil, .a, .b, .c, .d, .e].map(WorkshopShowcase.ID.frame))
        XCTAssertEqual(Set(all.map(\.id.key)).count, 12)
        XCTAssertEqual(Set(all.map(\.blueprint.id)).count, 12)
        XCTAssertEqual(Set(frames.map(\.blueprint.robot)), Set(RobotID.allCases))
        for frame in frames + WorkshopShowcase.loadedFrames {
            let study = frame.blueprint
            let json = try JSONEncoder().encode(study)
            let restored = try JSONDecoder().decode(WorkshopBlueprint.self, from: json)
            XCTAssertEqual(restored, study)
            XCTAssertEqual(frame.id, .frame(study.chassis[.core].branch))
            XCTAssertEqual(study.chassis[.core].rank, frame.id == .frame(nil) ? 0 : 5)
            XCTAssertEqual(study.chassis, study.chassis.forWorkshop())
            for module in study.chassis.modules {
                let tank = frame.id == .frame(.a) && module.part == .legs
                XCTAssertEqual(module.finish, tank ? .tank : nil)
            }
            let run = Battle(map: frame.map, robot: study.robot, seed: 126, startingLoadout: study.loadout,
                             sandbox: true, startingChassis: study.chassis)
            XCTAssertTrue(run.snapshot.isPractice)
            XCTAssertEqual(run.snapshot.chassis, study.chassis)
            XCTAssertEqual(run.snapshot.loadout, study.loadout)
            // A twin volley can clear the first wave before the last sample.
            var encountered = false
            for _ in 0..<90 {
                run.step(seconds: 1.0 / 60, movement: .zero)
                if !run.snapshot.enemies.isEmpty { encountered = true }
            }
            XCTAssertTrue(encountered, frame.id.key)
            XCTAssertGreaterThan(run.snapshot.hud.kills + run.snapshot.enemies.count, 0, frame.id.key)
            run.withdraw()
            var progress = PilotProgress()
            XCTAssertFalse(progress.record(try XCTUnwrap(run.snapshot.result), runID: UUID()))
        }
    }

    func testFullFrameRackPreservesBodiesAndMapsWithSixIndependentMounts() {
        let full = WorkshopShowcase.loadedFrames
        let examples = WorkshopShowcase.frames + full + WorkshopShowcase.kits
        XCTAssertEqual(full.count, 6)
        XCTAssertEqual(Set(examples.map(\.portraitKey)).count, 18)
        XCTAssertEqual(Set(examples.map(\.blueprint.id)).count, 18)
        let expected: [MountSlot: WeaponID] = [
            .armL: .flamer, .armR: .flamer, .shL: .missiles, .shR: .missiles, .chest: .nanites, .back: .mines
        ]
        for (original, armed) in zip(WorkshopShowcase.frames, full) {
            XCTAssertEqual(original.id, armed.id)
            XCTAssertEqual(original.map, armed.map)
            XCTAssertEqual(original.blueprint.chassis, armed.blueprint.chassis)
            XCTAssertEqual(original.blueprint.robot, armed.blueprint.robot)
            XCTAssertLessThan(original.blueprint.loadout.weapons.count, 6)
            let weapons = armed.blueprint.loadout.weapons
            XCTAssertEqual(weapons.count, 6)
            XCTAssertEqual(Set(weapons.map(\.slot)), Set(MountSlot.allCases))
            for equipped in weapons {
                XCTAssertEqual(equipped.level, 8)
                XCTAssertEqual(expected[equipped.slot], equipped.weapon)
            }
        }
    }

    func testFrameExamplesEquipBothBlastersAndKeepPushersFree() throws {
        let frames = WorkshopShowcase.frames
        let rail = try XCTUnwrap(frames.first { $0.id == .frame(.c) }?.blueprint)
        XCTAssertTrue(rail.chassis.hasBranch(.arms, .c))
        XCTAssertEqual(rail.loadout[.armL]?.weapon, .blaster)
        XCTAssertEqual(rail.loadout[.armR]?.weapon, .blaster)
        let ballast = try XCTUnwrap(frames.first { $0.id == .frame(.d) }?.blueprint)
        XCTAssertTrue(ballast.chassis.hasBranch(.arms, .e))
        XCTAssertEqual(ballast.loadout[.back]?.weapon, .shock)
        XCTAssertNil(ballast.loadout[.armL])
        XCTAssertNil(ballast.loadout[.armR])
        var copy = ballast.loadout
        XCTAssertTrue(copy.equip(.flamer, in: .armL, level: 2))
        XCTAssertTrue(copy.equip(.flamer, in: .armR, level: 2))
        XCTAssertEqual(copy.weapons.count, 3)
        XCTAssertEqual(WorkshopShowcase.frames.first { $0.id == .frame(.d) }?.blueprint.loadout.weapons.count, 1)
    }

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
            (.legs, .f, .armR, .volt, .neon),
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
