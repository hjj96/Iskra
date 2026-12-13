import XCTest
@testable import IskraCore

final class CampaignRelayTests: XCTestCase {
    func testSpawnWaitsSeventySecondsAndRetriesWhenTheFieldIsBlocked() throws {
        var relay = CampaignRelay()
        var placementAttempts = 0
        advance(&relay, by: 69, elapsed: 69) { _ in
            placementAttempts += 1
            return true
        }
        XCTAssertNil(relay.station)
        XCTAssertEqual(placementAttempts, 0)
        advance(&relay, by: 1, elapsed: 70) { _ in
            placementAttempts += 1
            return false
        }
        XCTAssertNil(relay.station)
        XCTAssertEqual(placementAttempts, 12)
        XCTAssertEqual(relay.spawnDelay, 3)
        advance(&relay, by: 2, elapsed: 72)
        XCTAssertNil(relay.station)
        advance(&relay, by: 1, elapsed: 73)
        let station = try XCTUnwrap(relay.station)
        XCTAssertEqual(station.position, BattlePoint(x: 400, y: 0))
        XCTAssertEqual(station.reward, .strike)
        XCTAssertEqual(station.phase, .idle)
        XCTAssertEqual(station.snapshot.remaining, 42)
        XCTAssertEqual(relay.spawnDelay, 75)
    }

    func testSpawnDefersSixSecondsDuringABossOrTheEndOfAStandardRun() {
        var relay = CampaignRelay()
        advance(&relay, by: 70, elapsed: 70, hasBoss: true)
        XCTAssertNil(relay.station)
        XCTAssertEqual(relay.spawnDelay, 6)
        advance(&relay, by: 6, elapsed: 1_161)
        XCTAssertNil(relay.station)
        XCTAssertEqual(relay.spawnDelay, 6)
        advance(&relay, by: 6, elapsed: 1_160)
        XCTAssertNotNil(relay.station)
    }

    func testLeavingTheCircleDecaysCaptureAndPausesDefenders() throws {
        var relay = seeded(.repair)
        let start = advance(&relay, by: 1.2, elapsed: 240)
        XCTAssertEqual(start, [.defenders(at: .zero, count: 4)])
        XCTAssertEqual(relay.station?.phase, .capturing)
        XCTAssertEqual(try XCTUnwrap(relay.station?.progress), 1.2 / 5.5, accuracy: 1e-8)
        let away = BattlePoint(x: 84, y: 0)
        XCTAssertTrue(advance(&relay, by: 1.6, elapsed: 241.6, position: away).isEmpty)
        XCTAssertEqual(relay.station?.phase, .idle)
        XCTAssertEqual(try XCTUnwrap(relay.station?.progress), 1.2 / 5.5 - 0.1, accuracy: 1e-8)
        XCTAssertTrue(advance(&relay, by: 1.5, elapsed: 243.1).isEmpty)
        XCTAssertEqual(advance(&relay, by: 0.5, elapsed: 243.6), [.defenders(at: .zero, count: 4)])
    }

    func testStationCanFinishAfterItsTimeoutOnlyWhilePilotIsInTheCircle() throws {
        var expired = seeded(.strike)
        advance(&expired, by: 41.99, elapsed: 110, position: BattlePoint(x: 84, y: 0))
        XCTAssertEqual(expired.station?.phase, .idle)
        advance(&expired, by: 0.02, elapsed: 110.02, position: BattlePoint(x: 84, y: 0))
        XCTAssertEqual(expired.station?.phase, .offline)
        advance(&expired, by: 1.21, elapsed: 111.23)
        XCTAssertNil(expired.station)
        XCTAssertEqual(expired.capturedCount, 0)

        var captured = seeded(.cache)
        captured.station?.age = 41
        let events = advance(&captured, by: 5.5, elapsed: 116.5, hasBoss: true)
        XCTAssertTrue(events.contains(.captured(at: .zero, reward: .cache)))
        XCTAssertEqual(captured.station?.phase, .captured)
        XCTAssertEqual(captured.capturedCount, 1)
        advance(&captured, by: 3.01, elapsed: 119.51)
        XCTAssertNil(captured.station)
        XCTAssertEqual(captured.capturedCount, 1)
    }

