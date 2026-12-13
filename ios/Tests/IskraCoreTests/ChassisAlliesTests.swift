import XCTest
@testable import IskraCore

final class ChassisAlliesTests: XCTestCase {
    func testFittedHackerAndDecoyRunThroughBattleAndPublishActors() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .e)))
        build.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .h)))
        let battle = Battle(seed: 54, startingLoadout: RobotLoadout(), sandbox: true, startingChassis: build)
        battle.units = [enemy(601, .skitter, x: 10, health: 6), enemy(602, .brute, x: 40, health: 120),
                        enemy(603, .gunner, x: 55, health: 120)]

        battle.step(seconds: 1.0 / 60, movement: .zero)
        let actors = battle.snapshot.chassisAllies
        XCTAssertTrue(actors.contains { $0.id == 601 && $0.kind == .hacked(.skitter) })
        XCTAssertTrue(actors.contains { $0.kind == .decoy && $0.stage == .landing })
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.id == 601 })
        XCTAssertEqual(battle.snapshot.hud.kills, 0)
    }

    func testHackerCapturesFrozenEnemyWithoutReapingItAndUsesItToStrike() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .e)))
        let battle = Battle(seed: 55)
        battle.units = [enemy(1, .brute, x: 40, health: 40, maxHealth: 120)]

        battle.advanceChassisAllies(0, build: build)
        XCTAssertTrue(battle.chassisAllyVisuals.isEmpty)
        battle.units[0].freezeUntil = 2
        battle.advanceChassisAllies(0, build: build)

        let ally = try XCTUnwrap(battle.chassisAllyVisuals.first)
        XCTAssertEqual(ally.kind, .hacked(.brute))
        XCTAssertEqual(ally.id, 1)
        XCTAssertEqual(ally.health, 30)
        XCTAssertTrue(battle.units.isEmpty)
        XCTAssertEqual(battle.snapshot.hud.kills, 0)
        XCTAssertTrue(battle.loot.isEmpty)

        battle.units = [enemy(2, .brute, x: 64, health: 45, maxHealth: 60)]
        battle.time = 0.40
        battle.advanceChassisAllies(0.40, build: build)
        XCTAssertLessThan(battle.units[0].health, 45)
        XCTAssertEqual(battle.chassisAllyVisuals[0].health, 19)
    }

    func testFalseCommandDistractsNearbyGroundMachinesButNotAirborneOnes() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .e, variant: "false-command")))
        let battle = Battle(seed: 56)
        battle.units = [
            enemy(1, .skitter, x: 10, health: 6), enemy(2, .gunner, x: 50, health: 18),
            enemy(3, .brute, x: 55, health: 40), enemy(4, .drone, x: 20, health: 16),
        ]
        battle.advanceChassisAllies(0, build: build)
        XCTAssertEqual(battle.units.map(\.id), [2, 3, 4])
        XCTAssertTrue(battle.advanceChassisBait(at: 0, dt: 0.1))
        XCTAssertTrue(battle.advanceChassisBait(at: 1, dt: 0.1))
        XCTAssertFalse(battle.advanceChassisBait(at: 2, dt: 0.1))
        XCTAssertLessThan(battle.units[0].position.x, 50)

        battle.time = 1.6
        XCTAssertFalse(battle.advanceChassisBait(at: 0, dt: 0.1))
    }

    func testDecoyLandsAttractsTakesHitsAndExplodesOnlyAgainstGroundTargets() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .h)))
        let battle = Battle(seed: 57)
        battle.units = [
            enemy(1, .skitter, x: 0, y: 20, health: 100), enemy(2, .gunner, x: 0, y: 32, health: 100),
            enemy(3, .drone, x: 0, y: 18, health: 100),
        ]
        battle.advanceChassisAllies(0, build: build)
        XCTAssertEqual(battle.chassisAllyVisuals.first?.stage, .landing)
        XCTAssertFalse(battle.advanceChassisBait(at: 0, dt: 0.1))
        battle.time = 0.21
        battle.advanceChassisAllies(0.21, build: build)
        XCTAssertEqual(battle.chassisAllyVisuals.first?.stage, .active)
        XCTAssertTrue(battle.advanceChassisBait(at: 0, dt: 0.1))
        XCTAssertTrue(battle.advanceChassisBait(at: 0, dt: 0.1))
        XCTAssertTrue(battle.advanceChassisBait(at: 1, dt: 0.1))
        XCTAssertFalse(battle.advanceChassisBait(at: 2, dt: 0.1))
        XCTAssertEqual(battle.chassisAllyVisuals.first?.health, 11)

        battle.time = 1.67
        battle.advanceChassisAllies(0.1, build: build)
        XCTAssertEqual(battle.chassisAllyVisuals.first?.stage, .warning)
        battle.time = 2.21
        battle.advanceChassisAllies(0.1, build: build)
        XCTAssertTrue(battle.chassisAllyVisuals.isEmpty)
        XCTAssertLessThan(battle.units[0].health, 100)
        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertEqual(battle.units[2].health, 100)
    }

    private func enemy(_ id: Int, _ kind: EnemyKind, x: Double, y: Double = 0, health: Double,
                       maxHealth: Double? = nil) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: maxHealth ?? health, speed: kind.data.moveSpeed,
                       radius: kind.data.radius, damage: kind.data.contactDamage, position: BattlePoint(x: x, y: y),
                       health: health, shotCooldown: 0)
    }
}
