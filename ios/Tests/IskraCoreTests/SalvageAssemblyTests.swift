import Foundation
import XCTest
@testable import IskraCore

final class SalvageAssemblyTests: XCTestCase {
    func testModuleKillFinishesFormBeforeOfferingEveryDriveAndStorageOption() throws {
        // Leave the first boss just above zero HP at the first level. Only recorded inputs
        // are used, so each checkpoint rebuilds the actual impact and the remaining form.
        // The coiled body intercepts shots, so its first upgrade needs a different
        // seed. Keep the old recording too, including a re-save mid-transformation.
        for (map, seed, scale, legacy) in [
            (MapID.rust, UInt64(1), 0.027315, false),
            (.cryo, 3, 0.007674, true),
            (.cryo, 4, 0.046219, false),
            (.hive, 2, 0.014494, false)
        ] {
            let battle = try startAssembly(map: map, seed: seed, scale: scale, legacy: legacy)
            let time = battle.snapshot.hud.elapsed
            for _ in 0..<2 { battle.step(seconds: 1, movement: .zero) }
            XCTAssertEqual(battle.snapshot.hud.bossesDefeated, 1)
            XCTAssertTrue(try XCTUnwrap(battle.snapshot.chassisAssembly).hasCommitted)
            XCTAssertFalse(battle.snapshot.bossSalvagePending)
            XCTAssertFalse(battle.installHammerDrive(.legs))
            XCTAssertFalse(battle.installSnakeDrive(.back))
            XCTAssertFalse(battle.installSpiderDrive(.legs))
            XCTAssertFalse(battle.storeSnakeDrive())
            XCTAssertFalse(battle.storeSpiderDrive())

            let assembling = try restore(battle)
            assembling.step(seconds: 1, movement: .zero)
            XCTAssertEqual(assembling.snapshot.chassisAssembly?.kind, .form)
            XCTAssertFalse(assembling.snapshot.bossSalvagePending)
            let pending = try restore(assembling)
            for _ in 0..<4 { pending.step(seconds: 1, movement: .init(x: 1), dash: true, overdrive: true) }
            let state = pending.snapshot
            XCTAssertEqual(state.chassisAssemblyCommit?.kind, .form)
            XCTAssertNil(state.chassisAssembly)
            XCTAssertTrue(state.bossSalvagePending)
            XCTAssertEqual(state.phase, .playing)
            XCTAssertEqual(state.playerPosition, battle.snapshot.playerPosition)
            XCTAssertEqual(state.dashCharges, battle.snapshot.dashCharges)
            XCTAssertEqual(state.hud.elapsed, time)
            XCTAssertEqual(state.pickups.filter { $0.kind == .trophy }.count, 1)
            let origin = state.hammerSalvageOrigin ?? state.snakeSalvageOrigin ?? state.spiderSalvageOrigin
            XCTAssertEqual(origin, state.pickups.first { $0.kind == .trophy }?.position)

            switch map {
            case .rust:
                for mount in BossSalvageMount.allCases {
                    let build = try claim(pending) { $0.installHammerDrive(mount) }
                    XCTAssertEqual(build.hammerDrive, mount)
                }
            case .cryo:
                for mount in SnakeSalvageMount.allCases {
                    let build = try claim(pending) { $0.installSnakeDrive(mount) }
                    XCTAssertEqual(build.snakeDrive, mount)
                }
                XCTAssertEqual(try claim(pending) { $0.storeSnakeDrive() }, state.chassis)
            case .hive:
                for mount in SpiderSalvageMount.allCases {
                    let build = try claim(pending) { $0.installSpiderDrive(mount) }
                    XCTAssertEqual(build.spiderDrive, mount)
                }
                XCTAssertEqual(try claim(pending) { $0.storeSpiderDrive() }, state.chassis)
            default: XCTFail("Unexpected fixture")
            }
        }
    }