    func testWeightingRespondsToDamageAndActiveOverdrive() {
        XCTAssertEqual(CampaignRelayReward.roll(healthFraction: 1, overdriveActive: false, using: 0), .strike)
        XCTAssertEqual(CampaignRelayReward.roll(healthFraction: 0.4, overdriveActive: false, using: 0.35), .repair)
        XCTAssertEqual(CampaignRelayReward.roll(healthFraction: 1, overdriveActive: false, using: 0.35), .overdrive)
        XCTAssertEqual(CampaignRelayReward.roll(healthFraction: 1, overdriveActive: true, using: 0.46), .surge)
        XCTAssertEqual(CampaignRelayReward.roll(healthFraction: 1, overdriveActive: false, using: 0.99), .cache)
    }

    func testHoldSpawnsRealDefendersAroundTheStationWithTheCurrentWaveKinds() throws {
        let battle = Battle(seed: 2)
        battle.time = 480
        battle.campaignRelay = seeded(.cache)
        battle.advanceCampaignRelay(1.2)
        XCTAssertEqual(battle.units.count, 5)
        let wave = CampaignWaves.wave(on: .rust, minute: CampaignWaves.minute(480))
        let allowedKinds = Set(wave.pool.map(\.kind))
        for defender in battle.units {
            XCTAssertTrue(allowedKinds.contains(try XCTUnwrap(defender.kind)))
            XCTAssertTrue((250...320).contains(defender.position.length))
        }
        battle.position = BattlePoint(x: -200, y: 0)
        battle.advanceCampaignRelay(2)
        XCTAssertEqual(battle.units.count, 5)
    }

    func testCapturePullsNearbyExperienceAndAnOrbitalStrikeHitsOnlyOnce() throws {
        let battle = Battle(seed: 2)
        battle.campaignRelay = seeded(.strike)
        battle.loot = [
            Loot(id: 100, kind: .experience, value: 1, position: BattlePoint(x: 649, y: 0)),
            Loot(id: 101, kind: .experience, value: 1, position: BattlePoint(x: 650, y: 0)),
            Loot(id: 102, kind: .repair, value: 1, position: .zero)
        ]
        battle.units = [
            actor(110, .skitter, at: 30),
            actor(111, .skitter, boss: .hammer, at: 50),
            actor(112, .skitter, at: 350)
        ]
        capture(battle)
        XCTAssertEqual(battle.loot.map(\.pulled), [true, false, false])
        XCTAssertEqual(battle.snapshot.relay?.strike?.hasImpacted, false)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.time += 0.54
        battle.advanceCampaignRelay(0.54)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.time += 0.01
        battle.advanceCampaignRelay(0.01)
        XCTAssertEqual(battle.snapshot.relay?.strike?.hasImpacted, true)
        XCTAssertLessThanOrEqual(battle.units[0].health, 0)
        XCTAssertEqual(battle.units[1].health, 94, accuracy: 1e-8)
        XCTAssertEqual(battle.units[2].health, 100)
        battle.time += 0.4
        battle.advanceCampaignRelay(0.4)
        XCTAssertEqual(battle.units[1].health, 94, accuracy: 1e-8)
    }

    func testRepairOverdriveAndScrapApplyImmediately() {
        let repair = Battle(seed: 2)
        repair.health = 0.25 * repair.maxHealth
        repair.campaignRelay = seeded(.repair)
        capture(repair)
        XCTAssertEqual(repair.health, 0.65 * repair.maxHealth, accuracy: 1e-8)

        let charge = Battle(seed: 2)
        charge.campaignRelay = seeded(.overdrive)
        capture(charge)
        XCTAssertEqual(charge.snapshot.hud.overdriveProgress, 0.60, accuracy: 1e-8)
        charge.overdriveRemaining = 3
        charge.applyRelayPlayerReward(.overdrive)
        charge.overdriveRemaining = 0
        XCTAssertEqual(charge.snapshot.hud.overdriveProgress, 0.60, accuracy: 1e-8)

        let cache = Battle(map: .cryo, seed: 2)
        cache.campaignRelay = seeded(.cache)
        cache.time = 60.2
        capture(cache)
        XCTAssertEqual(cache.snapshot.hud.scrap, 51)
        cache.withdraw()
        XCTAssertEqual(cache.snapshot.result?.relaysCaptured, 1)
        XCTAssertEqual(cache.snapshot.result?.scrap, 51)
    }

