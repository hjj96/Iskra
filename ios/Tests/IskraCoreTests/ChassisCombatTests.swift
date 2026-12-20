import XCTest
@testable import IskraCore

final class ChassisCombatTests: XCTestCase {
    func testPadSwingsShareGroundTargetsAcrossEightHeadingsAndDashLandings() throws {
        let build = try XCTUnwrap(ChassisBuild(modules: [
            try XCTUnwrap(ChassisModule(part: .arms, rank: 5, branch: .e)),
            try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .f))
        ]))
        for heading in 0..<8 {
            let facing = BattlePoint(angle: Double(heading) * .pi / 4)
            let motion = facing.perpendicular
            for landing in [false, true] {
                let battle = Battle(seed: 712, startingLoadout: RobotLoadout(), sandbox: true, startingChassis: build)
                battle.facing = facing
                battle.position = BattlePoint(x: 25, y: -70)
                // Put one target inside both sectors while the robot strafes.
                let enemy = battle.position + (facing + motion) * 28
                addEnemy(to: battle, id: 501, x: enemy.x, y: enemy.y)
                battle.advanceChassis(1.0 / 60, walked: 2, motion: motion, dashDirection: motion,
                                      dashing: landing, endedDash: landing)
                let swings = battle.snapshot.chassisEffects.filter { $0.kind == .swing }
                for mechanic in [ChassisMechanic.shove, .interrupt] {
                    let pair = swings.filter { $0.mechanic == mechanic }
                    let pad = mechanic == .shove ? "shovePad" : "interruptPad"
                    XCTAssertEqual(Set(pair.compactMap(\.emitter)), [pad + "L", pad + "R"])
                    let direction = mechanic == .shove || landing ? motion : facing
                    let radius = mechanic == .shove ? 86.0 : landing ? 90.0 : 76.0
                    let ground = battle.position + direction * radius
                    for swing in pair {
                        XCTAssertEqual(swing.target.x, ground.x, accuracy: 1e-8)
                        XCTAssertEqual(swing.target.y, ground.y, accuracy: 1e-8)
                    }
                }
            }
        }
    }

    func testVisorEmitsFromBothEyesButAppliesOneHit() throws {
        let battle = try fixture(.head, .c, rank: 3)
        addEnemy(to: battle, id: 501, x: 120, y: 0)
        advance(battle, seconds: 0.1)
        let beams = battle.snapshot.chassisEffects.filter { $0.mechanic == .visor && $0.kind == .beam }
        XCTAssertEqual(Set(beams.compactMap(\.emitter)), ["eyeL", "eyeR"])
        XCTAssertTrue(beams.allSatisfy { $0.target == Vector2(x: 120, y: 0) })
        let health = try XCTUnwrap(battle.snapshot.enemies.first?.health)
        XCTAssertEqual(300 - health, 14 * battle.chassisPower, accuracy: 1e-8)
    }

    func testAuxiliaryBarrelsFollowTheTorsoAcrossTheBearingSeam() {
        var gun = ChassisGunRuntime(cooldown: 0, angle: -1)
        gun.track(-Double.pi+0.12, torso:.pi-0.21, dt:0.1)
        XCTAssertEqual(gun.swivel,0.33,accuracy:1e-8)
        gun.track(.pi-0.55, torso:-Double.pi+0.11, dt:0.1)
        XCTAssertEqual(gun.swivel,-0.52,accuracy:1e-8)
        gun.track(nil,torso:1.75,dt:0.1)
        XCTAssertEqual(gun.swivel,0)
        XCTAssertEqual(gun.angle,-1)
    }

    func testMultiArmProjectilesOriginateAtAllSixFittedBarrelEmitters() throws {
        let battle = try fixture(.arms, .c, rank: 5)
        for index in 0 ..< 6 { addEnemy(to: battle, id: 510 + index, x: 155, y: Double(index - 3) * 34) }
        advance(battle, seconds: 0.24)
        XCTAssertEqual(battle.snapshot.chassisGuns.count, 6)
        var launchers = Set<String>()
        var launchPositions = Set<String>()
        for _ in 0 ..< 30 {
            for shot in battle.snapshot.projectiles where shot.chassisMechanic == .miniGuns {
                if let emitter = shot.chassisEmitter { launchers.insert(emitter) }
                if let point = shot.launchOrigin { launchPositions.insert("\(point.x),\(point.y)") }
            }
            advance(battle, seconds: 1.0 / 60)
        }
        XCTAssertEqual(launchers, Set((0 ..< 6).map { "mg\($0)" }))
        XCTAssertGreaterThanOrEqual(launchPositions.count, 6)
        XCTAssertTrue(battle.snapshot.enemies.contains { $0.health < 300 })
    }

    func testSpiderStingsFromAToeAndLandsWithWebAndExpandingHit() throws {
        let battle = try fixture(.legs, .c, rank: 5)
        addEnemy(to: battle, id: 521, x: 30, y: 4)
        addEnemy(to: battle, id: 522, x: 188, y: 15)
        advance(battle, seconds: 1.0 / 60)
        let stinger = try XCTUnwrap(battle.snapshot.chassisEffects.first { $0.mechanic == .spiderSting })
        XCTAssertTrue(try XCTUnwrap(stinger.emitter).hasPrefix("ankle"))
        XCTAssertGreaterThan(battle.units[0].corrosion, 0)
        let direction = Vector2(x: 1)
        battle.step(seconds: 0.15, movement: direction, dash: true)
        XCTAssertTrue(battle.snapshot.isDashing)
        XCTAssertGreaterThan(battle.snapshot.chassisLift, 18)
        advance(battle, seconds: 0.5)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertEqual(battle.snapshot.chassisLift, 0)
        XCTAssertTrue(battle.snapshot.chassisEffects.contains { $0.mechanic == .spiderLeap && $0.kind == .zone })
        XCTAssertGreaterThan(battle.units[1].slow, 0)
        XCTAssertLessThan(battle.units[1].health, 300)
    }

    func testSpiderWalkUsesResolvedDistanceWhenPushingAgainstArenaWall() throws {
        let battle = try fixture(.legs, .c, rank: 3)
        let start = Battle.halfArena - Battle.playerRadius - 0.75
        battle.position = BattlePoint(x: start, y: 0)
        let frame = 1.0 / 60
        let blend = 1 - exp(-19 * frame)
        let speed = battle.undilatedWalkingSpeed
        let east = Vector2(x: 1)
        battle.step(seconds: frame, movement: east)
        let partiallyBlocked = try XCTUnwrap(battle.snapshot.spiderGait)
        let distance = battle.snapshot.playerPosition.x - start
        XCTAssertEqual(distance, 0.75, accuracy: 1e-8)
        XCTAssertEqual(partiallyBlocked.travel, distance / (1.12 * 1.22), accuracy: 1e-8)
        XCTAssertEqual(partiallyBlocked.weight, blend * distance / (speed * frame), accuracy: 1e-8)

        battle.step(seconds: frame, movement: east)
        let blocked = try XCTUnwrap(battle.snapshot.spiderGait)
        XCTAssertEqual(blocked.travel, partiallyBlocked.travel)
        XCTAssertEqual(blocked.weight, partiallyBlocked.weight * (1 - blend), accuracy: 1e-8)
    }

    func testSpiderCompressionCommitsAtLandingAndEndsAfterPoint18Seconds() throws {
        let battle = try fixture(.legs, .c, rank: 5)
        battle.step(seconds: 0.35, movement: Vector2(x: 1), dash: true)
        XCTAssertTrue(battle.snapshot.isDashing)
        XCTAssertNil(battle.snapshot.spiderGait?.touchdownAt)
        XCTAssertEqual(battle.snapshot.spiderGait?.travel, 0)

        battle.step(seconds: 1.0 / 60, movement: .zero)
        let landing = try XCTUnwrap(battle.snapshot.spiderGait)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertEqual(landing.touchdownAt, battle.snapshot.hud.elapsed)
        XCTAssertEqual(landing.compression, 0)
        XCTAssertEqual(battle.snapshot.chassisLift, 0)
        XCTAssertTrue(battle.snapshot.chassisEffects.contains { $0.mechanic == .spiderLeap && $0.kind == .zone })

        battle.step(seconds: 0.036, movement: .zero)
        let compressed = try XCTUnwrap(battle.snapshot.spiderGait)
        XCTAssertEqual(compressed.touchdownAt, landing.touchdownAt)
        XCTAssertEqual(compressed.compression, 1, accuracy: 1e-8)
        XCTAssertEqual(compressed.groundBodyLift, compressed.bodyBob - 2.45, accuracy: 1e-8)
        battle.step(seconds: 0.147, movement: .zero)
        XCTAssertNil(battle.snapshot.spiderGait?.touchdownAt)
        XCTAssertEqual(battle.snapshot.spiderGait?.compression, 0)

        let hovering = try fixture(.legs, .c, rank: 5)
        var build = try XCTUnwrap(hovering.snapshot.chassis)
        build.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .c)))
        hovering.applyChassis(build)
        hovering.step(seconds: 0.15, movement: Vector2(x: 1))
        XCTAssertEqual(hovering.snapshot.spiderGait?.weight, 0)
        XCTAssertEqual(hovering.snapshot.spiderGait?.travel, 0)
        hovering.step(seconds: 0.18, movement: Vector2(x: 1), dash: true)
        XCTAssertEqual(try XCTUnwrap(hovering.snapshot.spiderLeap).lift, 26, accuracy: 1e-8)
        hovering.step(seconds: 0.24, movement: .zero)
        XCTAssertNotNil(hovering.snapshot.spiderGait?.touchdownAt)
        XCTAssertEqual(hovering.snapshot.spiderGait?.compression, 0)
    }

    func testSpiderLeapSineUsesRealOriginAndASecondAcceptedTakeoffDuringRecovery() throws {
        let battle = try fixture(.legs, .c, rank: 5)
        battle.step(seconds: 0.08, movement: Vector2(x: 1))
        let origin = battle.snapshot.playerPosition
        let start = battle.snapshot.hud.elapsed
        let groundWeight = try XCTUnwrap(battle.snapshot.spiderGait).weight
        XCTAssertGreaterThan(groundWeight, 0)

        battle.step(seconds: 0.09, movement: Vector2(x: 1), dash: true)
        let first = try XCTUnwrap(battle.snapshot.spiderLeap)
        XCTAssertEqual(first.origin, origin)
        XCTAssertEqual(first.takeoffAt, start)
        XCTAssertEqual(first.heading, 0)
        XCTAssertEqual(first.duration, 0.36)
        XCTAssertEqual(first.elapsed, 0.09, accuracy: 1e-8)
        XCTAssertEqual(first.progress, 0.25, accuracy: 1e-8)
        XCTAssertEqual(first.fold, sin(.pi / 4), accuracy: 1e-8)
        XCTAssertEqual(first.lift, battle.snapshot.chassisLift, accuracy: 1e-8)
        let residual = try XCTUnwrap(battle.snapshot.spiderGait).weight
        XCTAssertGreaterThan(residual, 0)
        XCTAssertLessThan(residual, groundWeight)

        let apex = first.sample(at: start + 0.18)
        XCTAssertEqual(apex.fold, 1, accuracy: 1e-8)
        XCTAssertEqual(apex.lift, 26, accuracy: 1e-8)
        XCTAssertEqual(first.sample(at: start - 0.01).lift, 0)
        XCTAssertEqual(first.sample(at: start + 0.36).lift, 0)
        XCTAssertNil(battle.snapshot.spiderGait?.touchdownAt)

        let charges = battle.snapshot.dashCharges
        battle.step(seconds: 0.06, movement: Vector2(y: 1), dash: true)
        XCTAssertEqual(battle.snapshot.dashCharges, charges)
        XCTAssertEqual(battle.snapshot.spiderLeap?.takeoffAt, start)
        battle.step(seconds: 0.22, movement: .zero)
        let landed = battle.snapshot
        XCTAssertNil(landed.spiderLeap)
        XCTAssertTrue(landed.isDashPoseActive)
        let touchdown = try XCTUnwrap(landed.spiderGait?.touchdownAt)
        XCTAssertGreaterThanOrEqual(touchdown + 1e-8, start + 0.36)
        XCTAssertLessThan(touchdown - start, 0.36 + 1.0 / 60)

        battle.step(seconds: 0.03, movement: Vector2(y: 1), dash: true)
        let second = try XCTUnwrap(battle.snapshot.spiderLeap)
        XCTAssertEqual(second.takeoffAt, landed.hud.elapsed)
        XCTAssertEqual(second.origin, landed.playerPosition)
        XCTAssertEqual(second.heading, .pi / 2, accuracy: 1e-8)
        XCTAssertEqual(second.progress, 0.03 / 0.36, accuracy: 1e-8)
        XCTAssertGreaterThan(second.takeoffAt, touchdown)
    }

    func testSpiderLeapProtectsAfterTouchdownUntilItsAuthoredPoint45Seconds() throws {
        let battle = try fixture(.legs, .c, rank: 5, sandbox: false)
        battle.step(seconds: 0.37, movement: Vector2(x: 1), dash: true)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertEqual(battle.immunity, 0.08, accuracy: 1e-8)
        let health = battle.snapshot.hud.health
        battle.step(seconds: 0.07, movement: .zero)
        battle.addShot(side: .hostile, from: battle.position, direction: .zero,
                       speed: 0, damage: 30, life: 0.1, radius: 2)
        battle.step(seconds: 0.005, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.health, health)
        XCTAssertEqual(battle.immunity, 0.005, accuracy: 1e-8)
        battle.addShot(side: .hostile, from: battle.position, direction: .zero,
                       speed: 0, damage: 30, life: 0.1, radius: 2)
        battle.step(seconds: 0.006, movement: .zero)
        XCTAssertLessThan(battle.snapshot.hud.health, health)

        let ordinary = try fixture(.legs, .c, rank: 3)
        ordinary.step(seconds: 0.24, movement: Vector2(x: 1), dash: true)
        XCTAssertNil(ordinary.snapshot.spiderLeap)
        XCTAssertEqual(ordinary.immunity, 0.10, accuracy: 1e-8)
    }

    func testAddingSpiderLeapPartDuringOrdinaryDashDoesNotFakeTakeoffOrLanding() throws {
        let battle = try fixture(.legs, .c, rank: 3)
        battle.step(seconds: 0.10, movement: Vector2(x: 1), dash: true)
        XCTAssertTrue(battle.snapshot.isDashing)
        var build = try XCTUnwrap(battle.snapshot.chassis)
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .c)))
        battle.applyChassis(build)
        battle.step(seconds: 0.04, movement: .zero)
        XCTAssertNil(battle.snapshot.spiderLeap)
        XCTAssertEqual(battle.snapshot.chassisLift, 0)
        battle.step(seconds: 0.11, movement: .zero)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertNil(battle.snapshot.spiderGait?.touchdownAt)
        XCTAssertFalse(battle.snapshot.chassisEffects.contains { $0.mechanic == .spiderLeap })
        XCTAssertEqual(battle.immunity, 0.09, accuracy: 1e-8)
    }

    func testReverseTurbineEmitsArrivalPulseWithoutDamagingTargets() throws {
        let battle = try fixture(.legs, .e, rank: 4, variant: "reverse")
        addEnemy(to: battle, id: 531, x: 172, y: 0)
        battle.step(seconds: 0.24, movement: Vector2(x: 1), dash: true)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertTrue(battle.snapshot.chassisEffects.contains { $0.mechanic == .turbineReversal && $0.kind == .blast })
        XCTAssertGreaterThan(battle.units[0].impulse.x, 100)
        XCTAssertEqual(battle.units[0].health, 300)
    }

    func testPhaseDashDealsDamageAtBothEndsAndMovesFullSourceDistance() throws {
        let battle = try fixture(.legs, .b, rank: 5)
        addEnemy(to: battle, id: 541, x: 30, y: 0)
        addEnemy(to: battle, id: 542, x: 190, y: 0)
        battle.step(seconds: 1.0 / 60, movement: Vector2(x: 1), dash: true)
        XCTAssertGreaterThanOrEqual(battle.snapshot.playerPosition.x, 160)
        XCTAssertNil(battle.snapshot.spiderGait)
        XCTAssertNil(battle.snapshot.spiderLeap)
        XCTAssertEqual(battle.snapshot.chassisEffects.filter { $0.kind == .blast && $0.mechanic == .phaseBlink }.count, 2)
        XCTAssertTrue(battle.units.allSatisfy { $0.health < 300 })
    }

    func testMovingMineLayerArmsAndDetonatesAgainstGroundTarget() throws {
        let battle = try fixture(.back, .i, rank: 3)
        addEnemy(to: battle, id: 551, x: 137, y: 0)
        advance(battle, seconds: 1.2, movement: Vector2(x: 1))
        XCTAssertTrue(battle.snapshot.chassisEffects.contains { $0.mechanic == .mineLayer && $0.kind == .zone })
        advance(battle, seconds: 0.54)
        XCTAssertLessThan(battle.units[0].health, 300)
    }

    func testPhoenixAbsorbsFirstHitAndRebuildsOnceAfterLethalDamage() throws {
        let battle = try fixture(.core, .b, rank: 5, sandbox: false)
        let before = battle.snapshot.hud.health
        let direction = BattlePoint(x: -1, y: 0)
        battle.addShot(side: .hostile, from: BattlePoint(x: 19, y: 0), direction: direction,
                       speed: 480, damage: 300, life: 1, radius: 5)
        advance(battle, seconds: 0.1)
        XCTAssertEqual(battle.snapshot.hud.health, before)
        XCTAssertTrue(battle.snapshot.chassisEffects.contains { $0.mechanic == .phoenix && $0.kind == .shield })

        advance(battle, seconds: 0.65)
        battle.addShot(side: .hostile, from: BattlePoint(x: 19, y: 0), direction: direction,
                       speed: 480, damage: 300, life: 1, radius: 5)
        advance(battle, seconds: 1.0 / 60)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertEqual(battle.snapshot.hud.health, battle.snapshot.hud.maxHealth * 0.6, accuracy: 1e-8)
        XCTAssertTrue(battle.chassisCombat.phoenixUsed)
    }

    func testOpenFrameConsumesOnlyOneCompatibleSwap() throws {
        let build = try XCTUnwrap(ChassisBuild(modules: [
            try XCTUnwrap(ChassisModule(part: .core, rank: 5, branch: .c))
        ]))
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.cannon, in: .armR))
        XCTAssertTrue(loadout.equip(.beltgun, in: .armL))
        let battle = Battle(seed: 611, startingLoadout: loadout, startingChassis: build)
        XCTAssertFalse(battle.repositionChassisWeapon(.cannon, to: .chest))
        XCTAssertEqual(battle.chassisWeaponMovesRemaining, 1)
        XCTAssertTrue(battle.repositionChassisWeapon(.cannon, to: .armL))
        XCTAssertEqual(battle.chassisWeaponMovesRemaining, 0)
        XCTAssertEqual(battle.snapshot.loadout?[.armL]?.weapon, .cannon)
        XCTAssertEqual(battle.snapshot.loadout?[.armR]?.weapon, .beltgun)
        XCTAssertFalse(battle.repositionChassisWeapon(.cannon, to: .armR))
    }

    private func fixture(_ part: ChassisPart, _ branch: ChassisBranchID, rank: Int, variant: String? = nil,
                         sandbox: Bool = true) throws -> Battle {
        let module = try XCTUnwrap(ChassisModule(part: part, rank: rank, branch: branch, variant: variant))
        let build = try XCTUnwrap(ChassisBuild(modules: [module]))
        return Battle(seed: 712, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
                      startingLoadout: RobotLoadout(), sandbox: sandbox, startingChassis: build)
    }

    private func addEnemy(to battle: Battle, id: Int, x: Double, y: Double) {
        battle.units.append(IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 300, speed: 0, radius: 8,
                                          damage: 0, position: BattlePoint(x: x, y: y), health: 300, shotCooldown: 60))
    }

    private func advance(_ battle: Battle, seconds: Double, movement: Vector2 = .init()) {
        for _ in 0 ..< Int((seconds * 60).rounded()) {
            battle.step(seconds: 1.0 / 60, movement: movement)
        }
    }
}
