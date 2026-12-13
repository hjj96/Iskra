@testable import IskraCore
import XCTest

final class RustBossCombatTests: XCTestCase {
    private let frame = 1.0 / 60
    private let origin = BattlePoint(x: -170, y: 0)

    func testBaseSeriesHaveSourcePhaseCountsAndIntervals() throws {
        for phase in 1...3 {
            let shutters = plan(.shutters, phase: phase)
            XCTAssertEqual(shutters.program.beats.count, phase)
            XCTAssertEqual(shutters.warning, [1.15, 1.10, 1.05][phase - 1])
            XCTAssertEqual(shutters.program.interval, shutters.warning)
            XCTAssertEqual(shutters.program.impactDuration, 0.62)
            XCTAssertEqual(shutters.recovery, 1.65)
            for (pass, beat) in shutters.program.beats.enumerated() {
                let shape = try XCTUnwrap(beat.first).shape
                let center = try XCTUnwrap(RustBossCombat.shutterCenter(shape))
                XCTAssertEqual(center, BattlePoint(x: pass == 1 ? 128 : 0, y: 0))
                XCTAssertFalse(shape.contains(BattlePoint(x: 64, y: 0)))
            }

            let pulses = plan(.pulseVolley, phase: phase)
            XCTAssertEqual(pulses.program.beats.count, phase)
            XCTAssertEqual(pulses.warning, [0.98, 0.89, 0.80][phase - 1])
            XCTAssertEqual(pulses.program.interval, pulses.warning)
            XCTAssertEqual(pulses.program.impactDuration, 0.22)
            XCTAssertEqual(pulses.recovery, 1.35)
            for beat in pulses.program.beats {
                let mark = try XCTUnwrap(beat.first)
                XCTAssertNil(mark.field)
                guard case .lane(let start, let end, let width) = mark.shape else { return XCTFail("Expected pulse lane") }
                XCTAssertEqual((start - origin).length, 26, accuracy: 1e-8)
                XCTAssertEqual((end - start).length, 360, accuracy: 1e-8)
                XCTAssertEqual(width, 48)
            }
            let seam = plan(.hotSeam, phase: phase)
            let field = try XCTUnwrap(seam.program.beats.first?.first?.field)
            XCTAssertEqual(field.duration, 2.45 + Double(phase) * 0.30)
            XCTAssertEqual(field.kind, .hotSeam)
        }
    }

    func testRustSignatureClockPausesDuringSignatureAndBaseAttacksInterleave() {
        var cycle = RustBossCycle(boss: .dockkeeper, phase: 3)
        XCTAssertEqual(cycle.advance(1, phase: 3, active: nil, distance: 170, startAllowed: true)?.0, .hook)
        XCTAssertNil(cycle.advance(3, phase: 3, active: .hook, distance: 170, startAllowed: true))
        XCTAssertEqual(cycle.signatureTime, 11.6)
        XCTAssertEqual(cycle.advance(1.5, phase: 3, active: nil, distance: 170, startAllowed: true)?.0, .shutters)
        XCTAssertNil(cycle.advance(5.01, phase: 3, active: .shutters, distance: 170, startAllowed: true))
        XCTAssertEqual(cycle.signatureTime, 5.09, accuracy: 1e-8)
        XCTAssertEqual(cycle.baseTime, 2.65 * 0.72, accuracy: 1e-8)
    }