    func testPreviouslyFrozenCheckpointReplaysTheWaitThenFinishesAssembly() throws {
        let battle = try startAssembly(map: .rust, seed: 1, scale: 0.027315)
        // A fixed-duration packet is four bytes: tag, flags and a little-endian tick count.
        // Simulate the old journal's last packet with the original tick tag (zero).
        battle.replaysLegacySalvageTiming = true
        for _ in 0..<240 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        XCTAssertTrue(battle.snapshot.hammerSalvagePending)
        let blocked = try XCTUnwrap(battle.snapshot.chassisAssembly)
        let data = try JSONEncoder().encode(XCTUnwrap(battle.makeCheckpoint()))
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var timeline = try XCTUnwrap(Data(base64Encoded: XCTUnwrap(archive["timeline"] as? String)))
        timeline[timeline.count - 4] = 0
        archive["timeline"] = timeline.base64EncodedString()
        let saved = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONSerialization.data(withJSONObject: archive))
        let resumed = try saved.restore()
        XCTAssertEqual(resumed.snapshot.chassisAssembly, blocked)
        XCTAssertFalse(resumed.snapshot.bossSalvagePending)
        for _ in 0..<4 { resumed.step(seconds: 1, movement: .zero) }
        XCTAssertTrue(resumed.snapshot.hammerSalvagePending)
        XCTAssertNil(resumed.snapshot.chassisAssembly)
        XCTAssertTrue(try restore(resumed).installHammerDrive(.legs))
    }

    func testSecondLevelWaitsForDriveWithoutAdvancingCombat() throws {
        let config = BattleConfiguration(bossTimeScale: 1_000, waveIntervalScale: 1_000,
                                         offersHammerSalvage: true, offersSnakeSalvage: true, offersSpiderSalvage: true)
        for map in [MapID.rust, .cryo, .hive] {
            let battle = Battle(map: map, seed: 72, configuration: config, armoryEnabled: true, startingChassis: try nearFirstForm())
            battle.drop(.experience, at: .zero, value: 30)
            battle.step(seconds: 1.0 / 60, movement: .zero)
            XCTAssertEqual(battle.snapshot.hud.level, 3)
            try chooseModule(battle)
            let time = battle.snapshot.hud.elapsed
            // Outside the module impact, inside the form impact.
            let boss = try XCTUnwrap(map.data.bosses.first)
            battle.deployBoss(boss, campaignEntry: .init(x: 280, y: 0))
            let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == boss })
            battle.units[index].health = 0.01
            battle.units[index].phaseUntil = 0
            battle.setChassisAssemblyReducedMotion(true)
            battle.step(seconds: 1, movement: .zero)
            XCTAssertEqual(battle.snapshot.hud.bossesDefeated, 0)
            battle.step(seconds: 1, movement: .zero)
            XCTAssertTrue(battle.snapshot.bossSalvagePending)
            XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)
            switch boss {
            case .hammer: XCTAssertTrue(battle.installHammerDrive(.arms))
            case .serpent: XCTAssertTrue(battle.storeSnakeDrive())
            case .arachna: XCTAssertTrue(battle.storeSpiderDrive())
            default: XCTFail("Unexpected fixture")
            }
            XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
            XCTAssertFalse(battle.snapshot.armoryChoices.isEmpty)
            XCTAssertEqual(battle.snapshot.hud.elapsed, time)
        }
    }

    private func claim(_ pending: Battle, action: (Battle) -> Bool) throws -> ChassisBuild {
        let battle = try restore(pending)
        XCTAssertTrue(action(battle))
        XCTAssertFalse(action(battle))
        XCTAssertFalse(battle.snapshot.bossSalvagePending)
        XCTAssertEqual(battle.snapshot.pickups, pending.snapshot.pickups)
        let fitted = try restore(battle)
        fitted.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertGreaterThan(fitted.snapshot.hud.elapsed, pending.snapshot.hud.elapsed)
        XCTAssertEqual(fitted.snapshot.hud.bossesDefeated, 1)
        XCTAssertFalse(fitted.snapshot.bossSalvagePending)
        return try XCTUnwrap(fitted.snapshot.chassis)
    }

    private func restore(_ battle: Battle) throws -> Battle {
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        let restored = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(checkpoint)).restore()
        XCTAssertEqual(restored.snapshot, battle.snapshot)
        return restored
    }

    private func nearFirstForm() throws -> ChassisBuild {
        let parts = try [ChassisPart.head, .legs, .back].map { try XCTUnwrap(ChassisModule(part: $0, rank: 1)) }
        return try XCTUnwrap(ChassisBuild(modules: parts))
    }

    private func chooseModule(_ battle: Battle) throws {
        battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first {
            if case .module = $0.kind { return true }
            return false
        }))
        XCTAssertNotNil(battle.snapshot.chassisAssembly)
    }

    private func startAssembly(map: MapID, seed: UInt64, scale: Double, legacy: Bool = false) throws -> Battle {
        var config = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: scale, waveIntervalScale: 0.25,
                                         offersHammerSalvage: true, offersSnakeSalvage: true, offersSpiderSalvage: true)
        if legacy { config = try config.beforeCoiledSerpent() }
        let setup = BattleCheckpoint.Setup(map: map, robot: .iskra, seed: seed, configuration: config,
                                           permanentUpgrades: .init(upgrades: [.magnet: 5, .growth: 5]),
                                           startingChassis: try nearFirstForm())
        let battle = setup.makeBattle(runID: UUID())
        for _ in 0..<150 {
            let state = battle.snapshot
            if state.phase == .choosingUpgrade { break }
            let position = state.playerPosition
            func distance(_ point: Vector2) -> Double { hypot(point.x - position.x, point.y - position.y) }
            let target = state.pickups.filter { $0.kind == .experience }
                .min { distance($0.position) < distance($1.position) }?.position
                ?? state.enemies.first { $0.boss != nil }?.position ?? .zero
            let length = max(1, distance(target))
            battle.step(seconds: 0.1, movement: .init(x: (target.x - position.x) / length, y: (target.y - position.y) / length))
        }
        XCTAssertEqual(battle.snapshot.hud.boss, map.data.bosses.first)
        try chooseModule(battle)
        return battle
    }
}
