import XCTest
@testable import IskraCore

final class ArachnaGaitTests: XCTestCase {
    private let frame = 1.0 / 60

    func testEveryCampaignSpiderUsesItsActorClockAndFacesPlayerDuringWalk() throws {
        for map in [MapID.cryo, .neon, .orbit, .hive] {
            let battle = encounter(on: map)
            step(battle, frames: 10)
            let boss = try actor(in: battle)
            let gait = try XCTUnwrap(boss.arachnaGait)
            XCTAssertNotEqual(boss.position, .zero, map.rawValue)
            XCTAssertEqual(gait.phase, 10 * frame * 7, accuracy: 1e-8, map.rawValue)
            XCTAssertEqual(gait.weight, 1 - exp(-19 * 10 * frame), accuracy: 1e-8, map.rawValue)
            XCTAssertEqual(gait.heading, atan2(battle.position.y - boss.position.y, battle.position.x - boss.position.x),
                           accuracy: 1e-8, map.rawValue)
            XCTAssertFalse(gait.isFrozen)
        }
    }

    func testBlockedSpiderSettlesAndPhaseTransitionsSuppressWalkingPose() throws {
        let battle = Battle(map: .neon, seed: 39, configuration: configuration, armoryEnabled: true)
        battle.position = BattlePoint(x: 540, y: -140)
        battle.deployBoss(.arachna, expeditionEntry: .zero)
        XCTAssertNil(try actor(in: battle).arachnaGait)
        step(battle, frames: 148)
        let walking = try XCTUnwrap(actor(in: battle).arachnaGait)
        XCTAssertGreaterThan(walking.weight, 0.95)
        XCTAssertEqual(walking.phase, 148 * frame * 7, accuracy: 1e-8)

        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == .arachna })
        let limit = Battle.halfArena - battle.units[index].radius
        let corner = BattlePoint(x: limit, y: limit)
        battle.units[index].position = corner
        battle.position = corner - BattlePoint(x: 42, y: 42)
        step(battle, frames: 22)
        let blocked = try actor(in: battle)
        let settled = try XCTUnwrap(blocked.arachnaGait)
        XCTAssertEqual(blocked.position, corner.vector)
        XCTAssertLessThan(settled.weight, 0.002)
        XCTAssertEqual(settled.phase - walking.phase, 22 * frame * 7, accuracy: 1e-8)

        battle.units[index].health = battle.units[index].maxHealth * 0.60
        step(battle)
        XCTAssertEqual(battle.snapshot.hud.bossTransition?.kind, .reconfigure)
        XCTAssertNil(try actor(in: battle).arachnaGait)
    }

    func testFieldFreezeSettlesFeetWhileEnemyClockKeepsRunningUntilThaw() throws {
        let battle = encounter(on: .orbit)
        step(battle, frames: 10)
        let walking = try XCTUnwrap(actor(in: battle).arachnaGait)
        XCTAssertGreaterThan(walking.weight, 0.95)
        battle.drop(.freeze, at: battle.position, value: 0.6)
        step(battle)
        let first = try actor(in: battle)
        let frozen = try XCTUnwrap(first.arachnaGait)
        XCTAssertTrue(frozen.isFrozen)
        XCTAssertEqual(frozen.weight, 0)
        battle.position = BattlePoint(x: battle.position.x, y: battle.position.y + 120)
        step(battle, frames: 15)
        let still = try actor(in: battle)
        let gait = try XCTUnwrap(still.arachnaGait)
        XCTAssertEqual(still.position, first.position)
        XCTAssertTrue(gait.isFrozen)
        XCTAssertEqual(gait.weight, 0)
        XCTAssertEqual(gait.heading, frozen.heading)
        XCTAssertEqual(gait.phase - frozen.phase, 15 * frame * 7, accuracy: 1e-8)

        step(battle, frames: 26)
        let moving = try actor(in: battle)
        let thawed = try XCTUnwrap(moving.arachnaGait)
        XCTAssertFalse(thawed.isFrozen)
        XCTAssertGreaterThan(thawed.weight, 0)
        XCTAssertNotEqual(moving.position, still.position)
    }

    func testSignatureRecoveryAndOrdinaryAirbornePoseHideWalkingGait() throws {
        let signature = encounter(on: .hive)
        step(signature, frames: 10)
        XCTAssertNotNil(try actor(in: signature).arachnaGait)
        signature.position = BattlePoint(x: 220, y: -30)
        step(signature)
        XCTAssertEqual(signature.snapshot.bossPose?.stage, .wind)
        XCTAssertNil(try actor(in: signature).arachnaGait)
        signature.position = BattlePoint(x: 540, y: -140)
        for _ in 0..<300 where signature.snapshot.bossPose?.stage != .recover { step(signature) }
        XCTAssertEqual(signature.snapshot.bossPose?.stage, .recover)
        XCTAssertNil(try actor(in: signature).arachnaGait)

        let orbit = encounter(on: .orbit)
        for _ in 0..<1200 where orbit.snapshot.bossPose?.variant != .matriarchLeap
            || (orbit.snapshot.bossPose?.lift ?? 0) <= 0 { step(orbit) }
        XCTAssertEqual(orbit.snapshot.bossPose?.variant, .matriarchLeap)
        XCTAssertGreaterThan(orbit.snapshot.bossPose?.lift ?? 0, 0)
        XCTAssertNil(try actor(in: orbit).arachnaGait)
    }

    private var configuration: BattleConfiguration {
        BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)
    }

    private func encounter(on map: MapID) -> Battle {
        let battle = Battle(map: map, seed: 39, configuration: configuration)
        battle.position = BattlePoint(x: 540, y: -140)
        let boss = map.bossDefinition(.arachna)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .arachna, maxHealth: 1000, speed: boss.moveSpeed,
                                      radius: boss.radius, damage: 0, position: .zero, health: 1000, shotCooldown: 0)]
        return battle
    }

    private func actor(in battle: Battle) throws -> EnemyState {
        try XCTUnwrap(battle.snapshot.enemies.first { $0.boss == .arachna })
    }

    private func step(_ battle: Battle, frames: Int = 1) {
        for _ in 0..<frames { battle.step(seconds: frame, movement: .zero) }
    }
}
