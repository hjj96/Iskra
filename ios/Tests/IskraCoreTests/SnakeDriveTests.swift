import Foundation
import XCTest
@testable import IskraCore

final class SnakeDriveTests: XCTestCase {
    func testCampaignRewardCanBeStoredOrMounted() throws {
        let battle = fixture(hammer: true)
        try defeatSerpent(in: battle)
        XCTAssertTrue(battle.snapshot.bossSalvagePending)
        XCTAssertTrue(battle.snapshot.snakeSalvagePending)
        XCTAssertFalse(battle.snapshot.hammerSalvagePending)
        let elapsed = battle.snapshot.hud.elapsed
        let charges = battle.snapshot.dashCharges
        battle.step(seconds: 0.3, movement: Vector2(x: 1), dash: true, overdrive: true)
        XCTAssertEqual(battle.snapshot.hud.elapsed, elapsed)
        XCTAssertEqual(battle.snapshot.dashCharges, charges)
        XCTAssertTrue(battle.storeSnakeDrive())
        XCTAssertEqual(battle.snapshot.chassis?.hammerDrive, .arms)
        XCTAssertFalse(battle.snapshot.bossSalvagePending)
        XCTAssertFalse(battle.installSnakeDrive(.legs))

        let mounted = fixture(hammer: true)
        try defeatSerpent(in: mounted)
        XCTAssertTrue(mounted.installSnakeDrive(.legs))
        XCTAssertEqual(mounted.snapshot.chassis?.snakeDrive, .legs)
        XCTAssertNil(mounted.snapshot.chassis?.hammerDrive)
        XCTAssertFalse(mounted.snapshot.bossSalvagePending)
        XCTAssertTrue(mounted.installSnakeDrive(.back))
        XCTAssertEqual(mounted.snapshot.chassis?.snakeDrive, .back)
    }

    func testWorkshopCannotGrantTheReward() throws {
        let battle = fixture(sandbox: true)
        try defeatSerpent(in: battle)
        XCTAssertFalse(battle.snapshot.snakeSalvagePending)
        XCTAssertFalse(battle.installSnakeDrive(.back))
    }

    func testDashEndsWithOneRearWhipAgainstGroundTargets() throws {
        let battle = fixture(sandbox: true, snake: .legs)
        battle.step(seconds: 0.26, movement: Vector2(x: 1), dash: true)
        let strike = try XCTUnwrap(battle.snapshot.snakeDriveStrike)
        XCTAssertEqual(strike.mount, .legs)
        // The last input substep can walk a few units past the end of the dash.
        XCTAssertGreaterThan(strike.origin.x, 100)
        XCTAssertLessThan(abs(strike.origin.x - battle.snapshot.playerPosition.x), 12)
        XCTAssertEqual(strike.origin.y, battle.snapshot.playerPosition.y)
        XCTAssertLessThan(strike.target.x, strike.origin.x)
        let center = BattlePoint(x: strike.origin.x, y: strike.origin.y)
        battle.units = [
            target(991, center + BattlePoint(x: -48, y: 0)),
            target(992, center + BattlePoint(x: 48, y: 0)),
            target(993, center + BattlePoint(x: -49, y: 3), kind: .wingdrone)
        ]
        battle.step(seconds: 0.07, movement: .zero)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.step(seconds: 0.09, movement: .zero)
        XCTAssertLessThan(battle.units[0].health, 100)
        XCTAssertGreaterThan(battle.units[0].corrosionUntil, battle.time)
        XCTAssertLessThan(battle.units[0].impulse.x, 0)
        XCTAssertEqual(battle.units[1].health, 100)
        XCTAssertEqual(battle.units[2].health, 100)
        let health = battle.units[0].health
        battle.step(seconds: 0.42, movement: .zero)
        XCTAssertEqual(battle.units[0].health, health)
        XCTAssertNil(battle.snapshot.snakeDriveStrike)
    }

