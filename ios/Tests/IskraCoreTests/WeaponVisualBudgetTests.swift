import XCTest
@testable import IskraCore

final class WeaponVisualBudgetTests: XCTestCase {
    func testBossRevealRetiresBothVisorAndRailWithoutErasingTheNextShot() {
        let hit = 223.45
        func visible(_ kind: WeaponEffectKind, offset: Double = 0, duration: Double = 0.19) -> Bool {
            WeaponVisualBudget.carriesOver(kind, start: hit + offset, duration: duration, after: hit, heldFor: 0.72)
        }
        XCTAssertFalse(visible(.beam, offset: -0.02))
        XCTAssertFalse(visible(.beam))
        for kind in [WeaponEffectKind.blast, .arc, .impact, .shot, .swing, .expirySpark] {
            XCTAssertFalse(visible(kind))
        }
        XCTAssertTrue(visible(.beam, offset: 1.0/120.0))
        XCTAssertTrue(visible(.beam, duration: 1.2))
        for kind in [WeaponEffectKind.warning, .zone, .shield, .guidance] {
            XCTAssertTrue(visible(kind))
        }
    }

    /// Reproduce the 90-enemy stress arena without needing SpriteKit.
    /// The standard pass hits the two actual caps. Set ISKRA_FX_SWEEP=1
    /// for all 53 stock/evolved configurations and all six occupied mounts.
    func testLiveSixMountVolleysKeepTheirOriginsInACrowd() throws {
        let cases: [(WeaponID, EvolutionID?)]
        if ProcessInfo.processInfo.environment["ISKRA_FX_SWEEP"] == "1" {
            cases = WeaponID.allCases.flatMap { weapon in
                [(weapon, nil)] + weapon.evolutions.map { (weapon, Optional($0)) }
            }
        } else {
            cases = [(.blaster, .annihilator), (.cryo, .zero), (.magnet, nil)]
        }
        var cappedSnapshots = 0, cappedDisplays = 0
        for (weapon, path) in cases {
            let name = path?.displayName ?? weapon.displayName
            var mounts = try weapon.preferredSlots.map { slot in
                try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: 12, evolution: path))
            }
            let support: [(MountSlot, WeaponID, EvolutionID?)] = [
                (.armL, .volt, .triad), (.armR, .volt, .triad),
                (.shL, .missiles, .carpet), (.shR, .arc, nil),
                (.chest, .nanites, WeaponID.nanites.evolutions.first),
                (.back, .gravity, WeaponID.gravity.evolutions.first)
            ]
            for (slot, id, evolution) in support where !mounts.contains(where: { $0.slot == slot }) {
                mounts.append(try XCTUnwrap(EquippedWeapon(weapon: id, slot: slot, level: 12, evolution: evolution)))
            }
            let rig = try XCTUnwrap(RobotLoadout(weapons: mounts))
            XCTAssertEqual(rig.weapons.count, 6)
            let battle = Battle(seed: 1249, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                                startingLoadout: rig, sandbox: true)
            for n in 0..<90 {
                let position = BattlePoint(angle: Double(n) * 2.39996) * Double(54 + (n * 37) % 140)
                battle.units.append(Unit(id: 54_020 + n, kind: .skitter, boss: nil, maxHealth: 200_000,
                                         speed: 0, radius: 8, damage: 0, position: position,
                                         health: 200_000, shotCooldown: 60))
            }
            for tick in 0..<390 {
                if weapon == .deflector && tick.isMultiple(of: 45) {
                    for _ in weapon.preferredSlots {
                        battle.addShot(side: .hostile, from: battle.facing * 120, direction: battle.facing * -1,
                                       speed: 200, damage: 1, life: 3, radius: 4, guardable: true)
                    }
                }
                battle.step(seconds: 1.0 / 60, movement: .zero)
                let snapshot = battle.snapshot
                let effects = snapshot.weaponEffects
                let display = WeaponVisualBudget.active(effects, at: snapshot.visualTime)
                XCTAssertLessThanOrEqual(effects.count, 128, name)
                XCTAssertLessThanOrEqual(display.count, WeaponVisualBudget.renderLimit, name)
                if effects.count == 128 { cappedSnapshots += 1 }
                guard display.count == WeaponVisualBudget.renderLimit else { continue }
                cappedDisplays += 1
                let live = effects.filter {
                    snapshot.visualTime >= $0.time && snapshot.visualTime - $0.time < $0.duration
                        && !($0.weapon == .nanites && $0.kind == .zone && $0.usesMountedOrigin)
                }
                let warnings = Set(live.filter { $0.kind.ownsTacticalCue }.map(\.id))
                XCTAssertTrue(warnings.isSubset(of: Set(display.map(\.id))), "\(name) at \(tick)")
                func origins(_ frame: [WeaponEffectState]) -> Set<MountSlot> {
                    Set(frame.filter { $0.usesMountedOrigin && [.shot, .beam, .arc].contains($0.kind) }.map(\.slot))
                }
                XCTAssertEqual(origins(live), origins(display), "\(name) at \(tick)")
            }
        }
        XCTAssertGreaterThan(cappedDisplays, 0)
        XCTAssertGreaterThan(cappedSnapshots, 0)
    }

    func testDenseFourGunVolleyPreservesBothEndsOfEachCryoForkAtBothLimits() throws {
        let battle = Battle(seed: 821, armoryEnabled: true)
        let sockets: [MountSlot] = [.armR, .armL, .shR, .shL]
        for socket in sockets {
            let item = try XCTUnwrap(EquippedWeapon(weapon: .cryo, slot: socket, level: 12, evolution: .cryofork))
            for main in [true, false] {
                battle.emitWeapon(.beam, item, from: .zero, radius: 5, duration: 0.3, mountedOrigin: main)
            }
        }
        let item = try XCTUnwrap(EquippedWeapon(weapon: .cryo, slot: .shR, level: 12))
        for _ in 0..<180 {
            battle.emitWeapon(.impact, item, from: .zero, radius: 1, duration: 0.15)
        }
        let snapshot = battle.snapshot.weaponEffects
        let visible = WeaponVisualBudget.active(snapshot, at: 0.1)
        XCTAssertEqual(snapshot.count, 128)
        XCTAssertEqual(visible.count, WeaponVisualBudget.renderLimit)
        for socket in sockets {
            XCTAssertEqual(visible.filter { $0.slot == socket && $0.kind == .beam }.count, 2)
        }
        XCTAssertEqual(visible.map(\.id), visible.map(\.id).sorted())
        XCTAssertTrue(WeaponVisualBudget.active(snapshot, at: 0.31).isEmpty)
    }

    func testWarningIsNeverDroppedToKeepAnOlderMuzzleFlash() throws {
        let battle = Battle(seed: 2, armoryEnabled: true)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        battle.emitWeapon(.shot, mount, from: .zero, radius: 4, duration: 0.4, mountedOrigin: true)
        for _ in 0..<WeaponVisualBudget.renderLimit {
            battle.emitWeapon(.warning, mount, from: .zero, radius: 42, duration: 1)
        }
        let active = WeaponVisualBudget.active(battle.snapshot.weaponEffects, at: 0.1)
        XCTAssertEqual(active.count, WeaponVisualBudget.renderLimit)
        XCTAssertTrue(active.allSatisfy { $0.kind == .warning })
    }

    func testBusyFrameKeepsExistingMineWarningAndInterception() throws {
        let battle = Battle(seed: 2, armoryEnabled: true)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        for kind in [WeaponEffectKind.zone, .warning, .shield] {
            battle.emitWeapon(kind, mount, from: .zero, radius: 32, duration: 2)
        }
        for _ in 0..<170 {
            battle.emitWeapon(.shot, mount, from: .zero, radius: 4, duration: 0.4)
        }
        let effects = battle.snapshot.weaponEffects
        XCTAssertEqual(effects.count, 128)
        let render = WeaponVisualBudget.active(effects, at: 0.1)
        XCTAssertEqual(render.count, WeaponVisualBudget.renderLimit)
        XCTAssertEqual(Array(render.prefix(3).map(\.kind)), [.zone, .warning, .shield])
        XCTAssertEqual(render.last?.id, effects.last?.id)
    }

    func testExpiredAndFutureEffectsDoNotConsumeDrawBudget() throws {
        let battle = Battle(seed: 3, armoryEnabled: true)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        for _ in 0..<40 {
            battle.emitWeapon(.shot, mount, from: .zero, radius: 4, duration: 2)
        }
        for _ in 0..<48 {
            battle.emitWeapon(.expirySpark, mount, from: .zero, radius: 4, duration: 0.02)
            battle.emitWeapon(.warning, mount, from: .zero, radius: 20, duration: 2, visualDelay: 1)
        }
        let active = WeaponVisualBudget.active(battle.snapshot.weaponEffects, at: 0.1)
        XCTAssertTrue(active.allSatisfy { $0.kind == .shot })
        XCTAssertFalse(active.isEmpty)
    }
}
