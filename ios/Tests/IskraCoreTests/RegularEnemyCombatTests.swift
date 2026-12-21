import XCTest
@testable import IskraCore

final class RegularEnemyCombatTests: XCTestCase {
    private let frame = 1.0 / 60

    func testMedicRepairsAtMostSevenDamagedAlliesWithoutShieldingOrHealingItself() {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, .medic, at: BattlePoint(x: 200, y: 0), health: 50, cooldown: 1)]
        for id in 101...108 {
            battle.units.append(enemy(id, .skitter, at: BattlePoint(x: 200, y: Double(id - 100) * 12), health: 30))
        }
        battle.units.append(enemy(109, .brute, at: BattlePoint(x: 200, y: 200), health: 40))
        advance(battle, steps: 59)
        XCTAssertEqual(battle.units[1].health, 30)
        advance(battle)
        XCTAssertEqual(battle.units.map(\.health), [50, 40, 40, 40, 40, 40, 40, 40, 30, 40])
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .repair }.count, 8)
        XCTAssertFalse(battle.snapshot.enemies.contains(where: \.isGuarded))
        advance(battle, steps: 16)
        // The beam lasts 0.25 seconds, and the ring lasts 0.30 seconds.
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .repair }.map(\.shape),
                       [.circle(center: Vector2(x: 200, y: 0), radius: 30)])
        advance(battle, steps: 3)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .repair })
        advance(battle, steps: 53)
        XCTAssertEqual(battle.units[1].health, 50)
    }

    func testMedicKeepsDistanceAndCanBeInterruptedBeforeThePulse() {
        let battle = Battle(seed: 2)
        battle.units = [
            enemy(100, .medic, at: BattlePoint(x: 140, y: 0), speed: 62, cooldown: frame),
            enemy(101, .skitter, at: BattlePoint(x: 180, y: 0), health: 40),
        ]
        battle.units[0].freezeUntil = 0.5
        advance(battle, steps: 29)
        XCTAssertEqual(battle.units[1].health, 40)
        let start = battle.units[0].position.x
        advance(battle, steps: 2)
        XCTAssertEqual(battle.units[1].health, 50)
        XCTAssertGreaterThan(battle.units[0].position.x, start)
    }

    func testShielderPulseWorksInRustAndPersistsBrieflyAfterTheCasterDies() {
        let battle = Battle(seed: 2)
        battle.units = [
            enemy(100, .shielder, at: BattlePoint(x: 200, y: 0)),
            enemy(101, .medic, at: BattlePoint(x: 240, y: 0)),
        ]
        advance(battle)
        XCTAssertEqual(battle.snapshot.enemies.map(\.isGuarded), [false, true])
        battle.damageUnit(at: 0, amount: 1_000)
        battle.damageUnit(at: 1, amount: 20)
        XCTAssertEqual(battle.units[1].health, 90)
        advance(battle, steps: 22)
        XCTAssertFalse(battle.snapshot.enemies[1].isGuarded)
        battle.damageUnit(at: 1, amount: 20)
        XCTAssertEqual(battle.units[1].health, 70)
    }

    func testGunnerWarnsForFourTenthsAndFiresAtTheLockedSpot() throws {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, .gunner, at: BattlePoint(x: 210, y: 40), cooldown: Battle.needleWarning)]
        advance(battle)
        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .needle })
        guard case .lane(let origin, let end, _) = warning.shape else {
            return XCTFail("Expected a visible needle aim line")
        }
        XCTAssertEqual(hypot(end.x - origin.x, end.y - origin.y), 75, accuracy: 1e-8)
        XCTAssertEqual(battle.units[0].needleTarget, .zero)
        battle.position = BattlePoint(x: -20, y: -120)
        advance(battle, steps: 23)
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        XCTAssertEqual(battle.units[0].needleTarget, .zero)
        advance(battle)
        let shot = try XCTUnwrap(battle.snapshot.projectiles.first { $0.side == .hostile })
        XCTAssertEqual(shot.radius, 5)
        XCTAssertEqual(shot.hostileVisual, .needle)
        XCTAssertEqual(shot.heading, atan2(-shot.position.y, -shot.position.x), accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .needle })
        XCTAssertTrue((2.2...2.9).contains(battle.units[0].shotCooldown))
        battle.moveShots(frame)
        let moved = try XCTUnwrap(battle.snapshot.projectiles.first)
        XCTAssertEqual(hypot(moved.position.x - shot.position.x, moved.position.y - shot.position.y), 165 * frame, accuracy: 1e-8)
    }

    func testFreezingGunnerClearsItsAimAndForcesItToLockAgain() {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, .gunner, at: BattlePoint(x: 210, y: 40), cooldown: Battle.needleWarning)]
        advance(battle)
        XCTAssertEqual(battle.units[0].needleTarget, .zero)
        battle.units[0].freezeUntil = battle.time + 0.5
        battle.position = BattlePoint(x: 60, y: -70)
        advance(battle, steps: 29)
        XCTAssertNil(battle.units[0].needleTarget)
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        advance(battle, steps: 2)
        XCTAssertEqual(battle.units[0].needleTarget, battle.position)
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
    }

    func testMicrodroneMissesAnEvadingPilotAfterLock() throws {
        let game = Battle(seed: 131, configuration: .init(patrols: true))
        let entry = BattlePoint(x: -135, y: 30)
        game.units = [enemy(81, .drone, at: entry, speed: 130, cooldown: Battle.needleWarning)]
        advance(game)
        let signal = try XCTUnwrap(game.snapshot.telegraphs.first { $0.id == 81 && $0.kind == .needle })
        XCTAssertFalse(signal.isActive)
        XCTAssertEqual(game.units[0].needleTarget, .zero)
        game.position = BattlePoint(x: 0, y: 103)
        advance(game, steps: 22)
        XCTAssertEqual(game.units[0].position, entry)
        XCTAssertEqual(game.units[0].needleTarget, .zero)
        advance(game, steps: 2)
        XCTAssertNil(game.units[0].needleTarget)
        let needle = try XCTUnwrap(game.snapshot.projectiles.first { $0.side == .hostile })
        XCTAssertEqual(needle.hostileVisual, .needle)
        XCTAssertEqual(needle.heading, (BattlePoint.zero-entry).direction, accuracy: 1e-8)
        XCTAssertNotEqual(game.units[0].position, entry)
        XCTAssertFalse(game.snapshot.telegraphs.contains { $0.kind == .needle })
    }

    func testDashBreaksNeedleLockAndDronesBankAwayFromPilot() {
        let game = Battle(seed: 131, configuration: .init(patrols: true))
        let entry = BattlePoint(x: 104, y: 16)
        game.units = [enemy(20, .drone, at: entry, speed: 130, cooldown: Battle.needleWarning)]
        advance(game)
        XCTAssertNotNil(game.units[0].needleTarget)
        let health = game.health
        game.position = entry
        advance(game, steps: 34)
        XCTAssertEqual(game.position, entry)
        XCTAssertEqual(game.health, health)
        XCTAssertNil(game.units[0].needleTarget)
        XCTAssertTrue(game.snapshot.projectiles.isEmpty)
        XCTAssertGreaterThan((game.units[0].position-entry).length, 55)
        for _ in 0..<240 {
            advance(game)
            XCTAssertGreaterThan((game.units[0].position-entry).length, 54)
        }
    }

    func testLegacyFlightRulesAndAerialWarningsAreIndependent() {
        let old = Battle(seed: 131)
        let modern = Battle(seed: 131, configuration: .init(patrols: true))
        for game in [old,modern] {
            game.units = [enemy(91, .wingdrone, at: BattlePoint(x: 195, y: 26), cooldown: Battle.needleWarning)]
            advance(game)
        }
        XCTAssertFalse(old.snapshot.telegraphs.contains { $0.kind == .needle })
        XCTAssertTrue(modern.snapshot.telegraphs.contains { $0.kind == .needle })
        XCTAssertEqual(old.units[0].needleTarget, modern.units[0].needleTarget)
    }

    func testIndependentWingdroneUsesNeedlesAndNeverHurtsOnContact() {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, .wingdrone, at: BattlePoint(x: 8, y: 0), cooldown: Battle.needleWarning)]
        let initialHealth = battle.health
        advance(battle, steps: 25)
        XCTAssertTrue(EnemyKind.wingdrone.isAirborne)
        XCTAssertEqual(battle.health, initialHealth)
        XCTAssertTrue(battle.snapshot.projectiles.contains { $0.side == .hostile && $0.radius == 5 && $0.hostileVisual == .needle })
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .needle })
    }

    func testChargerWarningTracksTheWindupAndMatchesTheFixedDashInRust() throws {
        let battle = Battle(map: .rust, seed: 2)
        let origin = BattlePoint(x: -130, y: 0)
        let speed = EnemyKind.charger.data.moveSpeed
        battle.units = [enemy(100, .charger, at: origin, speed: speed, cooldown: 0)]
        advance(battle)
        XCTAssertEqual(battle.snapshot.enemies.first?.chargerPose, .windup)
        let first = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == 100 && $0.kind == .attack })
        XCTAssertFalse(first.isActive)

        battle.position = BattlePoint(x: 40, y: 75)
        advance(battle, steps: 40)
        let aimed = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == 100 && $0.kind == .attack })
        XCTAssertGreaterThan(aimed.progress, first.progress)
        XCTAssertNotEqual(first.shape, aimed.shape)
        guard case let .lane(start, end, width) = aimed.shape else { return XCTFail("Expected a charger lane") }
        XCTAssertEqual(start, origin.vector)
        XCTAssertEqual(width / 2, EnemyKind.charger.data.radius + Battle.playerRadius * 0.8, accuracy: 1e-8)
        let lane = BattlePoint(x: end.x - start.x, y: end.y - start.y)
        XCTAssertEqual(lane.length, 215, accuracy: 1e-8)

        advance(battle, steps: 3)
        let firstStride = battle.units[0].position - origin
        XCTAssertEqual(battle.snapshot.enemies.first?.chargerPose, .dash)
        XCTAssertEqual(firstStride.direction, lane.direction, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == 100 })
        battle.position = BattlePoint(x: 80, y: -120)
        advance(battle, steps: 30)
        let completedStride = battle.units[0].position - origin
        XCTAssertEqual(battle.snapshot.enemies.first?.chargerPose, .recovery)
        XCTAssertEqual(completedStride.direction, lane.direction, accuracy: 1e-8)
        XCTAssertEqual(completedStride.length, lane.length, accuracy: ChargerAttack.dashSpeed * frame + 1e-8)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == 100 })
    }

    func testChargerLaneStopsAtWorkshopFixturesAndArenaEdge() throws {
        let battle = Battle(seed: 2, startingSupplementalArena: .dock)
        let speed = EnemyKind.charger.data.moveSpeed
        let radius = EnemyKind.charger.data.radius

        battle.position = BattlePoint(x: 0, y: 300)
        battle.units = [enemy(100, .charger, at: BattlePoint(x: 0, y: 120), speed: speed, cooldown: 0)]
        advance(battle)
        let approachingPost = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == 100 })
        guard case let .lane(_, postEnd, _) = approachingPost.shape else { return XCTFail("Expected a charger lane") }
        XCTAssertEqual(postEnd.y, 204 - 16 - radius * 0.85, accuracy: 0.01)

        battle.position = BattlePoint(x: 400, y: 630)
        battle.units = [enemy(101, .charger, at: BattlePoint(x: 370, y: 630), speed: speed, cooldown: 0)]
        advance(battle)
        let approachingEdge = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == 101 })
        guard case let .lane(_, edgeEnd, _) = approachingEdge.shape else { return XCTFail("Expected a charger lane") }
        XCTAssertEqual(edgeEnd.x, SupplementalArenaDirector.halfWidth - radius, accuracy: 1e-8)
    }

    func testKamikazeFusesBeforeDamageAndSelfDetonationDoesNotAwardAKill() throws {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, .swarm, at: BattlePoint(x: 15, y: 0))]
        let initialHealth = battle.health
        advance(battle)
        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .detonation && !$0.isActive })
        XCTAssertEqual(warning.shape, .circle(center: Vector2(x: 15, y: 0), radius: 54))
        battle.position = BattlePoint(x: 15 - 53.9, y: 0)
        advance(battle, steps: 26)
        XCTAssertEqual(battle.health, initialHealth)
        advance(battle)
        XCTAssertEqual(battle.health, initialHealth - EnemyKind.swarm.data.contactDamage, accuracy: 1e-8)
        let impact = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .detonation && $0.isActive })
        XCTAssertEqual(impact.shape, warning.shape)
        battle.reapDestroyedUnits()
        XCTAssertEqual(battle.snapshot.hud.kills, 0)
        XCTAssertFalse(battle.snapshot.pickups.contains { $0.kind == .experience })
    }

    func testKamikazeCanBeDodgedOrDestroyedBeforeImpact() throws {
        let dodged = Battle(seed: 2)
        let destroyed = Battle(seed: 2)
        for battle in [dodged, destroyed] {
            battle.units = [enemy(100, .swarm, at: BattlePoint(x: 30, y: 0))]
            advance(battle)
        }
        let warning = try XCTUnwrap(dodged.snapshot.telegraphs.first { $0.kind == .detonation && !$0.isActive })
        dodged.position = BattlePoint(x: 30 - 54.1, y: 0)
        destroyed.damageUnit(at: 0, amount: 1_000)
        destroyed.reapDestroyedUnits()
        for battle in [dodged, destroyed] {
            advance(battle, steps: 28)
            XCTAssertEqual(battle.health, battle.maxHealth)
        }
        let impact = try XCTUnwrap(dodged.snapshot.telegraphs.first { $0.kind == .detonation && $0.isActive })
        XCTAssertEqual(impact.shape, warning.shape)
        XCTAssertEqual(dodged.snapshot.hud.kills, 0)
        XCTAssertEqual(destroyed.snapshot.hud.kills, 1)
        XCTAssertFalse(destroyed.snapshot.telegraphs.contains { $0.kind == .detonation })
    }

    private func advance(_ battle: Battle, steps: Int = 1) {
        for _ in 0..<steps {
            battle.time += frame
            battle.moveUnits(frame)
        }
    }

    private func enemy(_ id: Int, _ kind: EnemyKind, at point: BattlePoint,
                       health: Double = 100, speed: Double = 0, cooldown: Double = 10) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 100, speed: speed, radius: kind.data.radius,
                       damage: kind.data.contactDamage, position: point, health: health, shotCooldown: cooldown)
    }
}
