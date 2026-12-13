import XCTest
@testable import IskraCore

final class SupplementalArenaWaveTests: XCTestCase {
    func testFoundrySpawnsTheChargersFromItsExpeditionRoster() {
        var waves = SupplementalArenaWaves(sector: .foundry)
        XCTAssertTrue(waves.advance(northing: -1).isEmpty)
        XCTAssertEqual(waves.advance(northing: 0).map(\.kind), [.skitter, .skitter, .skitter])
        XCTAssertTrue(waves.advance(northing: 103).isEmpty)
        XCTAssertEqual(waves.advance(northing: 104).map(\.kind), [.skitter, .skitter, .skitter, .charger])
        XCTAssertTrue(waves.advance(northing: 297).isEmpty)
        let defenders = waves.advance(northing: 298)
        XCTAssertEqual(defenders.map(\.kind), [.brute, .charger, .brute])
        XCTAssertEqual(defenders.last?.position, SupplementalSectorID.foundry.definition.route.bossEntry)
        XCTAssertTrue(waves.advance(northing: 900).isEmpty)
    }

    func testDockReinforcementsBringArmorThenAShieldingPair() {
        var waves = SupplementalArenaWaves(sector: .dock)
        XCTAssertEqual(waves.advance(northing: 0).map(\.kind), [.skitter, .skitter, .skitter])
        XCTAssertTrue(waves.advance(northing: 123).isEmpty)
        XCTAssertEqual(waves.advance(northing: 124).map(\.kind), [.skitter, .skitter, .skitter, .brute])
        XCTAssertTrue(waves.advance(northing: 309).isEmpty)
        let defenders = waves.advance(northing: 310)
        XCTAssertEqual(defenders.map(\.kind), [.charger, .shielder, .brute])
        XCTAssertEqual(defenders.last?.position, SupplementalSectorID.dock.definition.route.bossEntry)
        XCTAssertLessThan(hypot(defenders[0].position.x - defenders[1].position.x,
                                defenders[0].position.y - defenders[1].position.y), 60)
    }

    func testFastCrossingAndBacktrackingKeepTheSameFiniteFormations() {
        for sector in SupplementalSectorID.allCases {
            var walking = SupplementalArenaWaves(sector: sector)
            let spawns = [0.0, 130, 320, 500].flatMap { walking.advance(northing: $0) }
            XCTAssertEqual(spawns.count, 10)

            var rushing = SupplementalArenaWaves(sector: sector)
            XCTAssertEqual(rushing.advance(northing: 500), spawns)
            XCTAssertTrue(rushing.advance(northing: 0).isEmpty)
            XCTAssertTrue(rushing.advance(northing: 500).isEmpty)
            XCTAssertTrue(walking.advance(northing: 130).isEmpty)
        }
    }

    func testSpawnRowsAreClearOfAuthoredRouteObstacles() {
        for sector in SupplementalSectorID.allCases {
            var waves = SupplementalArenaWaves(sector: sector)
            for actor in waves.advance(northing: 500) {
                let radius = actor.kind.data.radius
                XCTAssertLessThan(abs(actor.position.x) + radius, SupplementalArenaDirector.halfWidth)
                XCTAssertLessThan(abs(actor.position.y) + radius, SupplementalArenaDirector.halfHeight)
                XCTAssertLessThanOrEqual(actor.position.y, sector.definition.route.bossEntry.y)
                for obstacle in sector.definition.route.obstacles {
                    let offset = BattlePoint(x: actor.position.x - obstacle.position.x,
                                             y: actor.position.y - obstacle.position.y)
                    XCTAssertEqual(obstacle.shape.pushOut(offset, radius: radius), offset,
                                   "\(sector) \(actor.kind) intersects \(obstacle.kind)")
                }
            }
        }
    }

    func testScalingUsesTheOriginalSectorHealthSpeedAndDamage() {
        let foundry = SupplementalArenaWaves.scaling(for: .foundry, elapsed: 120, speedRoll: 0)
        XCTAssertEqual(foundry.health, 2.6 * 1.288, accuracy: 1e-9)
        XCTAssertEqual(foundry.speed, 1.08 * 1.014 * 0.92, accuracy: 1e-9)
        XCTAssertEqual(foundry.contactDamage, 1.35 * 1.07, accuracy: 1e-9)

        let dock = SupplementalArenaWaves.scaling(for: .dock, elapsed: 120, speedRoll: 1)
        XCTAssertEqual(dock.health, 2.95 * 1.288, accuracy: 1e-9)
        XCTAssertEqual(dock.speed, 1.07 * 1.014 * 1.08, accuracy: 1e-9)
        XCTAssertEqual(dock.contactDamage, 1.4 * 1.07, accuracy: 1e-9)
    }

    func testLiveWavesSupportStockCombatWhileTheRouteCanFinishWithEnemiesPresent() throws {
        let frame = 1.0 / 60
        for sector in SupplementalSectorID.allCases {
            let battle = Battle(seed: 41, startingSupplementalArena: sector)
            let start = battle.snapshot
            XCTAssertEqual(start.enemies.compactMap(\.kind), [.skitter, .skitter, .skitter])
            XCTAssertEqual(start.loadout?.weapons.map(\.weapon), [.blaster])
            XCTAssertEqual(start.enemies.first?.maxHealth, 6 * sector.definition.multipliers.enemyHealth)

            for _ in 0..<300 { battle.step(seconds: frame, movement: .zero) }
            var snapshot = battle.snapshot
            XCTAssertLessThan(snapshot.enemies.reduce(0) { $0 + $1.health }, start.enemies.reduce(0) { $0 + $1.health })
            let route = sector.definition.route
            let guardKind: EnemyKind = sector == .foundry ? .charger : .brute
            var sawGuardKind = false
            var sawShieldedCharger = false
            let crossing = sector == .dock
                ? [Vector2(x: 0, y: 125), Vector2(x: 64, y: 145), Vector2(x: 64, y: 270)]
                : []
            for goal in crossing + [route.cache, route.beacon] {
                for _ in 0..<600 {
                    let delta = BattlePoint(x: goal.x, y: goal.y) - battle.position
                    guard snapshot.result == nil, delta.length >= 6 else { break }
                    battle.step(seconds: frame, movement: delta.normalized().vector)
                    snapshot = battle.snapshot
                    sawGuardKind = sawGuardKind || snapshot.enemies.contains { $0.kind == guardKind && $0.health > 0 }
                    sawShieldedCharger = sawShieldedCharger || snapshot.enemies.contains { $0.kind == .charger && $0.isGuarded }
                }
            }

            XCTAssertTrue(sawGuardKind)
            if sector == .dock { XCTAssertTrue(sawShieldedCharger) }
            let result = try XCTUnwrap(snapshot.result)
            XCTAssertEqual(result.phase, .victory)
            XCTAssertTrue(result.supplementalArena?.isComplete == true)
            XCTAssertTrue(snapshot.enemies.contains { $0.health > 0 })
            XCTAssertGreaterThan(result.kills, 0)
            XCTAssertEqual(snapshot.hud.experienceProgress, 0)
            XCTAssertTrue(snapshot.pickups.isEmpty)
            XCTAssertTrue(result.isPractice)
            XCTAssertEqual(result.level, start.hud.level)
            XCTAssertEqual(result.scrap, 0)
            XCTAssertNil(result.finalTrophy)
            XCTAssertNil(result.operation)
        }
    }
}