    func testDockkeeperClosesLockedPanelsAndOpensAfterTheThird() throws {
        let battle = encounter(.dockkeeper, phase: 3)
        for beat in 1...3 {
            advance(battle) { $0.hud.bossCue?.title == "Сборочные створки" && $0.hud.bossCue?.beat == beat }
            let warned = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .shutter })
            guard case .lane(let start, let end, _) = warned.shape else { return XCTFail("Expected shutter panel") }
            battle.position = BattlePoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            let before = battle.position
            battle.immunity = 0
            let priorHealth = battle.health
            advance(battle) { $0.telegraphs.contains { $0.id == warned.id && $0.isActive } }
            XCTAssertEqual(battle.health, priorHealth - 19.8, accuracy: 1e-8)
            XCTAssertGreaterThan((battle.position - before).length, 52)
            XCTAssertFalse(battle.snapshot.enemies.contains { $0.boss == .dockkeeper && $0.isVulnerable })
        }
        advance(battle) { $0.enemies.contains { $0.boss == .dockkeeper && $0.isVulnerable } }
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Атакуйте · +30% урона")
    }

    func testWardenLoadsOneHotSeamThenTelegraphsEachPulse() throws {
        let battle = encounter(.warden, phase: 3)
        advance(battle) { $0.telegraphs.contains { $0.kind == .hotSeam && $0.isActive } }
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .hotSeam && $0.isActive })

        var bearings = [Double]()
        for beat in 1...3 {
            advance(battle) { $0.hud.bossCue?.title == "Серия разрядов" && $0.hud.bossCue?.beat == beat }
            XCTAssertFalse(battle.snapshot.enemies.contains { $0.boss == .warden && $0.isVulnerable })
            let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .attack && !$0.isActive })
            guard case .lane(let start, let end, _) = warning.shape else { return XCTFail("Expected pulse lane") }
            let bearing = atan2(end.y - start.y, end.x - start.x)
            let pose = try XCTUnwrap(battle.snapshot.bossPose)
            XCTAssertEqual(try XCTUnwrap(pose.wardenAim), bearing, accuracy: 1e-8)
            XCTAssertEqual(pose.wardenOpening, 0)
            bearings.append(bearing)
            let sideways = BattlePoint(x: start.y - end.y, y: end.x - start.x).normalized()
            battle.position = BattlePoint(x: start.x, y: start.y) + sideways * 34
            let priorHealth = battle.health
            advance(battle) { $0.telegraphs.contains { $0.id == warning.id && $0.isActive } }
            XCTAssertEqual(battle.health, priorHealth)
        }
        XCTAssertEqual(bearings[0] - bearings[1], 0.48, accuracy: 1e-8)
        XCTAssertEqual(bearings[1] - bearings[2], 0.48, accuracy: 1e-8)
        advance(battle) { $0.enemies.contains { $0.boss == .warden && $0.isVulnerable } }
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Атакуйте · +30% урона")
        advance(battle) { $0.bossPose?.wardenOpening == 1 }
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.bossPose?.wardenOpening, 1)
    }

    func testHiveChangesGridAndReleasesARealSpiralAndCharge() throws {
        let earlier = plan(.hiveGrid, phase: 1)
        let later = plan(.hiveGrid, phase: 2)
        XCTAssertEqual(earlier.program.beats.map(\.count), [3, 4])
        XCTAssertEqual(later.program.beats.map(\.count), [3, 4])
        guard case .safe(let first, _) = earlier.program.beats[0][2].shape,
              case .safe(let second, _) = later.program.beats[0][2].shape else { return XCTFail("Expected safe grid cells") }
        XCTAssertEqual(first.y, -second.y)
        XCTAssertEqual(plan(.hiveSpiral, phase: 1).program.beats[0].count, 2)
        XCTAssertEqual(plan(.hiveSpiral, phase: 2).program.beats[0].count, 3)

        let battle = encounter(.hive, phase: 3)
        advance(battle) { $0.hud.bossCue?.beat == 2 }
        guard let safe = battle.snapshot.telegraphs.first(where: { if case .safe = $0.shape { true } else { false } }),
              case .safe(let center, _) = safe.shape else { return XCTFail("Expected the locked second grid cell") }
        battle.position = BattlePoint(x: center.x, y: center.y)
        advance(battle) { $0.hud.bossCue?.hint == "Атакуйте · +45% урона" }
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Атакуйте · +45% урона")
        advance(battle) { $0.projectiles.contains { $0.hostileVisual == .hiveShell } }
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.hostileVisual == .hiveShell }.count, 3)

        advance(battle) { $0.hud.bossCue?.title == "Люки раскрываются" }
        let windup = battle.snapshot
        XCTAssertEqual(windup.bossPose?.variant, .launch)
        XCTAssertEqual(windup.bossPose?.stage, .wind)
        let outlets = windup.telegraphs.compactMap { mark -> Vector2? in
            guard mark.kind == .support, !mark.isActive, case .circle(let center, _) = mark.shape else { return nil }
            return center
        }
        XCTAssertEqual(outlets.count, 6)
        XCTAssertFalse(windup.visualEvents.contains { $0.kind == .rustHiveBayDeparture })
        advance(battle) { $0.bossPose?.stage == .active }
        let opened = battle.snapshot
        XCTAssertFalse(opened.visualEvents.contains { $0.kind == .rustHiveBayDeparture })
        var lastDepartureID = -1
        for (index, outlet) in outlets.enumerated() {
            advance(battle) { $0.enemies.filter { $0.kind == .wingdrone }.count == index + 1 }
            let release = battle.snapshot
            let drone = try XCTUnwrap(release.enemies.last { $0.kind == .wingdrone })
            let departures = release.visualEvents.filter { $0.kind == .rustHiveBayDeparture && $0.id > lastDepartureID }
            XCTAssertEqual(departures.count, 1)
            let departure = try XCTUnwrap(departures.first)
            lastDepartureID = departure.id
            XCTAssertEqual(departure.position, drone.position)
            XCTAssertEqual(departure.position, outlet)
            XCTAssertEqual(departure.heading, drone.heading)
            XCTAssertEqual(departure.radius, BossID.hive.data.radius)
            XCTAssertEqual(departure.time - opened.visualTime, 0.14 + 0.18 * Double(index), accuracy: frame + 1e-8)
        }
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Атакуйте · +35% урона")
        advance(battle) { $0.hud.bossCue?.title == "Таран Улья" }
        let charge = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .attack && !$0.isActive })
        guard case .lane(let start, let end, _) = charge.shape else { return XCTFail("Expected the locked charge lane") }
        let step = BattlePoint(x: end.x - start.x, y: end.y - start.y).normalized()
        battle.position = BattlePoint(x: start.x, y: start.y) + step.perpendicular * 120
        var shellsBeforeRelease = Set(battle.snapshot.projectiles.filter { $0.hostileVisual == .hiveShell }.map(\.id))
        advance(battle) { snapshot in
            let shells = Set(snapshot.projectiles.filter { $0.hostileVisual == .hiveShell }.map(\.id))
            if shells.subtracting(shellsBeforeRelease).count >= 16 { return true }
            shellsBeforeRelease = shells
            return false
        }
        XCTAssertEqual(Set(battle.snapshot.projectiles.filter { $0.hostileVisual == .hiveShell }.map(\.id))
            .subtracting(shellsBeforeRelease).count, 16)
        let finished = try XCTUnwrap(battle.snapshot.enemies.first { $0.boss == .hive })
        XCTAssertEqual(finished.position.x, end.x, accuracy: 1e-6)
        XCTAssertEqual(finished.position.y, end.y, accuracy: 1e-6)
    }

    private func plan(_ move: RustBossMove, phase: Int) -> RustBossCombat.Plan {
        RustBossCombat.plan(move, from: origin, toward: .zero, phase: phase, baseIndex: 1,
                            chargeTravel: 247.5, volleyHeading: 0)
    }

    private func encounter(_ boss: BossID, phase: Int) -> Battle {
        let battle = Battle(map: .rust, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.maxHealth = 1_000
        battle.health = 1_000
        let spec = MapID.rust.bossDefinition(boss)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 100_000, speed: 0,
                                      radius: spec.radius, damage: spec.contactDamage, position: origin,
                                      health: [100_000.0, 60_000, 30_000][phase - 1], shotCooldown: 0)]
        return battle
    }

    private func advance(_ battle: Battle, where ready: (BattleSnapshot) -> Bool) {
        for _ in 0..<900 {
            if ready(battle.snapshot) || battle.snapshot.phase != .playing { return }
            battle.step(seconds: frame, movement: .zero)
        }
    }
}
