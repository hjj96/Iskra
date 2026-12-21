import XCTest
@testable import IskraCore

final class PressureWaveTests: XCTestCase {
    private func game(modern: Bool = true) throws -> Battle {
        var gear = RobotLoadout()
        XCTAssertTrue(gear.equip(.shock, in: .chest, level: Armory.campaignLevelLimit))
        let part = try XCTUnwrap(WeaponID.shock.catalysts(campaign: true).first)
        XCTAssertTrue(gear.evolve(.shock, into: .faultline, catalystRanks: [part: 5]))
        return Battle(seed: 230, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000, patrols: modern),
                      startingLoadout: gear, sandbox: true)
    }

    private func target(_ id: Int, x: Double, y: Double = 0, air: Bool = false) -> IskraCore.Unit {
        Unit(id: 8090 + id, kind: air ? .drone : .brute, boss: nil, maxHealth: 4000, speed: 0,
             radius: 10, damage: 0, position: BattlePoint(x: x, y: y), health: 4000, shotCooldown: 60)
    }

    func testPressureLineHasOneContactPerGroundTargetAtAllTickRates() throws {
        for hz in [30.0, 60.0, 120.0] {
            let b = try game()
            let step = 1 / hz
            b.units = [target(0, x: 70), target(1, x: 330, y: 29), target(2, x: 180, air: true),
                       target(3, x: 247, y: 43), target(4, x: 348.2), target(5, x: 347, y: 37)]
            for _ in 0 ..< Int(hz) {
                b.runArmory(step, walked: 0, walkingDirection: .zero)
                if b.armory.fields.first?.behavior == .faultlineLink { break }
                XCTAssertTrue(b.units.allSatisfy { $0.impulse == .zero && $0.health == 4000 })
            }
            let front = try XCTUnwrap(b.armory.fields.first)
            XCTAssertEqual(front.behavior, .faultlineLink)
            XCTAssertEqual(front.age, 0)
            XCTAssertGreaterThan(front.damage, 0)
            XCTAssertEqual(b.armory.fields.count, 1)
            var elapsed = 0.0
            while elapsed < front.duration + step {
                b.runArmory(step, walked: 0, walkingDirection: .zero)
                elapsed += step
                let lip = front.trigger * PressureWave.linear(elapsed / front.duration)
                for i in [0, 1] {
                    let arrived = lip >= b.units[i].position.x - 10
                    XCTAssertEqual(b.units[i].health < 4000, arrived)
                    XCTAssertEqual(b.units[i].stun > 0, arrived)
                    XCTAssertEqual(b.units[i].impulse.x > 0, arrived)
                }
                XCTAssertTrue(b.units.dropFirst(2).allSatisfy { $0.health == 4000 && $0.impulse == .zero })
            }
            XCTAssertTrue(b.armory.fields.isEmpty)
            XCTAssertEqual(b.armory.effects.filter { $0.kind == .impact && $0.weapon == .shock }.count, 2)
        }
    }

    func testMovementAfterWindupAndLeavingOrEnteringPassage() throws {
        let b = try game()
        b.units = [target(1, x: 232), target(2, x: 219, y: 115)]
        b.runArmory(0.01, walked: 0, walkingDirection: .zero)
        let origin = b.position
        b.position = b.position + BattlePoint(x: 0, y: 38)
        b.runArmory(0.26, walked: 38, walkingDirection: BattlePoint(x: 0, y: 1))
        let field = try XCTUnwrap(b.armory.fields.first)
        XCTAssertEqual(field.center, origin)
        XCTAssertEqual(field.damage, 82 * b.weaponPower, accuracy: 1e-6)
        b.units[0].position.y = 95
        b.units[1].position.y = -10
        b.runArmory(0.32, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(b.units[0].health, 4000)
        XCTAssertLessThan(b.units[1].health, 4000)
        XCTAssertTrue(b.armory.fields.isEmpty)
    }

    func testRadialAndLinearEasingCannotOvershoot() {
        for easing in [PressureWave.radial, PressureWave.linear] {
            XCTAssertEqual(easing(-0.2), 0)
            XCTAssertEqual(easing(1.05), 1)
            var previous = 0.0
            for index in 1...240 {
                let fraction = easing(Double(index) / 240)
                XCTAssertGreaterThan(fraction, previous)
                previous = fraction
            }
        }
        XCTAssertEqual(PressureWave.radial(0.5), 0.875)
        XCTAssertEqual(PressureWave.linear(0.5), 0.75)
    }

    func testHistoricChallengeRetainsOriginalImpulseSchedule() throws {
        let b = try game(modern: false)
        b.units = [target(0, x: 96)]
        b.runArmory(0.01, walked: 0, walkingDirection: .zero)
        b.runArmory(0.26, walked: 0, walkingDirection: .zero)
        XCTAssertTrue(b.armory.fields.contains { $0.behavior == .timedBlast })
        XCTAssertGreaterThan(b.units[0].impulse.x, 0)
        XCTAssertEqual(b.units[0].health, 4000)
    }
}
