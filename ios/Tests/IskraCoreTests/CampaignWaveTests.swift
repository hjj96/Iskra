import Foundation
import XCTest
@testable import IskraCore

final class CampaignWaveTests: XCTestCase {
    func testNativeCampaignSwitchesToAuthoredPacksWithAMobileActorBudget() {
        let tuning = BattleConfiguration(bossTimeScale: 20, waveIntervalScale: 0.02)
        let battle = Battle(map: .rust, seed: 82, configuration: tuning, armoryEnabled: true)
        battle.time = 180
        battle.runDirector(1)
        let opening = battle.snapshot.enemies.count
        XCTAssertGreaterThan(opening, 4)
        XCTAssertLessThanOrEqual(opening, 44)

        battle.time = 900
        for _ in 0..<4 { battle.runDirector(1) }
        let late = battle.snapshot.enemies.filter { $0.elite == nil }.count
        XCTAssertGreaterThan(late, opening)
        XCTAssertLessThanOrEqual(late, 112)
        XCTAssertTrue(battle.snapshot.enemies.contains { $0.elite != nil })
    }

    func testOpeningMinuteHasOnlySkitterAcrossCampaignMaps() {
        for map in MapID.campaignCases {
            let enemies = (0..<11).map { CampaignWaves.openingEnemy(on: map, elapsed: 59.99, roll: Double($0) / 11) }
            XCTAssertEqual(Set(enemies), [.skitter])
        }
    }

    func testNextTwoOpeningMinutesUseTheAuthoredWeightedPools() {
        XCTAssertEqual(pool(on: .rust, minute: 1, total: 10), [.skitter: 8, .brute: 2])
        XCTAssertEqual(pool(on: .rust, minute: 2, total: 12), [.skitter: 8, .brute: 2, .swarm: 2])
        XCTAssertEqual(pool(on: .cryo, minute: 1, total: 11), [.skitter: 10, .charger: 1])
        XCTAssertEqual(pool(on: .cryo, minute: 2, total: 11), [.skitter: 8, .brute: 1, .charger: 2])
        XCTAssertEqual(pool(on: .neon, minute: 1, total: 11), [.skitter: 10, .gunner: 1])
        XCTAssertEqual(pool(on: .neon, minute: 2, total: 11), [.skitter: 8, .brute: 1, .gunner: 2])
        XCTAssertEqual(pool(on: .orbit, minute: 1, total: 11), [.skitter: 9, .brute: 2])
        XCTAssertEqual(pool(on: .orbit, minute: 2, total: 12), [.skitter: 9, .brute: 2, .shielder: 1])
        XCTAssertEqual(pool(on: .hive, minute: 1, total: 11), [.skitter: 10, .splitter: 1])
        XCTAssertEqual(pool(on: .hive, minute: 2, total: 12), [.skitter: 9, .splitter: 2, .spitter: 1])
        XCTAssertNil(CampaignWaves.openingEnemy(on: .neon, elapsed: 180, roll: 0.5))
    }

    func testEveryCampaignMinuteKeepsItsSourceRateCapAndSectorPhase() {
        let rates = [1.5, 2.6, 3.8, 5, 5.6, 5, 7.5, 10, 11.5, 13.5, 11, 16, 18, 20, 22, 18, 26, 29, 32, 36]
        let caps = [40, 70, 100, 130, 150, 140, 190, 240, 270, 300, 270, 340, 370, 400, 430, 400, 460, 480, 500, 520]
        for map in MapID.campaignCases {
            let waves = (0 ..< 20).map { CampaignWaves.wave(on: map, minute: $0) }
            XCTAssertEqual(waves.map(\.rate), rates)
            XCTAssertEqual(waves.map(\.capacity), caps)
            for start in [3, 6, 9] {
                XCTAssertNotEqual(waves[start - 1].pool, waves[start].pool)
                XCTAssertEqual(waves[start].pool, waves[start + 2].pool)
            }
            XCTAssertTrue(waves[12...].allSatisfy { $0.pool == waves[12].pool })
            XCTAssertEqual(CampaignWaves.wave(on: map, minute: 20).pool, waves[19].pool)
        }
        XCTAssertEqual(CampaignWaves.wave(on: .rust, minute: 6).pool, [.init(.bug, 5), .init(.tank, 5), .init(.kami, 4), .init(.shielder, 1)])
        XCTAssertEqual(CampaignWaves.wave(on: .cryo, minute: 9).pool, [.init(.bug, 4), .init(.tank, 3), .init(.charger, 6), .init(.shielder, 3)])
        XCTAssertEqual(CampaignWaves.wave(on: .neon, minute: 13).eliteRoles, [.gunner, .blinker, .medic, .shielder])
        XCTAssertEqual(CampaignWaves.wave(on: .orbit, minute: 3).pool.last, .init(.wingdrone, 2))
        XCTAssertEqual(CampaignWaves.wave(on: .hive, minute: 19).pool.last, .init(.mini, 1))
        XCTAssertEqual(CampaignWaveRole.medic.kind, .medic)
        XCTAssertEqual(CampaignWaveRole.wingdrone.kind, .wingdrone)
    }

