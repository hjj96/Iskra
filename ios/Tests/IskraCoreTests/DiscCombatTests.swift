import XCTest
@testable import IskraCore

final class DiscCombatTests: XCTestCase {
    private func fixture(_ path: EvolutionID = .sawmill, modern: Bool = true) throws -> Battle {
        var gear = RobotLoadout()
        XCTAssertTrue(gear.equip(.saw, in: .armR, level: Armory.campaignLevelLimit))
        XCTAssertTrue(gear.evolve(.saw, into: path, catalystRanks: [.legs: 5]))
        let b = Battle(seed: 333, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000, patrols: modern),
                       startingLoadout: gear, sandbox: true)
        b.units = [Unit(id: 7235, kind: .brute, boss: nil, maxHealth: 99_999, speed: 0,
                        radius: 11, damage: 0, position: BattlePoint(x: -160, y: -84), health: 99_999, shotCooldown: 60)]
        return b
    }

    private func movingBlade(_ b: Battle, x: Double, y: Double, velocity: BattlePoint) throws -> Shot {
        let mount = try XCTUnwrap(b.armoryLoadout?[.armR])
        var flight = WeaponFlight(mount: mount, style: .disc)
        flight.bounceWalls = mount.evolution == .sawmill
        flight.returns = mount.evolution == .relaySaw
        flight.speed = velocity.length
        return Shot(id: 14, side: .player, velocity: velocity, radius: 18, damage: 20,
                    position: BattlePoint(x: x, y: y), remaining: 3, hitsLeft: 85, armory: flight)
    }

    func testOneStrokePerReleaseAndNoRearShots() throws {
        for hz in [30, 60, 120] {
            let b = try fixture()
            var events = Set<Int>(), times = [Double]()
            for _ in 0..<hz {
                b.step(seconds: 1 / Double(hz), movement: .zero)
                let pose = b.snapshot
                for event in pose.weaponEffects where event.kind == .shot && event.weapon == .saw && events.insert(event.id).inserted {
                    times.append(event.time)
                    XCTAssertGreaterThan(cos(pose.playerOrientation.torsoHeading - event.heading), 0.67)
                }
            }
            XCTAssertEqual(times.count, 4)
            for (prev, next) in zip(times, times.dropFirst()) {
                XCTAssertGreaterThan(next - prev, 0.082)
                XCTAssertLessThan(next - prev, 0.15)
            }
        }
    }

    func testBounceInsideVisiblePlayfieldAndMovingViewport() throws {
        let b = try fixture()
        b.setPrototypeOverdriveViewport(.init(center: .init(x: 12, y: -36), halfExtent: .init(x: 177, y: 390)))
        var shot = try movingBlade(b, x: 164, y: 78, velocity: .init(x: 420, y: -20))
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertLessThan(shot.velocity.x, 0)
        XCTAssertEqual(shot.velocity.y, -20)
        XCTAssertEqual(shot.position, BattlePoint(x: 164, y: 78))
        XCTAssertEqual(b.armory.effects.filter { $0.kind == .impact }.count, 1)
        b.setPrototypeOverdriveViewport(.init(center: .init(x: -110, y: -50), halfExtent: .init(x: 177, y: 390)))
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertLessThan(shot.velocity.x, 0)
        XCTAssertEqual(shot.position.x, 164)
        XCTAssertEqual(b.armory.effects.filter { $0.kind == .impact }.count, 1)
    }

    func testVisibleEdgesNeverExtendOutsideArena() throws {
        let b = try fixture()
        b.setPrototypeOverdriveViewport(.init(center: .init(x: 860, y: 820), halfExtent: .init(x: 177, y: 390)))
        var shot = try movingBlade(b, x: 936, y: 936, velocity: .init(x: 258, y: 320))
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertEqual(shot.velocity, BattlePoint(x: -258, y: -320))
    }

    func testRelayCanReturnEvenAfterMissing() throws {
        let b = try fixture(.relaySaw)
        var shot = try movingBlade(b, x: -225, y: 136, velocity: .init(x: -410, y: 0))
        shot.age = 1.14
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertTrue(shot.armory?.returning == true)
        XCTAssertGreaterThan(shot.velocity.x, 0)
        XCTAssertLessThan(shot.velocity.y, 0)
        shot.position = .zero
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertEqual(shot.hitsLeft, 0)
    }

    func testOldRecordingStillBouncesAtArenaEdge() throws {
        let b = try fixture(modern: false)
        var shot = try movingBlade(b, x: 408, y: 30, velocity: .init(x: 420, y: 0))
        b.updateWeaponFlight(&shot, dt: 1/60)
        XCTAssertEqual(shot.velocity.x, 420)
        XCTAssertTrue(b.armory.effects.isEmpty)
    }
}
