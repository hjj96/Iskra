import XCTest
@testable import IskraCore

final class PrototypeBattleIntegrationTests: XCTestCase {
    func testEveryPrototypeFightsWithItsStarterChassisAndSourceBaseline() throws {
        for robot in RobotID.allCases {
            let prototype = robot.prototype
            let battle = makeBattle(robot)
            let snapshot = battle.snapshot
            XCTAssertTrue(robot.data.isImplemented, robot.rawValue)
            XCTAssertEqual(snapshot.chassis, prototype.startingChassis, robot.rawValue)
            XCTAssertEqual(snapshot.hud.maxHealth, prototype.baseline().maxHealth, robot.rawValue)
            XCTAssertEqual(battle.weaponPower, prototype.baseline().damageMultiplier, accuracy: 1e-8, robot.rawValue)
            let starter = try XCTUnwrap(snapshot.loadout?.weapons.first, robot.rawValue)
            XCTAssertTrue(prototype.starter.options.contains(starter.weapon), robot.rawValue)
            XCTAssertEqual(starter.slot, starter.weapon.preferredSlots.first, robot.rawValue)
        }

        let first = makeBattle(.omega, seed: 912).snapshot.loadout
        let replay = makeBattle(.omega, seed: 912).snapshot.loadout
        XCTAssertEqual(first, replay)
        let starters = Set((0..<24).compactMap { makeBattle(.omega, seed: UInt64($0)).snapshot.loadout?.weapons.first?.weapon })
        XCTAssertGreaterThan(starters.count, 1)
        XCTAssertFalse(starters.contains(.deflector))
    }

    func testArcDamageOnlyAppliesToRazryadsArcAndPepelGetsAreaAndBurnOnce() throws {
        let arc = makeBattle(.razryad)
        let blaster = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR))
        let emitter = try XCTUnwrap(arc.snapshot.loadout?[.arc])
        XCTAssertEqual(arc.combatStats(for: blaster).number("dmg"), blaster.stats.number("dmg"))
        XCTAssertEqual(arc.combatStats(for: emitter).number("dmg"), emitter.stats.number("dmg") * 1.15, accuracy: 1e-8)
        XCTAssertEqual(arc.outputCooldown, RobotID.razryad.prototype.baseline().cooldownMultiplier, accuracy: 1e-8)

        let fire = makeBattle(.pepel)
        let nozzle = try XCTUnwrap(fire.snapshot.loadout?[.flamer])
        XCTAssertEqual(fire.armoryArea, RobotID.pepel.prototype.baseline().areaMultiplier, accuracy: 1e-8)
        XCTAssertEqual(fire.combatStats(for: nozzle).number("burn"),
                       nozzle.stats.number("burn") * RobotID.pepel.prototype.baseline().burnMultiplier, accuracy: 1e-8)
        XCTAssertEqual(fire.combatStats(for: nozzle).number("dmg"), nozzle.stats.number("dmg"))
    }

    func testOverdriveActivatesEachPrototypesActualBattleEffect() {
        for robot in RobotID.allCases {
            let battle = makeBattle(robot, loadout: RobotLoadout())
            addTarget(to: battle, at: BattlePoint(x: 215, y: 0))
            battle.step(seconds: 0.94, movement: .zero, overdrive: true)
            let snapshot = battle.snapshot
            XCTAssertTrue(snapshot.isOverdriven, robot.rawValue)
            XCTAssertGreaterThan(snapshot.hud.overdriveRemaining, robot.prototype.overdrive.duration - 0.2, robot.rawValue)
            switch robot.prototype.overdrive.id {
            case .boost:
                XCTAssertTrue(snapshot.prototypeOverdriveEffects.isEmpty)
            case .storm:
                XCTAssertTrue(snapshot.prototypeOverdriveEffects.contains { $0.overdrive == .storm && $0.kind == .lightning })
                XCTAssertLessThan(battle.units[0].health, 400)
            case .quake:
                XCTAssertTrue(snapshot.prototypeOverdriveEffects.contains { $0.overdrive == .quake && $0.kind == .wave })
            case .swarm:
                XCTAssertEqual(snapshot.projectiles.filter(\.isOverdriveOrbital).count, 8)
            case .firestorm:
                XCTAssertEqual(snapshot.prototypeOverdriveEffects.filter { $0.overdrive == .firestorm && $0.kind == .fire }.count, 3)
            case .avatar:
                XCTAssertTrue(snapshot.prototypeOverdriveEffects.contains { $0.overdrive == .avatar && $0.kind == .timeDial })
            }
        }
    }

    func testAvatarSlowsEnemyTravelWithoutChangingBulletsOrTimers() throws {
        let active = makeBattle(.omega, loadout: RobotLoadout())
        let ordinary = makeBattle(.omega, loadout: RobotLoadout())
        let spawn = BattlePoint(x: 300, y: 0)
        let bulletSpawn = BattlePoint(x: 420, y: 230)
        for battle in [active, ordinary] {
            addTarget(to: battle, at: spawn, speed: 80)
            battle.addShot(side: .hostile, from: bulletSpawn, direction: BattlePoint(x: -1, y: 0),
                           speed: 150, damage: 1, life: 1.8, radius: 3)
        }
        active.overdriveRemaining = 7
        for battle in [active, ordinary] {
            battle.step(seconds: 0.45, movement: .zero)
        }
        let slowed = try XCTUnwrap(active.snapshot.enemies.first)
        let moving = try XCTUnwrap(ordinary.snapshot.enemies.first)
        XCTAssertEqual(spawn.x - slowed.position.x, (spawn.x - moving.position.x) * 0.5, accuracy: 1e-8)
        let affected = try XCTUnwrap(active.snapshot.projectiles.first { $0.side == .hostile })
        let unaffected = try XCTUnwrap(ordinary.snapshot.projectiles.first { $0.side == .hostile })
        XCTAssertEqual(affected.position, unaffected.position)
        XCTAssertEqual(affected.age, unaffected.age)
    }

    private func makeBattle(_ robot: RobotID, seed: UInt64 = 44, loadout: RobotLoadout? = nil) -> Battle {
        Battle(robot: robot, seed: seed, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
               armoryEnabled: true, startingLoadout: loadout, sandbox: true)
    }

    private func addTarget(to battle: Battle, at point: BattlePoint, speed: Double = 0) {
        battle.units.append(IskraCore.Unit(id: 1, kind: .skitter, boss: nil, maxHealth: 400, speed: speed, radius: 8,
                                          damage: 0, position: point, health: 400, shotCooldown: 60))
    }
}
