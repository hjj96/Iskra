import XCTest
@testable import IskraCore

final class TriangleFlightTests: XCTestCase {
    func testStageParametersMatchSourceRadiusAndTurn() throws {
        for (level, radius, bend) in [(1, 11.0, 14.0), (4, 14, 21), (7, 17, 30)] {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: level))
            let shape = TriangleFlight.Shape.fitted(to: mount, port: 0)
            XCTAssertEqual(shape.radius, radius)
            XCTAssertEqual(shape.bend, bend)
        }
        let triad = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: 12, evolution: .triad))
        XCTAssertEqual(TriangleFlight.Shape.fitted(to: triad, port: 0).bend, 32)
        XCTAssertEqual(TriangleFlight.Shape.fitted(to: triad, port: 1).bend, 18)
        let long = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armL, level: 12, evolution: .longcurve))
        let wide = TriangleFlight.Shape.fitted(to: long, port: 0)
        XCTAssertEqual(wide.radius, 21)
        XCTAssertEqual(wide.bend, 56)
        XCTAssertEqual(wide.returnSweep, 0.58)
    }

    func testOutboundAndTurnShareHitLedgerThenReturnFollowsMovingSocket() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR))
        let launch = BattlePoint(x: 12, y: 30)
        let forward = BattlePoint(x: 1, y: 0)
        var flight = TriangleFlight(token: 1, mount: mount, port: 0, origin: launch, direction: forward,
                                    speed: 335, range: 190, shape: .fitted(to: mount, port: 0),
                                    outboundScale: 0.68, returnScale: 1.35)
        let endOfStraight = flight.move(from: launch, to: launch, slot: .armR, playerSpeed: 150,
                                        age: 0, dt: 176.01 / 335)
        XCTAssertEqual(endOfStraight.x, 188, accuracy: 1e-8)
        XCTAssertEqual(endOfStraight.y, launch.y, accuracy: 1e-8)
        XCTAssertEqual(flight.phase, .turning)
        XCTAssertTrue(flight.recordHit(20))
        XCTAssertFalse(flight.recordHit(20))

        let halfTurn = flight.move(from: endOfStraight, to: launch, slot: .armR, playerSpeed: 150,
                                   age: 1, dt: .pi * 14 / (2 * 335))
        XCTAssertEqual(halfTurn.x, 202, accuracy: 1e-8)
        XCTAssertEqual(halfTurn.y, 21.6, accuracy: 1e-8)
        XCTAssertFalse(flight.recordHit(20))
        XCTAssertEqual(flight.damageScale, 0.68)
        XCTAssertEqual(flight.presentation(at: halfTurn).bank, 1, accuracy: 1e-8)

        let endOfTurn = flight.move(from: halfTurn, to: launch, slot: .armR, playerSpeed: 150,
                                    age: 1.2, dt: .pi * 14.01 / (2 * 335))
        XCTAssertEqual(endOfTurn.x, 188, accuracy: 1e-8)
        XCTAssertEqual(endOfTurn.y, 13.2, accuracy: 1e-8)
        XCTAssertEqual(flight.phase, .returning)
        XCTAssertEqual(flight.stepPhase, .turning)
        XCTAssertFalse(flight.recordHit(20))

        let movedDock = BattlePoint(x: 50, y: 80)
        let caught = flight.move(from: endOfTurn, to: movedDock, slot: .armL, playerSpeed: 150, age: 2, dt: 0.5)
        XCTAssertEqual(caught, movedDock)
        XCTAssertTrue(flight.caught)
        XCTAssertEqual(flight.presentation(at: caught).dockSlot, .armL)
        XCTAssertEqual(flight.presentation(at: caught).turnSide, -1)
        XCTAssertTrue(flight.recordHit(20))
        XCTAssertFalse(flight.recordHit(20))
        XCTAssertEqual(flight.damageScale, 1.35)
    }

    func testLongContourKeepsSweepOutsideStraightReturnUntilNearSocket() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armL, level: 12, evolution: .longcurve))
        let direction = BattlePoint(x: 1, y: 0)
        var flight = TriangleFlight(token: 2, mount: mount, port: 0, origin: .zero, direction: direction,
                                    speed: 450, range: 362, shape: .fitted(to: mount, port: 0),
                                    outboundScale: 1, returnScale: 1.65)
        let straight = flight.move(from: .zero, to: .zero, slot: .armL, playerSpeed: 150, age: 0, dt: 1)
        let turn = flight.move(from: straight, to: .zero, slot: .armL, playerSpeed: 150, age: 1, dt: 1)
        XCTAssertEqual(flight.phase, .returning)
        let result = flight.move(from: turn, to: .zero, slot: .armL, playerSpeed: 150, age: 2, dt: 1.0 / 60)
        let actual = (result - turn).direction
        let uncurved = (BattlePoint.zero - turn).direction
        XCTAssertEqual(atan2(sin(actual - uncurved), cos(actual - uncurved)), -0.58, accuracy: 1e-8)
        let near = BattlePoint(x: 20, y: 0)
        let approach = flight.move(from: near, to: .zero, slot: .armL, playerSpeed: 150, age: 2.3, dt: 1.0 / 60)
        XCTAssertEqual(approach.y, 0, accuracy: 1e-8)
        XCTAssertLessThan(approach.x, near.x)
        XCTAssertFalse(flight.caught)
    }

    func testWakeKeepsFourteenPriorSimulatedPosesAndSkipsTheCatch() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR))
        let launch = BattlePoint(x: 12, y: 30)
        let tick = 1.0 / 60
        var flight = TriangleFlight(token: 1, mount: mount, port: 0, origin: launch,
                                    direction: BattlePoint(x: 1, y: 0), speed: 335, range: 190,
                                    shape: .fitted(to: mount, port: 0), outboundScale: 1, returnScale: 1)
        var position = launch
        var poses: [TriangleFlightPresentation] = []
        XCTAssertTrue(flight.presentation(at: launch).wake.isEmpty)
        for frame in 1...45 {
            poses.append(flight.presentation(at: position))
            position = flight.move(from: position, to: launch, slot: .armR, playerSpeed: 150,
                                   age: Double(frame) * tick, dt: tick)
            XCTAssertEqual(flight.presentation(at: position).wake.count, min(14, frame))
        }

        let beforeCatch = flight.presentation(at: position)
        XCTAssertEqual(beforeCatch.phase, .returning)
        XCTAssertTrue(beforeCatch.wake.contains { $0.phase == .returning })
        XCTAssertTrue(beforeCatch.wake.contains { $0.phase == .turning && $0.bank > 0.9 })
        for (index, sample) in beforeCatch.wake.enumerated() {
            let frame = poses.count - 1 - index
            let prior = poses[frame]
            XCTAssertEqual(sample.position, prior.position)
            XCTAssertEqual(sample.heading, prior.heading)
            XCTAssertEqual(sample.bank, prior.bank)
            XCTAssertEqual(sample.phase, prior.phase)
            XCTAssertEqual(sample.age, Double(frame) * tick, accuracy: 1e-8)
        }

        let unchanged = flight.move(from: position, to: launch, slot: .armR, playerSpeed: 150,
                                    age: 45 * tick, dt: 0)
        XCTAssertEqual(unchanged, position)
        XCTAssertEqual(flight.presentation(at: unchanged).wake, beforeCatch.wake)
        let movedDock = position + BattlePoint(x: 2, y: 3)
        let caught = flight.move(from: position, to: movedDock, slot: .armL, playerSpeed: 150, age: 46 * tick, dt: tick)
        XCTAssertTrue(flight.caught)
        XCTAssertEqual(caught, movedDock)
        XCTAssertEqual(flight.presentation(at: caught).wake, beforeCatch.wake)
    }

    func testTriadRepeatStartsOnlyAfterDockingAndUsesSecondSocket() throws {
        let battle = try fixture(.triad)
        let primary = Vector2(x: 10, y: 0)
        let secondary = Vector2(x: -17, y: 23)
        battle.setTriangleDockOffsets(TriangleDockOffsets(primary: primary, secondary: secondary), for: .armR)
        addEnemy(to: battle, at: BattlePoint(x: 128, y: 0))
        advance(battle)
        let launched = try XCTUnwrap(battle.snapshot.projectiles.first { $0.style == .triangle })
        XCTAssertEqual(launched.launchOrigin, primary)
        XCTAssertEqual(launched.mountPort, .triangle(0))
        XCTAssertEqual(launched.triangleFlight?.turnSide, -1)
        let firstLaunchCue = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .triangleLaunch })
        XCTAssertEqual(firstLaunchCue.position, primary)
        XCTAssertEqual(firstLaunchCue.mountPort, .triangle(0))
        XCTAssertEqual(firstLaunchCue.radius, 18)
        XCTAssertEqual(firstLaunchCue.duration, 0.11)
        XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.weapon == .volt && $0.kind == .shot })
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.repeatAt)

        // The moving pilot forces an extra return leg. A fixed flight timer would launch the second frame early.
        for frame in 0..<72 {
            if frame > 38 { battle.position = BattlePoint(x: -Double(frame - 38) * 4, y: 130) }
            advance(battle)
        }
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.style == .triangle }.count, 1)
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.repeatAt)
        for _ in 0..<200 where battle.armory.weapons[.armR]?.triangle.repeatAt == nil { advance(battle) }
        let deadline = try XCTUnwrap(battle.armory.weapons[.armR]?.triangle.repeatAt)
        XCTAssertEqual(deadline - battle.snapshot.hud.elapsed, 0.18, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.style == .triangle })
        let latch = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .triangleLatch })
        let firstDock = battle.position + BattlePoint(x: primary.x, y: primary.y)
        XCTAssertEqual(latch.position.x, firstDock.x, accuracy: 1e-8)
        XCTAssertEqual(latch.position.y, firstDock.y, accuracy: 1e-8)
        XCTAssertEqual(latch.mountPort, .triangle(0))
        XCTAssertEqual(latch.duration, 0.13)
        for _ in 0..<10 { advance(battle) }
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.style == .triangle })
        advance(battle)
        let repeatShot = try XCTUnwrap(battle.snapshot.projectiles.first { $0.style == .triangle })
        let secondOrigin = (battle.position + BattlePoint(x: secondary.x, y: secondary.y)).vector
        XCTAssertEqual(repeatShot.launchOrigin, secondOrigin)
        XCTAssertEqual(repeatShot.mountPort, .triangle(1))
        XCTAssertEqual(repeatShot.triangleFlight?.port, 1)
        XCTAssertEqual(repeatShot.triangleFlight?.turnSide, 1)
        let secondLaunchCue = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .triangleLaunch })
        XCTAssertEqual(secondLaunchCue.position, secondOrigin)
        XCTAssertEqual(secondLaunchCue.mountPort, .triangle(1))
        XCTAssertEqual(secondLaunchCue.radius, 13)
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.repeatAt)
        for _ in 0..<200 where battle.snapshot.projectiles.contains(where: { $0.mountPort == .triangle(1) }) {
            advance(battle)
        }
        let secondLatch = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .triangleLatch })
        XCTAssertEqual(secondLatch.mountPort, .triangle(1))
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.repeatAt)
    }

    func testExpiredUncaughtTriadDoesNotScheduleARepeat() throws {
        let battle = try fixture(.triad)
        let mount = try XCTUnwrap(battle.snapshot.loadout?[.volt])
        let shape = TriangleFlight.Shape.fitted(to: mount, port: 0)
        let flight = TriangleFlight(token: 22, mount: mount, port: 0, origin: .zero, direction: BattlePoint(x: 1, y: 0),
                                    speed: 470, range: 258, shape: shape, outboundScale: 1, returnScale: 1)
        var receiver = MountedWeaponRuntime(evolution: .triad)
        receiver.triangle.activeToken = 22
        battle.armory.weapons[.armR] = receiver
        let payload = WeaponFlight(mount: mount, style: .triangle, triangle: flight)
        let shot = Shot(id: 55, side: .player, velocity: .zero, radius: 18, damage: 48, position: .zero, remaining: 0,
                        hitsLeft: .max, armory: payload)
        battle.finishWeaponFlight(shot)
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.activeToken)
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.repeatAt)
        XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.kind == .triangleLatch })
    }

    func testOneTargetTakesExactlyOneOutboundHitAndOneReturnHit() throws {
        let battle = try fixture(nil)
        battle.setTriangleDockOffsets(TriangleDockOffsets(primary: .zero), for: .armR)
        addEnemy(to: battle, at: BattlePoint(x: 76, y: 0))
        var health = battle.units[0].health
        var damageTimes = [Double]()
        for _ in 0..<105 {
            advance(battle)
            let nextHealth = battle.units[0].health
            if nextHealth < health { damageTimes.append(battle.snapshot.hud.elapsed) }
            health = nextHealth
        }
        XCTAssertEqual(damageTimes.count, 2)
        guard damageTimes.count == 2 else { return }
        XCTAssertLessThan(damageTimes[0], 0.3)
        XCTAssertGreaterThan(damageTimes[1], 0.7)
    }

    func testProjectileCapacityDoesNotRemoveDockedBlade() throws {
        let battle = try fixture(.triad)
        addEnemy(to: battle, at: BattlePoint(x: 128, y: 0))
        for _ in 0..<240 {
            XCTAssertTrue(battle.addShot(side: .hostile, from: BattlePoint(x: 550, y: 0),
                                         direction: BattlePoint(x: 1, y: 0), speed: 10,
                                         damage: 1, life: 0.03, radius: 3))
        }
        advance(battle)
        XCTAssertNil(battle.armory.weapons[.armR]?.triangle.activeToken)
        XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.weapon == .volt })
        advance(battle)
        advance(battle)
        XCTAssertTrue(battle.snapshot.projectiles.contains { $0.mountPort == .triangle(0) })
    }

    private func fixture(_ evolution: EvolutionID?) throws -> Battle {
        let level = evolution == nil ? 1 : 12
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: level, evolution: evolution))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let battle = Battle(seed: 14, configuration: BattleConfiguration(bossTimeScale: 1_000, waveIntervalScale: 1_000),
                      startingLoadout: loadout, sandbox: true)
        // Replay coverage for pre-0.78 checkpoints only.
        battle.replaysPreviousArmory = true
        return battle
    }

    private func addEnemy(to battle: Battle, at point: BattlePoint) {
        battle.units.append(IskraCore.Unit(id: 9, kind: .skitter, boss: nil, maxHealth: 4_000, speed: 0,
                                          radius: 8, damage: 0, position: point, health: 4_000, shotCooldown: 60))
    }

    private func advance(_ battle: Battle) {
        battle.step(seconds: 1.0 / 60, movement: .zero)
    }
}
