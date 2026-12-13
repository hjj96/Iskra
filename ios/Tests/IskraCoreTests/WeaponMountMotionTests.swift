import XCTest
@testable import IskraCore

final class WeaponMountMotionTests: XCTestCase {
    func testRailChargeAndBlasterRecoilAreIndependent() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, in: .armR))
        XCTAssertTrue(weapons.equip(.rail, in: .back))
        let battle = battle(with: weapons)
        let rail = try XCTUnwrap(weapons[.rail])

        battle.step(seconds: 1.0 / 60, movement: .zero)
        let signals = battle.snapshot.weaponMountSignals
        XCTAssertEqual(signals.first(where: { $0.slot == .armR })?.action, .recoil(nil))
        XCTAssertEqual(signals.first(where: { $0.slot == rail.slot })?.action, .charge(0))

        battle.step(seconds: 0.23, movement: .zero)
        XCTAssertNil(battle.snapshot.weaponMountSignals.first { $0.slot == .armR })
        XCTAssertEqual(battle.snapshot.weaponMountSignals.first { $0.slot == rail.slot }?.action, .recoil(.chamber(0)))
    }

    func testRocketReloadUsesThePhysicalTubesAndExpiresIndependently() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.missiles, in: .shR, level: 8))
        let battle = battle(with: weapons)

        battle.step(seconds: 0.15, movement: .zero)
        let early = battle.snapshot
        let launchingTubes = Set(early.projectiles.compactMap(\.mountPort))
        XCTAssertEqual(launchingTubes, [.rocket(0), .rocket(1)])
        XCTAssertTrue(early.weaponEffects.contains { $0.mountPort == .rocket(1) && $0.slot == .shR })
        XCTAssertEqual(WeaponMountPort.rocket(1).sourceAnchor(in: .shR), "shRRocket2")
        for cue in early.weaponMountSignals {
            guard case .reloadTube = cue.action else { return XCTFail("Expected separate rack refill states") }
            XCTAssertGreaterThan(cue.duration, 0)
        }

        battle.step(seconds: 1, movement: .zero)
        XCTAssertTrue(battle.snapshot.weaponMountSignals.isEmpty)
    }

    private func battle(with weapons: RobotLoadout) -> Battle {
        let configuration = BattleConfiguration(bossTimeScale: 50, waveIntervalScale: 20_000)
        let battle = Battle(seed: 6453, configuration: configuration, startingLoadout: weapons)
        battle.units.append(Unit(id: 1_000, kind: .brute, boss: nil, maxHealth: 50_000, speed: 0, radius: 15,
                                 damage: 0, position: BattlePoint(x: 260, y: 0), health: 50_000, shotCooldown: 60))
        return battle
    }
}