    func testOperationPoolsUseTheOriginalStandardSectorCurves() {
        XCTAssertEqual(CampaignWaves.wave(on: .rust, minute: 2, mode: .standard).pool,
                       [.init(.bug, 7), .init(.tank, 2), .init(.kami, 3)])
        XCTAssertEqual(CampaignWaves.wave(on: .orbit, minute: 2, mode: .standard).pool,
                       [.init(.bug, 8), .init(.tank, 2), .init(.gunner, 2)])
        XCTAssertEqual(CampaignWaves.wave(on: .orbit, minute: 3, mode: .standard).pool.last, .init(.gunner, 2))
        XCTAssertEqual(CampaignWaves.wave(on: .orbit, minute: 7, mode: .standard).pool.first { $0.role == .gunner }, .init(.gunner, 4))
        XCTAssertEqual(CampaignWaves.wave(on: .spillway, minute: 2).pool, [.init(.bug, 9), .init(.tank, 2), .init(.gunner, 2)])
        XCTAssertEqual(CampaignWaves.wave(on: .spillway, minute: 4).pool.first { $0.role == .splitter }, .init(.splitter, 3))
        XCTAssertEqual(CampaignWaves.pressure(on: .spillway, elapsed: 0, bossActive: false, liveCount: 0).rate, 1.5 * 1.27, accuracy: 1e-8)
        XCTAssertEqual(CampaignWaves.sectorContactDamage(on: .spillway), 1.42)
    }

    func testPackSelectionUsesOneRoleAndSourceInclusiveSizes() throws {
        XCTAssertEqual(CampaignWaves.openingEnemy(on: .rust, elapsed: 60, roll: 0.8), .brute)
        XCTAssertEqual(CampaignWaves.enemy(on: .rust, elapsed: 60, roll: 0.8), .skitter)
        XCTAssertNil(CampaignWaves.enemy(on: .rust, elapsed: 60, roll: .nan))

        let skitter = try XCTUnwrap(CampaignWaves.pack(on: .rust, elapsed: 0, roleRoll: 0.8, sizeRoll: 0))
        XCTAssertEqual(skitter, CampaignWavePack(role: .bug, count: 3))
        XCTAssertEqual(CampaignWaves.pack(on: .rust, elapsed: 0, roleRoll: 0, sizeRoll: 1)?.count, 5)
        XCTAssertEqual(CampaignWaves.pack(on: .rust, elapsed: 120, roleRoll: 0.95, sizeRoll: 0.55), CampaignWavePack(role: .kami, count: 3))
        XCTAssertEqual(CampaignWaves.pack(on: .hive, elapsed: 720, roleRoll: 0.99, sizeRoll: 0.55), CampaignWavePack(role: .mini, count: 4))
        XCTAssertEqual(CampaignWaves.pack(on: .neon, elapsed: 60, roleRoll: 0.99, sizeRoll: 0), CampaignWavePack(role: .gunner, count: 1))
    }

    func testRateInterpolationPressureAndCapacityMatchSource() {
        let pressure = CampaignWaves.pressure(on: .cryo, elapsed: 210, threat: 2, alert: 2.5, bossActive: true, liveCount: 20)
        let baseRate = 5.3 * 1.2 * 1.16 * 0.55 * 1.525
        XCTAssertEqual(pressure.rate, baseRate, accuracy: 1e-8)
        XCTAssertEqual(pressure.spawnRate, baseRate * 1.6, accuracy: 1e-8)
        XCTAssertEqual(pressure.liveCap, 130 * 1.10 * 1.18, accuracy: 1e-8)
        XCTAssertEqual(pressure.capacity, 169)
        XCTAssertFalse(CampaignWaves.pressure(on: .rust, elapsed: 4, bossActive: false, liveCount: 0).underfilled)
        XCTAssertTrue(CampaignWaves.pressure(on: .rust, elapsed: 4.001, bossActive: false, liveCount: 0).underfilled)
        XCTAssertEqual(CampaignWaves.pressure(on: .rust, elapsed: 1_199.9, bossActive: false, liveCount: 600).rate, 36)
        XCTAssertEqual(CampaignWaves.pressure(on: .rust, elapsed: 1_200, bossActive: false, liveCount: 600).rate, 38)
        XCTAssertEqual(CampaignWaves.pressure(on: .rust, elapsed: 1_260, bossActive: false, liveCount: 600).rate, 39.5)
        XCTAssertEqual(CampaignWaves.pressure(on: .orbit, elapsed: 1_260, threat: 9, alert: 5, bossActive: false, liveCount: 600).capacity, 600)
    }

