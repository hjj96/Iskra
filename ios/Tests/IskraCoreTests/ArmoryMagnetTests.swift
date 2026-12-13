import XCTest
@testable import IskraCore

final class ArmoryMagnetTests: XCTestCase {
    func testBaseMagnetPullsOrdinaryTargetsAndLootThenThrows() throws {
        let battle = try fixture()
        battle.units = [
            unit(1, kind: .skitter, at: BattlePoint(x: 108, y: 30)),
            unit(2, kind: .gunner, at: BattlePoint(x: 119, y: -21)),
            unit(3, kind: .egg, at: BattlePoint(x: 0, y: 80)),
        ]
        battle.loot = [Loot(id: 4, kind: .experience, value: 1, position: BattlePoint(x: 246, y: 0))]

        battle.step(seconds: 0.2, movement: .zero)
        XCTAssertEqual(battle.armory.weapons[.magnet]?.held, [1, 2])
        XCTAssertLessThan(battle.units[0].position.length, 100)
        XCTAssertTrue(battle.loot[0].pulled)

        battle.step(seconds: 0.50, movement: .zero)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.style == .thrown }.count, 2)
        battle.step(seconds: 0.60, movement: .zero)
        XCTAssertLessThan(battle.units[0].health, 300)
        XCTAssertLessThan(battle.units[1].health, 300)
    }

    func testMagRailIgnoresAirTargetsAndKeepsTheCaptureDirection() throws {
        let battle = try fixture(evolution: .magRail)
        battle.units = [
            unit(1, kind: .drone, at: BattlePoint(x: 0, y: 66)),
            unit(2, kind: .gunner, at: BattlePoint(x: 117, y: 20)),
        ]

        battle.step(seconds: 0.05, movement: Vector2(x: 1))
        XCTAssertEqual(battle.armory.weapons[.magnet]?.held, [2])
        battle.step(seconds: 0.66, movement: Vector2(y: 1))

        let projectile = try XCTUnwrap(battle.snapshot.projectiles.first { $0.style == .thrown })
        XCTAssertEqual(projectile.heading, 0, accuracy: 1e-10)
        XCTAssertGreaterThan(battle.units[1].position.x, battle.snapshot.playerPosition.x)
    }

    func testMagstormCarriesSeveralEnemiesOnOrbitBeforeDispersingThem() throws {
        let battle = try fixture(evolution: .magstorm)
        battle.units = [
            unit(1, kind: .skitter, at: BattlePoint(x: 150, y: 0)),
            unit(2, kind: .gunner, at: BattlePoint(x: -130, y: 30)),
        ]

        battle.step(seconds: 1, movement: .zero)
        XCTAssertEqual(Set(battle.armory.weapons[.magnet]?.held ?? []), [1, 2])
        XCTAssertTrue(battle.units.allSatisfy { (60...90).contains($0.position.length) })
        battle.step(seconds: 1, movement: .zero)
        battle.step(seconds: 1, movement: .zero)
        battle.step(seconds: 0.075, movement: .zero)

        let launches = battle.snapshot.projectiles.filter { $0.style == .thrown }
        XCTAssertEqual(launches.count, 2)
        XCTAssertEqual(battle.airliftedMagnetUnits, [1, 2])
        XCTAssertTrue(battle.armory.weapons[.magnet]?.held.isEmpty ?? false)
    }

    private func fixture(evolution: EvolutionID? = nil) throws -> Battle {
        let arm = try XCTUnwrap(EquippedWeapon(weapon: .magnet, slot: .armR, level: evolution == nil ? 1 : 12,
                                             evolution: evolution))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [arm]))
        return Battle(seed: 40, configuration: BattleConfiguration(waveIntervalScale: 1_000), startingLoadout: loadout)
    }

    private func unit(_ id: Int, kind: EnemyKind, at point: BattlePoint) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 300, speed: 0, radius: 8, damage: 0,
                       position: point, health: 300, shotCooldown: 100)
    }
}
