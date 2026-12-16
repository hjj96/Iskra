import XCTest
@testable import IskraCore

final class SkyguardTargetLockTests: XCTestCase {
    private let tick = 1.0 / 60

    func testAirborneSalvoShowsOnePrimaryLockAndFadesOnTheBattleClock() throws {
        let battle = try fixture(variant: "fan")
        let primary = enemy(.wingdrone, id: 1_000, at: BattlePoint(x: 260, y: 0))
        let secondary = enemy(.wingdrone, id: 1_001, at: BattlePoint(x: 0, y: 300))
        let nearbyGround = enemy(.skitter, id: 1_002, at: BattlePoint(x: 120, y: 0))
        battle.units = [primary, secondary, nearbyGround]
        battle.time = 1
        battle.visualTime = 3

        runArmory(battle)

        let lock = try XCTUnwrap(battle.snapshot.skyguardTargetLock)
        XCTAssertEqual(lock.targetID, primary.id)
        XCTAssertEqual(lock.expiresAt, 1.42, accuracy: 1e-10)
        XCTAssertEqual(lock.opacity(at: 1), 1)
        XCTAssertEqual(lock.opacity(at: 1.32), 0.5, accuracy: 1e-10)
        for _ in 0..<14 {
            battle.time += tick
            runArmory(battle)
        }
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.style == .rocket }.count, 2)
        XCTAssertEqual(battle.snapshot.skyguardTargetLock, lock)

        battle.time = lock.expiresAt
        XCTAssertNil(battle.snapshot.skyguardTargetLock)
        XCTAssertEqual(lock.opacity(at: lock.expiresAt), 0)
    }

    func testDestroyingTheTargetHidesTheLockImmediately() throws {
        let battle = try fixture()
        battle.units = [enemy(.wingdrone, id: 1_000, at: BattlePoint(x: 260, y: 0))]
        runArmory(battle)
        XCTAssertNotNil(battle.snapshot.skyguardTargetLock)

        battle.damageUnit(at: 0, amount: 100_000)
        XCTAssertNil(battle.snapshot.skyguardTargetLock)
    }

    func testBlockedMainTubeDoesNotLockUntilARocketSuccessfullyFires() throws {
        let battle = try fixture()
        let target = enemy(.wingdrone, id: 1_000, at: BattlePoint(x: 260, y: 0))
        battle.units = [target]
        for _ in 0..<240 {
            XCTAssertTrue(battle.addShot(side: .hostile, from: BattlePoint(x: -600, y: 0), direction: .zero,
                                         speed: 0, damage: 0, life: 0.02, radius: 2))
        }
        battle.step(seconds: tick, movement: .zero)
        XCTAssertNil(battle.snapshot.skyguardTargetLock)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.side == .player })

        for _ in 0..<14 { battle.step(seconds: tick, movement: .zero) }
        let rocket = try XCTUnwrap(battle.snapshot.projectiles.first { $0.style == .rocket })
        let lock = try XCTUnwrap(battle.snapshot.skyguardTargetLock)
        XCTAssertEqual(rocket.mountPort, .rocket(1))
        XCTAssertEqual(lock.targetID, target.id)
        XCTAssertGreaterThan(lock.expiresAt, tick + 0.42)
    }

    func testGroundAndFollowupLaunchesDoNotShowALock() throws {
        let ground = try fixture()
        ground.units = [enemy(.skitter, id: 1_000, at: BattlePoint(x: 180, y: 0))]
        runArmory(ground)
        XCTAssertTrue(ground.snapshot.projectiles.contains { $0.style == .rocket })
        XCTAssertNil(ground.snapshot.skyguardTargetLock)

        let followup = try fixture(variant: "second")
        let target = enemy(.wingdrone, id: 1_001, at: BattlePoint(x: 180, y: 0))
        followup.units = [target]
        let mount = try XCTUnwrap(followup.armoryLoadout?[.missiles])
        followup.armory.weapons[mount.slot] = MountedWeaponRuntime(evolution: .skyguard, cooldown: 30)
        followup.armory.pendingRockets = [RocketFollowup(mount: mount, salvo: 1, center: target.position,
                                                        radius: 60, blast: 20, damage: 20, due: 0)]
        runArmory(followup)
        XCTAssertTrue(followup.snapshot.projectiles.contains { $0.style == .rocket })
        XCTAssertNil(followup.snapshot.skyguardTargetLock)
    }

    private func fixture(variant: String? = nil) throws -> Battle {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: Armory.campaignLevelLimit,
                                                 evolution: .skyguard, variant: variant))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        return Battle(seed: 6453, configuration: BattleConfiguration(bossTimeScale: 50, waveIntervalScale: 20_000),
                      startingLoadout: loadout)
    }

    private func enemy(_ kind: EnemyKind, id: Int, at position: BattlePoint) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 50_000, speed: 0, radius: 15,
                       damage: 0, position: position, health: 50_000, shotCooldown: 60)
    }

    private func runArmory(_ battle: Battle) {
        battle.runArmory(tick, walked: 0, walkingDirection: .zero)
    }
}