    func testDirectorChargesEachPackKeepsFreezeRulesAndOptionallyBoundsNativeCount() {
        var director = CampaignWaveDirector()
        XCTAssertTrue(director.advance(on: .rust, elapsed: 0, seconds: 0.5, liveCount: 0, bossActive: false, random: { 0 }).isEmpty)
        let next = director.advance(on: .rust, elapsed: 0, seconds: 0.2, liveCount: 0, bossActive: false, random: { 0 })
        XCTAssertEqual(next, [CampaignWavePack(role: .bug, count: 3)])
        XCTAssertEqual(director.spawnCredit, -1.95, accuracy: 1e-8)

        var frozen = CampaignWaveDirector()
        let one = frozen.advance(on: .rust, elapsed: 0, seconds: 20, liveCount: 0, bossActive: false, frozen: true, random: { 0.99 })
        XCTAssertEqual(one, [CampaignWavePack(role: .bug, count: 5)])
        XCTAssertEqual(frozen.spawnCredit, -4)

        var bounded = CampaignWaveDirector()
        let capped = bounded.advance(on: .rust, elapsed: 0, seconds: 1, liveCount: 39, bossActive: false, maxLiveActors: 40, random: { 0 })
        XCTAssertEqual(capped, [CampaignWavePack(role: .bug, count: 1)])
        var source = CampaignWaveDirector()
        let uncapped = source.advance(on: .rust, elapsed: 0, seconds: 1, liveCount: 39, bossActive: false, random: { 0 })
        XCTAssertEqual(uncapped, [CampaignWavePack(role: .bug, count: 3)])
        var scaled = CampaignWaveDirector()
        XCTAssertTrue(scaled.advance(on: .rust, elapsed: 0, seconds: 1, liveCount: 0, bossActive: false,
                                     waveIntervalScale: 100, random: { 0 }).isEmpty)
    }

    func testSourceUnitScalingAndAlertProtectTheFirstMinute() {
        let scaling = CampaignWaves.enemyScaling(on: .neon, elapsed: 120, threat: 2, alert: 2, speedRoll: 0.5)
        XCTAssertEqual(scaling.health, 1.8 * 1.3 * (1 + 0.16 + 0.128) * 2, accuracy: 1e-8)
        XCTAssertEqual(scaling.speed, 1.06 * 1.014 * 1.06 * 1.06, accuracy: 1e-8)
        XCTAssertEqual(scaling.contactDamage, 1.07 * 1.1, accuracy: 1e-8)
        XCTAssertEqual(scaling.experience, 1.04 * sqrt(2), accuracy: 1e-8)

        var alert = CampaignWaveAlert()
        alert.recordDamage(500)
        alert.advance(elapsed: 30, seconds: 0.5)
        XCTAssertEqual(alert.damagePerSecond, 1_000 * (1 - exp(-0.5 / 14)), accuracy: 1e-8)
        XCTAssertEqual(alert.multiplier, 1)
        XCTAssertEqual(alert.level, 1)
        for tick in 0 ..< 120 {
            alert.recordDamage(3_000)
            alert.advance(elapsed: 60 + Double(tick) * 0.5, seconds: 0.5)
        }
        XCTAssertGreaterThan(alert.multiplier, 3)
        XCTAssertLessThanOrEqual(alert.multiplier, 5)
        XCTAssertEqual(alert.level, 5)
        let thresholds = [1.249, 1.25, 1.7, 2.3, 3.0]
        XCTAssertEqual(thresholds.map(CampaignWaveAlert.level(at:)), [1, 2, 3, 4, 5])
    }

    func testScheduledAndHighAlertReinforcementsUseSourceGates() {
        XCTAssertEqual(CampaignWaves.events(on: .rust).first,
                       .formation(at: 66, members: [.init(.tank, 0, 124), .init(.tank, -51, 138), .init(.tank, 51, 138)]))
        XCTAssertEqual(CampaignWaves.events(on: .rust, mode: .standard).first, .airRaid(at: 160, pairSize: nil, passes: nil))
        XCTAssertEqual(CampaignWaves.events(on: .orbit).first, .airRaid(at: 104, pairSize: 1, passes: 1))
        XCTAssertEqual(CampaignWaves.events(on: .orbit, mode: .standard).first, .airRaid(at: 140, pairSize: 1, passes: 1))
        XCTAssertEqual(CampaignWaves.events(on: .orbit, mode: .standard, operation: true).first, .ring(at: 215, role: .bug, count: 26))
        XCTAssertTrue(CampaignWaves.events(on: .hive).contains(.rush(at: 690, role: .mini, count: 36)))

        var director = CampaignWaveReinforcementDirector()
        XCTAssertTrue(director.advance(elapsed: 90, seconds: 40, alert: 3, bossActive: true, random: { 0 }).isEmpty)
        XCTAssertEqual(director.advance(elapsed: 121, seconds: 10, alert: 3, bossActive: true, random: { 0 }), [.strike(count: 5)])
        let free = director.advance(elapsed: 122, seconds: 40, alert: 3, bossActive: false, random: { 0 })
        XCTAssertEqual(free, [.elite, .strike(count: 5), .dropPod(count: 7, radius: 120)])
    }

    private func pool(on map: MapID, minute: Int, total: Int) -> [EnemyKind: Int] {
        var counts: [EnemyKind: Int] = [:]
        for index in 0..<total {
            let roll = (Double(index) + 0.5) / Double(total)
            if let enemy = CampaignWaves.openingEnemy(on: map, elapsed: Double(minute * 60), roll: roll) {
                counts[enemy, default: 0] += 1
            }
        }
        return counts
    }
}