    func testSpinalFittingLobsAndSplashesOnArrival() throws {
        let battle = fixture(sandbox: true, snake: .back)
        battle.units = [target(981, BattlePoint(x: 105, y: 0)),
                        target(982, BattlePoint(x: 122, y: 0)),
                        target(983, BattlePoint(x: 175, y: 0))]
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let strike = try XCTUnwrap(battle.snapshot.snakeDriveStrike)
        XCTAssertEqual(strike.mount, .back)
        XCTAssertEqual(strike.target, Vector2(x: 105))
        battle.step(seconds: 0.13, movement: .zero)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.step(seconds: 0.21, movement: .zero)
        XCTAssertLessThan(battle.units[0].health, 100)
        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertEqual(battle.units[2].health, 100)
        battle.step(seconds: 0.6, movement: .zero)
        XCTAssertNil(battle.snapshot.snakeDriveStrike)
    }

    func testFlamerIgnitesSnakeTailGroundStrike() throws {
        var chassis = ChassisBuild()
        chassis.snakeDrive = .legs
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.flamer))
        XCTAssertTrue(WeaponTechnique.fireTail.isAvailable(in: loadout, chassis: chassis))
        let battle = Battle(seed: 55, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000,
                                                            hybridTechniques: true),
                            startingLoadout: loadout, sandbox: true, startingChassis: chassis)
        battle.armory.weapons[.flamer] = MountedWeaponRuntime(cooldown: 30)
        battle.step(seconds: 0.26, movement: Vector2(x: 1), dash: true)
        let strike = try XCTUnwrap(battle.snapshot.snakeDriveStrike)
        XCTAssertTrue(strike.ignited)
        let center = BattlePoint(x: strike.origin.x, y: strike.origin.y)
        // Keep the air target in the sweep and outside the thermite pool it creates at the ground target.
        let airPosition = center + BattlePoint(x: -25, y: 63)
        XCTAssertTrue(strike.contains(airPosition, padding: 0))
        battle.units = [target(981, center + BattlePoint(x: -48, y: 0)),
                        target(982, center + BattlePoint(x: 48, y: 0)),
                        target(983, airPosition, kind: .wingdrone)]
        battle.step(seconds: 0.16, movement: .zero)
        XCTAssertGreaterThan(try XCTUnwrap(battle.units[0].burn).until, battle.time)
        XCTAssertNil(battle.units[1].burn)
        XCTAssertNil(battle.units[2].burn)
        XCTAssertEqual(battle.snapshot.weaponLinkPulses.compactMap(\.technique), [.fireTail])
    }

    func testTrophyRoundTripsThroughProfileAndBlueprint() throws {
        var profile = PilotProgress()
        XCTAssertTrue(profile.discoverSnakeDrive())
        XCTAssertFalse(profile.discoverSnakeDrive())
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(restored.hasSnakeDrive)
        var chassis = ChassisBuild()
        chassis.hammerDrive = .legs
        chassis.snakeDrive = .back
        XCTAssertNil(chassis.hammerDrive)
        let code = try WorkshopBlueprintExchange.code(robot: .iskra, loadout: RobotLoadout(), chassis: chassis)
        XCTAssertEqual(try WorkshopBlueprintExchange.decode(code).chassis.snakeDrive, .back)
        chassis.hammerDrive = .arms
        XCTAssertNil(chassis.snakeDrive)
    }

    private func fixture(sandbox: Bool = false, hammer: Bool = false, snake: SnakeSalvageMount? = nil) -> Battle {
        var build = ChassisBuild()
        if hammer { build.hammerDrive = .arms }
        build.snakeDrive = snake
        return Battle(seed: 55, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000, offersSnakeSalvage: true),
                      startingLoadout: RobotLoadout(), sandbox: sandbox, startingChassis: build)
    }

    private func defeatSerpent(in battle: Battle) throws {
        battle.deployBoss(.serpent, campaignEntry: BattlePoint(x: 160, y: -64))
        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == .serpent })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
    }

    private func target(_ id: Int, _ point: BattlePoint, kind: EnemyKind = .skitter) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 100, speed: 0, radius: 8,
                       damage: 0, position: point, health: 100, shotCooldown: 100)
    }
}
