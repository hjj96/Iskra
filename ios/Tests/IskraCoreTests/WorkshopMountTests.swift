import Foundation
import XCTest
@testable import IskraCore

final class WorkshopMountTests: XCTestCase {
    func testOneFullLoadoutSurvivesEveryRobotAndShoulderSwap() throws {
        var rig = RobotLoadout()
        for (slot, weapon) in [(MountSlot.shR, WeaponID.missiles), (.shL, .drones),
                               (.armL, .blaster), (.armR, .trigon), (.chest, .shock), (.back, .nanites)] {
            XCTAssertTrue(rig.equip(weapon, in: slot, level: 8))
        }
        XCTAssertEqual(rig.weapons.count, MountSlot.allCases.count)
        for robot in RobotID.allCases {
            let chassis = ChassisBuild(robot: robot)
            let build = try XCTUnwrap(WorkshopBlueprint(name: "Проверка", robot: robot, loadout: rig, chassis: chassis))
            let saved = try JSONDecoder().decode(WorkshopBlueprint.self, from: JSONEncoder().encode(build))
            XCTAssertEqual(saved, build)
            let moved = try XCTUnwrap(saved.loadout[.shR]?.remounted(in: .shL))
            let fit = saved.loadout.workshopFit(moved)
            XCTAssertNil(fit.displaced)
            XCTAssertEqual(fit.loadout[.shL]?.weapon, .missiles)
            XCTAssertEqual(fit.loadout[.shR]?.weapon, .drones)
            for slot in [MountSlot.armL, .armR, .chest, .back] {
                XCTAssertEqual(fit.loadout[slot], rig[slot])
            }
        }
    }

    func testEveryLegalMountFitsEveryReadyBuildWithoutChangingTheSource() throws {
        for build in WorkshopReadyBuild.catalog {
            let original = build.blueprint
            var fits = 0
            for weapon in WeaponID.allCases {
                let first = try XCTUnwrap(weapon.preferredSlots.first)
                let donor = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: first, level: 12,
                                                         evolution: weapon.evolutions.last, variant: weapon.variants.last?.id))
                for slot in MountSlot.allCases {
                    if !weapon.canMount(in: slot) {
                        XCTAssertNil(donor.remounted(in: slot))
                        continue
                    }
                    let mount = try XCTUnwrap(donor.remounted(in: slot))
                    let fit = original.loadout.workshopFit(mount)
                    XCTAssertEqual(fit.loadout[slot], mount)
                    XCTAssertEqual(mount.remounted(in: first), donor)
                    XCTAssertEqual(RobotLoadout(weapons: fit.loadout.weapons), fit.loadout)
                    for other in original.loadout.weapons where other.weapon != weapon && other.slot != slot {
                        XCTAssertEqual(fit.loadout[other.slot], other)
                    }
                    fits += 1
                }
            }
            XCTAssertEqual(fits, 41)
            XCTAssertEqual(build.blueprint, original)
        }
    }

    func testSavedModuleCanChangeShouldersAndRobotsKeepingEditionAndEvolution() throws {
        let rocket = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .rocket }?.blueprint)
        let tank = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .tank }?.blueprint)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 12,
                                                evolution: .skyguard, variant: "second"))
        let saved = try XCTUnwrap(WorkshopBlueprint(name: "Рой", robot: rocket.robot,
            loadout: rocket.loadout.workshopFit(mount).loadout, chassis: rocket.chassis))
        let donor = try JSONDecoder().decode(WorkshopBlueprint.self, from: JSONEncoder().encode(saved))
        let moved = try XCTUnwrap(donor.loadout[.shR]?.remounted(in: .shL))
        let fit = tank.loadout.workshopFit(moved)
        XCTAssertNil(fit.displaced)
        XCTAssertEqual(fit.loadout[.shL]?.level, 12)
        XCTAssertEqual(fit.loadout[.shL]?.variantDefinition?.rarity, .legendary)
        XCTAssertEqual(fit.loadout[.shL]?.evolution, .skyguard)
        XCTAssertEqual(donor.loadout[.shR], mount)
        XCTAssertNil(tank.loadout[.shL])
        let practice = Battle(map: .rust, robot: tank.robot, seed: 126, startingLoadout: fit.loadout,
                              sandbox: true, startingChassis: tank.chassis)
        XCTAssertEqual(practice.snapshot.loadout, fit.loadout)
        XCTAssertEqual(practice.snapshot.chassis, tank.chassis)
    }

    func testWorkshopSwapsBothModulesAndAppliesIncomingProgression() throws {
        let source = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .rocket }?.blueprint.loadout)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shL, level: 12, variant: "fan"))
        let fit = source.workshopFit(mount)
        XCTAssertNil(fit.displaced)
        XCTAssertEqual(fit.loadout[.shL], mount)
        XCTAssertEqual(fit.loadout[.shR], source[.shL]?.remounted(in: .shR))
        XCTAssertEqual(fit.loadout.weapons.count, source.weapons.count)
        XCTAssertEqual(fit.loadout.workshopFit(mount).loadout, fit.loadout)
    }

    func testWorkshopReportsDisplacementWhenReverseSwapCannotFit() throws {
        var source = RobotLoadout()
        XCTAssertTrue(source.equip(.grenadeLauncher, in: .armL, level: 8))
        XCTAssertTrue(source.equip(.missiles, in: .shR, level: 7))
        let destination = try XCTUnwrap(source[.armL]?.remounted(in: .shR))
        XCTAssertFalse(source.move(.grenadeLauncher, to: .shR))
        let fit = source.workshopFit(destination)
        XCTAssertEqual(fit.displaced, source[.shR])
        XCTAssertEqual(fit.loadout.weapons, [destination])
        XCTAssertEqual(source.weapons.count, 2)
        let replacement = try XCTUnwrap(EquippedWeapon(weapon: .drones, slot: .shR))
        XCTAssertEqual(source.workshopFit(replacement).displaced, source[.shR])
    }
}
