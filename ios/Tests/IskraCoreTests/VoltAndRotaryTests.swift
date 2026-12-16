import Foundation
import XCTest
@testable import IskraCore

final class VoltAndRotaryTests: XCTestCase {
    let sockets: [MountSlot] = [.armL, .armR, .shL, .shR]

    private func battle(_ guns: [EquippedWeapon], positions: [(Double,Double)] = [(94,0)]) throws -> Battle {
        let game = Battle(seed: 1249, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                          startingLoadout: try XCTUnwrap(RobotLoadout(weapons: guns)), sandbox: true)
        game.units = positions.enumerated().map { index, point in
            Unit(id: 1_000 + index, kind: .brute, boss: nil, maxHealth: 200_000, speed: 0, radius: 5,
                 damage: 0, position: BattlePoint(x: point.0, y: point.1), health: 200_000, shotCooldown: 60)
        }
        return game
    }

    private func advance(_ game: Battle, frames: Int) {
        for _ in 0..<frames { game.step(seconds: 1/60.0, movement: .zero) }
    }

    func testAllBarrelModulesCanMoveBetweenArmsAndShouldersWithoutLosingTheirUpgrades() throws {
        for weapon in WeaponID.allCases where weapon.wristProfile == .inline {
            XCTAssertEqual(Set(weapon.preferredSlots), Set(sockets))
            for evolution in weapon.evolutions {
                let mount = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: .armR, level: 12, evolution: evolution))
                var loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
                XCTAssertTrue(loadout.move(from: .armR, to: .shL))
                XCTAssertEqual(loadout[.shL], mount.remounted(in: .shL))
                XCTAssertTrue(loadout.move(from: .shL, to: .armL))
                XCTAssertEqual(loadout[.armL], mount.remounted(in: .armL))
            }
        }
        XCTAssertEqual(Set(WeaponID.saw.preferredSlots), [.armL, .armR])
    }

    func testFourMatchingToolsUseEveryMuzzleAndConvergeOnSmallTargets() throws {
        for weapon in [WeaponID.blaster, .flamer, .volt, .beltgun] {
            XCTAssertEqual(Set(weapon.preferredSlots), Set(sockets))
            let guns = try sockets.map { try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: $0, level: 7)) }
            let game = try battle(guns, positions: [(54,0)])
            var seen = Set<MountSlot>()
            for _ in 0..<48 {
                advance(game, frames: 1)
                let events = game.snapshot.weaponEffects
                for event in events where event.kind == .impact || event.flameEmission != nil {
                    seen.insert(event.slot)
                }
                XCTAssertFalse(game.snapshot.projectiles.contains { $0.style == .triangle })
            }
            XCTAssertEqual(seen, Set(sockets), weapon.rawValue)
            XCTAssertLessThan(game.units[0].health, 200_000)
        }
    }

    func testSavedFrameAndEvolutionBecomeVoltWithSameInvestment() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armL, level: 12, evolution: .longcurve, variant: "return-bus"))
        let data = try JSONEncoder().encode(mount)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("trigon"))
        let read = try JSONDecoder().decode(EquippedWeapon.self, from: data)
        XCTAssertEqual(read, mount)
        XCTAssertEqual(read.displayName, "Шаровая молния")
        let form = VoltPattern(mount: read, stats: read.stats, area: 1)
        XCTAssertEqual(form.contacts, 4)
        XCTAssertEqual(form.jumps, 3)
        XCTAssertEqual(form.impactScale, 0.68, accuracy: 1e-8)
        XCTAssertEqual(form.jumpScale, 0.42 * 1.35, accuracy: 1e-8)
    }

    func testLiveVoltChainExtendsOnGearChangesAndDoesNotDoubleBack() throws {
        for (level, jumps) in [(1,1), (4,2), (7,3)] {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: level))
            let game = try battle([mount], positions: [(80,0), (134,0), (188,0), (242,0), (296,0)])
            advance(game, frames: 15)
            let arcs = game.snapshot.weaponEffects.filter { $0.kind == .arc }
            XCTAssertEqual(arcs.count, jumps)
            XCTAssertEqual(game.units.filter { $0.health < 200_000 }.count, jumps+1)
            XCTAssertEqual(game.units.last?.health, 200_000)
        }
    }

    func testOrbPiercesAtMostFourAndSendsOneStarPerHit() throws {
        let gun = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: 12, evolution: .longcurve))
        let game = try battle([gun], positions: [(76,0),(126,9),(176,17),(226,26),(276,35),(75,-48),(75,46)])
        advance(game, frames: 8)
        let shot = try XCTUnwrap(game.snapshot.projectiles.first)
        XCTAssertEqual(shot.style, .bolt)
        var arcs = Set<Int>(), impacts = Set<Int>()
        for _ in 0..<80 {
            advance(game, frames: 1)
            for cue in game.snapshot.weaponEffects where cue.weapon == .volt {
                if cue.kind == .arc { arcs.insert(cue.id) }
                if cue.kind == .impact { impacts.insert(cue.id) }
            }
        }
        XCTAssertEqual(impacts.count, 4)
        XCTAssertGreaterThanOrEqual(arcs.count, 6)
        XCTAssertLessThanOrEqual(arcs.count, 12)
    }

    func testRotaryAccelerationCoastsThenSleepsAndDoesNotAdvanceOnPause() throws {
        let game = try battle(sockets.map { try XCTUnwrap(EquippedWeapon(weapon: .beltgun, slot: $0, level: 12, evolution: .crossbelt)) })
        advance(game, frames: 17)
        let initial = game.snapshot.rotaryAngles
        XCTAssertGreaterThan(initial[.armL] ?? 0, initial[.armR] ?? 0)
        XCTAssertGreaterThan(initial[.armR] ?? 0, initial[.shL] ?? 0)
        advance(game, frames: 31)
        let angle = try XCTUnwrap(game.snapshot.rotaryAngles[.armL])
        XCTAssertGreaterThan(angle, initial[.armL] ?? 0)
        game.units = []
        advance(game, frames: 75)
        let ended = game.snapshot.rotaryAngles
        XCTAssertGreaterThan(ended[.armL] ?? 0, angle)
        advance(game, frames: 40)
        XCTAssertEqual(game.snapshot.rotaryAngles, ended)
        XCTAssertEqual(Set(ended.keys), Set(sockets))
    }
}
