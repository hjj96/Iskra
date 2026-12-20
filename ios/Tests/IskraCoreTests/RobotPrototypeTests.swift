import XCTest
@testable import IskraCore

final class RobotPrototypeTests: XCTestCase {
    func testHangarPreviewsShowOnlyGuaranteedWeapons() {
        for robot in RobotID.allCases {
            let model = robot.prototype
            if robot == .omega {
                XCTAssertTrue(model.hangarLoadout.weapons.isEmpty)
                XCTAssertEqual(model.startingLoadout(roll: 0.57).weapons.count, 1)
            } else {
                XCTAssertEqual(model.hangarLoadout, model.startingLoadout())
            }
        }
    }

    func testStartersUseOriginalPreferredMounts() {
        let expected: [(RobotID, WeaponID, MountSlot)] = [
            (.iskra, .blaster, .armR), (.razryad, .arc, .shR), (.goliath, .shock, .chest),
            (.osa, .drones, .shL), (.pepel, .flamer, .armL),
        ]
        for (robot, weapon, slot) in expected {
            let prototype = robot.prototype
            XCTAssertEqual(prototype.id, robot)
            XCTAssertEqual(prototype.starter, .fixed(weapon))
            XCTAssertEqual(prototype.startingLoadout(roll: 0.9).weapons, [EquippedWeapon(weapon: weapon, slot: slot)!])
        }
    }

    func testOmegaSamplesOnlyDamageDealingFamiliesInSourceOrder() throws {
        let prototype = RobotID.omega.prototype
        let options = prototype.starter.options
        XCTAssertEqual(options.count, 17)
        XCTAssertFalse(options.contains(.deflector))
        XCTAssertTrue(options.contains(.grenadeLauncher))
        XCTAssertEqual(prototype.starter.weapon(roll: 0), .blaster)
        XCTAssertEqual(prototype.starter.weapon(roll: 1), .grenadeLauncher)
        for (index, family) in options.enumerated() {
            let roll = (Double(index) + 0.5) / Double(options.count)
            let fitted = try XCTUnwrap(prototype.startingLoadout(roll: roll).weapons.first)
            XCTAssertEqual(fitted.weapon, family)
            XCTAssertEqual(fitted.slot, family.preferredSlots.first)
        }
    }

    func testBaselineIncludesDistinctInnateModifiersStartingModulesAndForm() {
        let arc = RobotID.razryad.prototype.baseline()
        XCTAssertEqual(arc.maxHealth, 80)
        XCTAssertEqual(arc.cooldownMultiplier, 0.82, accuracy: 1e-8)
        XCTAssertEqual(arc.weaponDamageMultiplier(for: .arc), 1.15, accuracy: 1e-8)
        XCTAssertEqual(arc.weaponDamageMultiplier(for: .blaster), 1, accuracy: 1e-8)

        let heavy = RobotID.goliath.prototype.baseline()
        XCTAssertEqual(heavy.maxHealth, 170)
        XCTAssertEqual(heavy.armor, 3)
        XCTAssertEqual(heavy.moveSpeed, 132, accuracy: 1e-8)

        let fire = RobotID.pepel.prototype.baseline()
        XCTAssertEqual(fire.damageMultiplier, 1.10, accuracy: 1e-8)
        XCTAssertEqual(fire.areaMultiplier, 1.15, accuracy: 1e-8)
        XCTAssertEqual(fire.burnMultiplier, 1.50, accuracy: 1e-8)

        let omega = RobotID.omega.prototype.baseline()
        XCTAssertEqual(omega.maxHealth, 130)
        XCTAssertEqual(omega.damageMultiplier, 1.25, accuracy: 1e-8)
        XCTAssertEqual(omega.moveSpeed, 165, accuracy: 1e-8)
        XCTAssertEqual(omega.pickupRadius, 71.5, accuracy: 1e-8)
        XCTAssertEqual(omega.cooldownMultiplier, 0.92, accuracy: 1e-8)
        XCTAssertEqual(omega.experienceMultiplier, 1.10, accuracy: 1e-8)
        XCTAssertEqual(RobotID.omega.prototype.startingChassis.form, .combatUnit)
    }

    func testUnlocksUseV34Achievements() {
        let expected: [(RobotID, String, PrototypeUnlock.Condition)] = [
            (.razryad, "form3", .reachForm(.assault)), (.goliath, "survive10", .survive(seconds: 600)),
            (.osa, "boss1", .defeatBoss(.hammer)), (.pepel, "evolve1", .evolveWeapon),
            (.omega, "win", .defeatSwarmCore),
        ]
        XCTAssertTrue(RobotID.iskra.prototype.isUnlocked(achievements: []))
        for (robot, achievement, condition) in expected {
            XCTAssertEqual(robot.prototype.unlock?.achievementID, achievement)
            XCTAssertEqual(robot.prototype.unlock?.condition, condition)
            XCTAssertFalse(robot.prototype.isUnlocked(achievements: []))
            XCTAssertTrue(robot.prototype.isUnlocked(achievements: [achievement]))
        }
    }

    func testEveryOverdriveKeepsItsOwnSourceBehavior() throws {
        XCTAssertEqual(PrototypeOverdrive.activationPulse.radius, 170)
        XCTAssertEqual(PrototypeOverdrive.activationPulse.damage, 30)
        XCTAssertEqual(PrototypeOverdrive.weaponClockMultiplier, 2)
        XCTAssertEqual(RobotID.iskra.prototype.overdrive.duration, 10)
        XCTAssertEqual(RobotID.allCases.dropFirst().map { $0.prototype.overdrive.duration }, [8, 8, 8, 8, 8])

        guard case .storm(let storm) = RobotID.razryad.prototype.overdrive.effect,
              case .quake(let quake) = RobotID.goliath.prototype.overdrive.effect,
              case .swarm(let swarm) = RobotID.osa.prototype.overdrive.effect,
              case .firestorm(let fire) = RobotID.pepel.prototype.overdrive.effect,
              case .avatar(let avatar) = RobotID.omega.prototype.overdrive.effect else {
            return XCTFail("Incomplete prototype overdrive roster")
        }
        XCTAssertEqual(storm.interval, 0.25)
        XCTAssertEqual(storm.jumps, 2)
        XCTAssertEqual(storm.jumpRange, 120)
        XCTAssertEqual(quake.interval, 0.7)
        XCTAssertEqual(quake.radius, 150)
        XCTAssertEqual(quake.stunDuration, 0.5)
        XCTAssertEqual(swarm.count, 8)
        XCTAssertEqual(swarm.orbitRadius, 62)
        XCTAssertEqual(fire.interval, 0.11)
        XCTAssertEqual(fire.patchRadius, 24)
        XCTAssertEqual(fire.count, 3)
        XCTAssertEqual(avatar.enemyMovementMultiplier, 0.5)
        XCTAssertEqual(avatar.grenadeLeadMultiplier, 0.5)
        XCTAssertEqual(avatar.ringRadius, 210)
    }
}