    func testSurgeMultipliesActualWeaponHitsForThirtySeconds() throws {
        let battle = Battle(seed: 2)
        battle.campaignRelay = seeded(.surge)
        battle.units = [actor(100, .skitter, at: 20)]
        capture(battle)
        XCTAssertEqual(battle.snapshot.relaySurgeRemaining, 30, accuracy: 1e-8)
        battle.damageUnit(at: 0, amount: 20)
        XCTAssertEqual(battle.units[0].health, 75)
        battle.damageUnit(at: 0, amount: 20, relayAmplified: false)
        XCTAssertEqual(battle.units[0].health, 55)
        battle.time += 30
        battle.damageUnit(at: 0, amount: 20)
        XCTAssertEqual(battle.units[0].health, 35)
        XCTAssertEqual(battle.snapshot.relaySurgeRemaining, 0)
    }

    func testOperationDoesNotBankRelayScrapAndSandboxNeverSpawnsStations() {
        let operation = Battle(seed: 3, startingOperation: .distributor)
        operation.campaignRelay = seeded(.cache)
        capture(operation)
        XCTAssertGreaterThan(operation.snapshot.hud.scrap, 0)
        operation.withdraw()
        XCTAssertEqual(operation.snapshot.result?.scrap, 0)
        XCTAssertEqual(operation.snapshot.result?.relaysCaptured, 1)

        let sandbox = Battle(seed: 4, configuration: BattleConfiguration(waveIntervalScale: 1_000), sandbox: true)
        for _ in 0..<4_261 { sandbox.step(seconds: 1.0 / 60, movement: .zero) }
        XCTAssertNil(sandbox.snapshot.relay)
        XCTAssertEqual(sandbox.campaignRelay.spawnDelay, 70)
    }

    func testBattleSpawnsAReachableRelayOutsideTheProtectedDeploymentRoute() throws {
        let battle = Battle(seed: 12, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        XCTAssertFalse(battle.relaySiteIsClear(BattlePoint(x: 30, y: 410)))
        XCTAssertFalse(battle.relaySiteIsClear(BattlePoint(x: 900, y: 200)))
        for _ in 0..<4_201 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        let station = try XCTUnwrap(battle.snapshot.relay)
        let distance = hypot(station.position.x, station.position.y)
        XCTAssertTrue((400...540).contains(distance))
        XCTAssertTrue(battle.relaySiteIsClear(BattlePoint(x: station.position.x, y: station.position.y)))
    }

    private func seeded(_ reward: CampaignRelayReward) -> CampaignRelay {
        var relay = CampaignRelay()
        relay.station = CampaignRelay.Station(id: 99, position: .zero, reward: reward)
        return relay
    }

    private func capture(_ battle: Battle) {
        battle.time += 5.5
        battle.advanceCampaignRelay(5.5)
    }

    private func actor(_ id: Int, _ kind: EnemyKind, boss: BossID? = nil, at distance: Double) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: boss == nil ? kind : nil, boss: boss, maxHealth: 100, speed: 0, radius: 9, damage: 0,
                       position: BattlePoint(x: distance, y: 0), health: 100, shotCooldown: 10)
    }

    @discardableResult
    private func advance(_ relay: inout CampaignRelay, by dt: Double, elapsed: Double, position: BattlePoint = .zero,
                         hasBoss: Bool = false, canPlace: (BattlePoint) -> Bool = { _ in true }) -> [CampaignRelayEvent] {
        relay.advance(dt: dt, elapsed: elapsed, position: position, hasBoss: hasBoss, healthFraction: 1, overdriveActive: false,
                      random: { 0 }, issueID: { 99 }, canPlace: canPlace)
    }
}
