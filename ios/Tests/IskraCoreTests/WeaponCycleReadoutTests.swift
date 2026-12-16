import XCTest
@testable import IskraCore

final class WeaponCycleReadoutTests: XCTestCase {
    func testIdenticalCopiesShareOneIconButNeverLoseSlotChargeOrHideDifferentBuilds() throws {
        let mounts = WorkshopAbilityTrial.cyclone.blueprint.loadout.weapons
        let quad = mounts.enumerated().map { index, mount in
            WeaponCycleReadout(mount: mount, state: MountedWeaponRuntime(cooldown: Double(index)/5, cycleDuration: 1),
                               canEvolve: false)
        }
        let group = WeaponCycleGroup.grouped(quad)
        XCTAssertEqual(group.count, 1)
        XCTAssertEqual(group.first?.members, quad)
        XCTAssertEqual(Set(quad.map(\.chargeTenths)).count, 4)
        let prism = WorkshopAbilityTrial.prism.blueprint.loadout.weapons
        XCTAssertEqual(WeaponCycleGroup.grouped(prism.map { .init(mount: $0, state: nil, canEvolve: false) }).count, 2)
        let variant = try XCTUnwrap(WeaponID.blaster.variants.first?.id)
        let distinct = try [(.armL as MountSlot, 12, nil as String?), (.armR, 1, nil),
                            (.shL, 12, variant), (.shR, 12, nil)].map { slot, level, variant in
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: slot, level: level, variant: variant))
            return WeaponCycleReadout(mount: mount, state: nil, canEvolve: level == 12)
        }
        let groups = WeaponCycleGroup.grouped(distinct)
        XCTAssertEqual(groups.map(\.id), [.armL, .armR, .shL])
        XCTAssertEqual(groups.first?.members.map(\.id), [.armL, .shR])
        XCTAssertEqual(groups.map(\.canEvolve), [true, false, true])
        XCTAssertTrue(WeaponCycleGroup.grouped([]).isEmpty)
    }

    func testReadoutsDistinguishTimedReloadsFromPassiveAndReturningWeapons() throws {
        let blaster = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        var reload = MountedWeaponRuntime(cooldown: 0.6, cycleDuration: 1)
        let initial = WeaponCycleReadout(mount: blaster, state: reload, canEvolve: false)
        XCTAssertEqual(initial.phase, .cooldown)
        XCTAssertEqual(initial.chargeTenths, 4)
        reload.cooldown = 0
        XCTAssertEqual(WeaponCycleReadout(mount: blaster, state: reload, canEvolve: false).phase, .ready)

        let drone = try XCTUnwrap(EquippedWeapon(weapon: .drones, slot: .shL, level: 1))
        XCTAssertEqual(WeaponCycleReadout(mount: drone, state: reload, canEvolve: false).phase, .passive)

        let trigon = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armL, level: 1))
        var retry = MountedWeaponRuntime(cooldown: 0.2, cycleDuration: 0.2)
        XCTAssertEqual(WeaponCycleReadout(mount: trigon, state: retry, canEvolve: false).phase, .ready)
        retry.triangle.activeToken = 19
        XCTAssertEqual(WeaponCycleReadout(mount: trigon, state: retry, canEvolve: false).phase, .active)
    }

    func testActualShotStartsReloadAndThePublishedMeterAdvances() throws {
        let battle = Battle(seed: 348, configuration: .init(bossTimeScale: 20, waveIntervalScale: 500), armoryEnabled: true)
        let target = try XCTUnwrap(battle.armoryLoadout?[.blaster])
        XCTAssertEqual(battle.snapshot.weaponCycles.first { $0.mount == target }?.phase, .ready)
        battle.deployEnemy(.brute, at: BattlePoint(x: 140, y: 0), healthOverride: 700)
        battle.step(seconds: 1 / 60, movement: .zero)
        let first = try XCTUnwrap(battle.snapshot.weaponCycles.first { $0.mount == target })
        XCTAssertEqual(first.phase, .cooldown)
        battle.step(seconds: 0.25, movement: .zero)
        let later = try XCTUnwrap(battle.snapshot.weaponCycles.first { $0.mount == target })
        XCTAssertEqual(later.phase, .cooldown)
        XCTAssertGreaterThan(later.chargeTenths, first.chargeTenths)
    }
}
