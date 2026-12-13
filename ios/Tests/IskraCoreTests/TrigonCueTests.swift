import XCTest
@testable import IskraCore

final class TrigonCueTests: XCTestCase {
    func testCutCueIsCenteredOnARealHitAndThrottledPerFlight() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .trigon, slot: .armR))
        let battle = Battle(seed: 41)
        battle.units = [
            enemy(id: 1, x: 52, phasedUntil: 1),
            enemy(id: 2, x: 64),
            enemy(id: 3, x: 68),
            enemy(id: 4, x: 72),
        ]
        let contact = BattlePoint(x: 55, y: 1)
        var shot = projectile(mount, flight: flight(for: mount))

        _ = battle.resolveWeaponImpact(&shot, at: contact, enemy: 0)
        XCTAssertTrue(battle.snapshot.weaponEffects.isEmpty)
        _ = battle.resolveWeaponImpact(&shot, at: contact, enemy: 1)
        _ = battle.resolveWeaponImpact(&shot, at: contact, enemy: 2)

        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertLessThan(battle.units[2].health, 100)
        let first = try XCTUnwrap(battle.snapshot.weaponEffects.first)
        XCTAssertEqual(battle.snapshot.weaponEffects.count, 1)
        XCTAssertEqual(first.kind, .triangleCut)
        XCTAssertEqual(first.heading, 0)
        XCTAssertEqual(first.position.x, 55 + (64 - 55) * 0.63, accuracy: 1e-8)
        XCTAssertEqual(first.position.y, 1 - 0.63, accuracy: 1e-8)
        XCTAssertEqual(first.altitude, 10 * 0.5 * cos(0.42) * 0.63, accuracy: 1e-8)
        XCTAssertEqual(first.radius, 13)

        battle.time = 0.08
        _ = battle.resolveWeaponImpact(&shot, at: contact, enemy: 3)
        XCTAssertEqual(battle.snapshot.weaponEffects.map(\.kind), [.triangleCut, .triangleCut])
    }

    func testLongContourReturnEmitsItsWiderAuthenticCut() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .trigon, slot: .armR, level: 12, evolution: .longcurve))
        var returning = flight(for: mount)
        let edge = returning.move(from: .zero, to: .zero, slot: .armR, playerSpeed: 150, age: 0.5, dt: 1)
        let corner = returning.move(from: edge, to: .zero, slot: .armR, playerSpeed: 150, age: 0.8, dt: 1)
        let next = returning.move(from: corner, to: .zero, slot: .armR, playerSpeed: 150, age: 0.9, dt: 1.0 / 60)
        let battle = Battle(seed: 41)
        battle.units = [enemy(id: 1, x: next.x)]
        var shot = projectile(mount, flight: returning)
        shot.velocity = (next - corner) * 60

        _ = battle.resolveWeaponImpact(&shot, at: next, enemy: 0)

        let cut = try XCTUnwrap(battle.snapshot.weaponEffects.first)
        XCTAssertEqual(cut.kind, .triangleCut)
        XCTAssertEqual(cut.evolution, .longcurve)
        XCTAssertEqual(cut.radius, 16.5)
        XCTAssertEqual(cut.mountPort, .triangle(0))
    }

    private func enemy(id: Int, x: Double, phasedUntil: Double = 0) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 10, damage: 0,
                       position: BattlePoint(x: x, y: 0), health: 100, shotCooldown: 30, phaseUntil: phasedUntil)
    }

    private func flight(for mount: EquippedWeapon) -> TriangleFlight {
        TriangleFlight(token: 100, mount: mount, port: 0, origin: .zero, direction: BattlePoint(x: 1, y: 0),
                       speed: 450, range: 300, shape: .fitted(to: mount, port: 0), outboundScale: 1, returnScale: 1)
    }

    private func projectile(_ mount: EquippedWeapon, flight: TriangleFlight) -> Shot {
        Shot(id: 101, side: .player, velocity: BattlePoint(x: 450, y: 0), radius: 18, damage: 10,
             position: .zero, remaining: 5, hitsLeft: .max,
             armory: WeaponFlight(mount: mount, style: .triangle, triangle: flight))
    }
}
