import XCTest
@testable import IskraCore

final class RocketAudioTests: XCTestCase {
    private let tick = 1.0 / 60

    func testNearbySalvoHasOneFullFlashWithoutDroppingAnyImpacts() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 8))
        let battle = try fixture([mount])
        for x in [80.0, 88, 123, 173] {
            battle.emitWeapon(.blast, mount, from: .init(x: x, y: 11), radius: 52, duration: 0.54)
        }
        let blasts = battle.snapshot.weaponEffects.filter { $0.kind == .blast }
        XCTAssertEqual(blasts.map(\.secondaryBurst), [false, true, true, false])
        XCTAssertTrue(blasts.allSatisfy { $0.radius == 52 })
        for _ in 0..<18 { battle.step(seconds: tick, movement: .zero) }
        battle.emitWeapon(.blast, mount, from: .init(x: 80, y: 11), radius: 52, duration: 0.54)
        XCTAssertEqual(battle.snapshot.weaponEffects.last?.secondaryBurst, false)
    }

    func testMainSalvoSoundsOnceWhileMultipleTubesFire() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 8))
        let battle = try fixture([mount])
        battle.units = [enemy()]

        for _ in 0..<12 { battle.step(seconds: tick, movement: .zero) }

        let snapshot = battle.snapshot
        let tubePorts = Set(snapshot.projectiles.compactMap(\.mountPort))
        XCTAssertEqual(tubePorts, [.rocket(0), .rocket(1)])
        XCTAssertTrue(snapshot.projectiles.contains { $0.mountPort == .rocket(0) && $0.altitude > 0 })
        XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), [.launch])
        XCTAssertEqual(snapshot.rocketAudioPulses.first?.time, tick)
        XCTAssertEqual(battle.snapshot.rocketAudioPulses, snapshot.rocketAudioPulses)
    }

    func testMainSalvoWaitsForTheFirstSuccessfulTubeIfCapacityBlocksItsFirstAttempt() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 8))
        let battle = try fixture([mount])
        battle.units = [enemy()]
        for _ in 0..<240 {
            XCTAssertTrue(battle.addShot(side: .hostile, from: BattlePoint(x: -600, y: 0), direction: .zero,
                                         speed: 0, damage: 0, life: 0.02, radius: 2))
        }

        battle.step(seconds: tick, movement: .zero)
        XCTAssertTrue(battle.snapshot.rocketAudioPulses.isEmpty)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.side == .player })

        for _ in 0..<12 { battle.step(seconds: tick, movement: .zero) }

        let snapshot = battle.snapshot
        let launch = try XCTUnwrap(snapshot.rocketAudioPulses.first)
        XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), [.launch])
        XCTAssertGreaterThan(launch.time, tick)
        XCTAssertEqual(snapshot.projectiles.first { $0.side == .player }?.mountPort, .rocket(1))
    }

    func testFollowupWaveSoundsOnTheFirstTubeThatFindsAValidTarget() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 11, variant: "second"))
        let battle = try fixture([mount])
        let target = enemy()
        battle.units = [target]
        battle.armory.weapons[mount.slot] = MountedWeaponRuntime(cooldown: 30)

        var firstRocket = rocket(mount, at: target.position, salvo: 44)
        _ = battle.resolveWeaponImpact(&firstRocket, at: target.position, enemy: 0)
        XCTAssertEqual(battle.snapshot.rocketAudioPulses.map(\.cue), [.blast])
        let scheduled = battle.armory.pendingRockets
        XCTAssertGreaterThanOrEqual(scheduled.count, 3)
        let waveStart = try XCTUnwrap(scheduled.first)
        let firstLaunch = try XCTUnwrap(scheduled.dropFirst().first)

        battle.units = []
        runArmory(battle, at: waveStart.due)
        XCTAssertFalse(battle.snapshot.rocketAudioPulses.contains { $0.cue == .launch })
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)

        battle.units = [target]
        for followup in scheduled.dropFirst() { runArmory(battle, at: followup.due) }

        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.projectiles.filter { $0.style == .rocket }.count, scheduled.count - 1)
        XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), [.launch])
        XCTAssertEqual(snapshot.rocketAudioPulses.first?.time, firstLaunch.due)
    }

    func testImpactAudioUsesTheActuallyCollidedTargetAndDoesNotRepeatOnFinish() throws {
        let cases: [(EvolutionID?, EnemyKind, Bool, RocketAudioPulse.Cue)] = [
            (nil, .wingdrone, false, .blast), (.carpet, .skitter, false, .blast),
            (.skyguard, .skitter, false, .blast), (.skyguard, .wingdrone, true, .intercept),
            (.skyguard, .skitter, true, .blast), (.skyguard, .wingdrone, false, .intercept),
        ]
        for (evolution, targetKind, airLock, expected) in cases {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                     level: Armory.campaignLevelLimit, evolution: evolution))
            let battle = try fixture([mount])
            let target = enemy(kind: targetKind)
            battle.units = [target]
            var shot = rocket(mount, at: target.position, airLock: airLock)

            _ = battle.resolveWeaponImpact(&shot, at: target.position, enemy: 0)
            battle.finishWeaponFlight(shot)

            XCTAssertLessThan(battle.units[0].health, target.health)
            XCTAssertEqual(battle.snapshot.weaponEffects.filter { $0.kind == .blast }.count, 1)
            XCTAssertEqual(battle.snapshot.rocketAudioPulses.map(\.cue), [expected])
        }
    }

    func testExpiredRocketBlastsANearbyEnemyInsteadOfRegisteringADirectHit() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR, level: 8, variant: "second"))
        let battle = try fixture([mount])
        let endpoint = BattlePoint(x: 102, y: 0)
        let target = enemy(position: BattlePoint(x: 102, y: 24))
        battle.units = [target]
        addExpiringRocket(mount, to: battle, endingAt: endpoint, salvo: 44)

        battle.moveShots(tick)

        let afterBlast = battle.snapshot
        let remainingHealth = battle.units[0].health
        XCTAssertLessThan(remainingHealth, target.health)
        XCTAssertTrue(afterBlast.projectiles.isEmpty)
        XCTAssertFalse(afterBlast.weaponEffects.contains { $0.kind == .impact })
        XCTAssertEqual(afterBlast.weaponEffects.filter { $0.kind == .blast }.map(\.position), [endpoint.vector])
        XCTAssertEqual(afterBlast.rocketAudioPulses.map(\.cue), [.blast])
        XCTAssertTrue(battle.armory.pendingRockets.isEmpty)
        XCTAssertTrue(battle.armory.triggeredSalvos.isEmpty)

        battle.moveShots(tick)
        XCTAssertEqual(battle.units[0].health, remainingHealth)
        XCTAssertEqual(battle.snapshot.rocketAudioPulses, afterBlast.rocketAudioPulses)
    }

    func testRocketExpiryWithoutATargetBlastsOnceExceptForSkyguard() throws {
        let gravity = try XCTUnwrap(EquippedWeapon(weapon: .gravity, slot: .back))
        let center = BattlePoint(x: 150, y: 0)
        for evolution: EvolutionID? in [nil, .carpet, .skyguard] {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                     level: Armory.campaignLevelLimit, evolution: evolution))
            let battle = try fixture(evolution == .skyguard ? [mount, gravity] : [mount])
            if evolution == .skyguard {
                battle.addField(WeaponField(id: 190, mount: gravity, behavior: .gravity, center: center,
                                            duration: 2, radius: 25, damage: 0))
            }
            addExpiringRocket(mount, to: battle, endingAt: center)

            battle.moveShots(tick)
            battle.moveShots(tick)

            let snapshot = battle.snapshot
            XCTAssertTrue(snapshot.projectiles.isEmpty)
            XCTAssertEqual(snapshot.weaponEffects.filter { $0.kind == .blast }.map(\.position),
                           evolution == .skyguard ? [] : [center.vector])
            XCTAssertTrue(snapshot.weaponEffects.allSatisfy { $0.altitude == 0 })
            XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), evolution == .skyguard ? [] : [.blast])
            let fireFields = battle.armory.fields.filter { $0.mount.weapon == .missiles }
            XCTAssertEqual(fireFields.map(\.center), evolution == .carpet ? [center] : [])
        }
    }

    func testRocketLiftProfilesLeaveMovementAndBlastInTheGroundPlane() throws {
        let cases: [(EvolutionID?, Bool, [Double])] = [
            (nil, false, [0.967570, 12.174671, 14.884557]),
            (.carpet, false, [1.683855, 13.819633, 15.073144]),
            (.skyguard, false, [13.641975, 18.797847, 6.967097]),
            (.skyguard, true, [14.991916, 17.759850, 10.336242]),
        ]
        for (evolution, airLock, expectedLift) in cases {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                     level: Armory.campaignLevelLimit, evolution: evolution))
            let battle = try fixture([mount])
            let target = enemy(kind: airLock ? .wingdrone : .skitter, position: BattlePoint(x: 200, y: 0))
            battle.units = [target]
            XCTAssertTrue(battle.fireProjectile(mount, style: .rocket, from: .zero, direction: BattlePoint(x: 1, y: 0),
                                                speed: 240, damage: 20, life: 1, radius: 5, muzzleFlash: false) { flight in
                flight.targetID = target.id
                flight.headingRate = 12
                flight.splash = 20
                flight.splashDamage = 20
                flight.interceptorAirLock = airLock
            })

            var measuredLift: [Double] = []
            var peak = 0.0
            for frame in 1...44 {
                battle.moveShots(tick)
                let shot = try XCTUnwrap(battle.snapshot.projectiles.first)
                XCTAssertEqual(shot.position, Vector2(x: 4 * Double(frame), y: 0))
                if frame <= 3 { XCTAssertEqual(shot.altitude, 0) }
                if [9, 20, 44].contains(frame) { measuredLift.append(shot.altitude) }
                peak = max(peak, shot.altitude)
            }
            for (observed, expected) in zip(measuredLift, expectedLift) {
                XCTAssertEqual(observed, expected, accuracy: 1e-6)
            }
            XCTAssertGreaterThan(peak, try XCTUnwrap(measuredLift.last))
            XCTAssertEqual(battle.units.first?.health, target.health)

            battle.moveShots(tick)

            let snapshot = battle.snapshot
            XCTAssertTrue(snapshot.projectiles.isEmpty)
            let blast = try XCTUnwrap(snapshot.weaponEffects.first { $0.kind == .blast })
            XCTAssertEqual(blast.position, Vector2(x: 180, y: 0))
            XCTAssertEqual(blast.altitude, 0)
            let impact = try XCTUnwrap(snapshot.weaponEffects.first { $0.kind == .impact })
            XCTAssertEqual(impact.position, airLock ? target.position.vector : blast.position)
            XCTAssertEqual(impact.altitude, airLock ? 15 * 0.5 * cos(0.42) : 0, accuracy: 1e-8)
            XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), [airLock ? .intercept : .blast])
            XCTAssertLessThan(try XCTUnwrap(battle.units.first?.health), target.health)
        }
    }

    func testIgnitedSkyguardExpiryEmitsOneSilentSparkAtItsFlightEndpoint() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                 level: Armory.campaignLevelLimit, evolution: .skyguard, variant: "second"))
        let endpoint = BattlePoint(x: 150, y: 30)
        for airLock in [false, true] {
            let battle = try fixture([mount])
            let target = enemy(kind: airLock ? .wingdrone : .skitter, position: endpoint + BattlePoint(x: 0, y: 24))
            battle.units = [target]
            XCTAssertTrue(battle.fireProjectile(mount, style: .rocket, from: endpoint - BattlePoint(x: 30, y: 0),
                                                direction: BattlePoint(x: 1, y: 0), speed: 120, damage: 20,
                                                life: 14.5 * tick, radius: 5, mountPort: .rocket(1)) { flight in
                flight.targetID = target.id
                flight.splash = 20
                flight.splashDamage = 20
                flight.interceptorAirLock = airLock
                flight.salvo = 44
            })
            for _ in 0..<14 { battle.moveShots(tick) }
            let previous = try XCTUnwrap(battle.snapshot.projectiles.first)
            XCTAssertGreaterThan(previous.altitude, 0)
            XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.kind == .expirySpark })

            battle.visualTime = 15 * tick
            battle.moveShots(tick)
            battle.moveShots(tick)

            let snapshot = battle.snapshot
            XCTAssertTrue(snapshot.projectiles.isEmpty)
            XCTAssertEqual(snapshot.weaponEffects.map(\.kind), [.shot, .expirySpark])
            let spark = try XCTUnwrap(snapshot.weaponEffects.last)
            XCTAssertEqual(spark.id, previous.id)
            XCTAssertEqual(spark.position, endpoint.vector)
            let range = hypot(2.0, 24.0)
            let desired = cos(0.42) * (airLock ? 7.5 + range * 0.09 : range * 0.18)
            let finalLift = previous.altitude + (desired - previous.altitude) * tick * 13
            XCTAssertEqual(spark.altitude, finalLift, accuracy: 1e-8)
            XCTAssertEqual(spark.evolution?.definition.colorHex.lowercased(), "#8de8eb")
            XCTAssertEqual(spark.radius, 3.2)
            XCTAssertEqual(spark.duration, 0.14)
            XCTAssertEqual(spark.time, 15 * tick)
            XCTAssertFalse(spark.usesMountedOrigin)
            XCTAssertEqual(battle.units.first?.health, target.health)
            XCTAssertTrue(snapshot.rocketAudioPulses.isEmpty)
            XCTAssertTrue(battle.armory.pendingRockets.isEmpty)
            XCTAssertTrue(battle.armory.triggeredSalvos.isEmpty)
            XCTAssertTrue(battle.armory.fields.isEmpty)
        }
    }

    func testSkyguardContactOnItsLastFlightTickDoesNotEmitAnExpirySpark() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                 level: Armory.campaignLevelLimit, evolution: .skyguard))
        let battle = try fixture([mount])
        let target = enemy(kind: .wingdrone, position: BattlePoint(x: 121.5, y: 0))
        battle.units = [target]
        addExpiringRocket(mount, to: battle, endingAt: BattlePoint(x: 94, y: 0), lifetime: 4.5 * tick)
        for _ in 0..<4 { battle.moveShots(tick) }
        XCTAssertEqual(battle.units.first?.health, target.health)

        battle.moveShots(tick)

        let snapshot = battle.snapshot
        XCTAssertTrue(snapshot.projectiles.isEmpty)
        XCTAssertEqual(snapshot.weaponEffects.map(\.kind), [.impact, .blast])
        XCTAssertEqual(snapshot.rocketAudioPulses.map(\.cue), [.intercept])
        XCTAssertLessThan(try XCTUnwrap(battle.units.first?.health), target.health)
    }

    func testSkyguardDoesNotSparkBeforeIgnitionOrWhenRemovedOrBlocked() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                 level: Armory.campaignLevelLimit, evolution: .skyguard))
        let battle = try fixture([mount])
        let endpoint = BattlePoint(x: 150, y: 0)
        addExpiringRocket(mount, to: battle, endingAt: endpoint)
        battle.moveShots(tick)
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        addExpiringRocket(mount, to: battle, endingAt: endpoint, lifetime: 1, hitsLeft: 0)
        battle.moveShots(tick)
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        for _ in 0..<240 {
            XCTAssertTrue(battle.addShot(side: .hostile, from: BattlePoint(x: -600, y: 0), direction: .zero,
                                         speed: 0, damage: 0, life: tick, radius: 2))
        }
        XCTAssertFalse(battle.fireProjectile(mount, style: .rocket, from: endpoint, direction: BattlePoint(x: 1, y: 0),
                                             speed: 120, damage: 20, life: 0.1, radius: 5, mountPort: .rocket(0)))
        battle.moveShots(tick)

        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        XCTAssertTrue(battle.snapshot.weaponEffects.isEmpty)
        XCTAssertTrue(battle.snapshot.rocketAudioPulses.isEmpty)
    }

    func testCollisionOnTheLastFlightTickDoesNotAddASecondBlastOrFireField() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR,
                                                 level: Armory.campaignLevelLimit, evolution: .carpet))
        let battle = try fixture([mount])
        let target = enemy(position: BattlePoint(x: 121.5, y: 0))
        battle.units = [target]
        addExpiringRocket(mount, to: battle, endingAt: BattlePoint(x: 102, y: 0))

        battle.moveShots(tick)

        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        XCTAssertLessThan(battle.units[0].health, target.health)
        XCTAssertEqual(battle.snapshot.weaponEffects.filter { $0.kind == .impact }.count, 1)
        XCTAssertEqual(battle.snapshot.weaponEffects.filter { $0.kind == .blast }.count, 1)
        XCTAssertEqual(battle.snapshot.rocketAudioPulses.map(\.cue), [.blast])
        XCTAssertEqual(battle.armory.fields.count, 1)
    }

    func testFocusPreservesItsIncreasedExpiryRadiusAndDamage() throws {
        let gravity = try XCTUnwrap(EquippedWeapon(weapon: .gravity, slot: .back))
        let missiles = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR))
        let center = BattlePoint(x: 150, y: 0)
        let closeTarget = enemy(position: BattlePoint(x: 150, y: 24))
        let edgeTarget = enemy(position: BattlePoint(x: 190, y: 0), id: 1_001)
        let focused = try fixture([missiles, gravity])
        let noFocus = try fixture([missiles])
        focused.addField(WeaponField(id: 190, mount: gravity, behavior: .gravity, center: center,
                                     duration: 2, radius: 25, damage: 0))
        for battle in [focused, noFocus] {
            battle.units = [closeTarget, edgeTarget]
            addExpiringRocket(missiles, to: battle, endingAt: center)
            battle.moveShots(tick)
        }

        let amplified = try XCTUnwrap(focused.snapshot.weaponEffects.first { $0.kind == .blast })
        XCTAssertEqual(amplified.link, .focus)
        XCTAssertEqual(amplified.radius, 28, accuracy: 1e-8)
        XCTAssertEqual(focused.snapshot.rocketAudioPulses.map(\.cue), [.blast])
        XCTAssertEqual(noFocus.snapshot.rocketAudioPulses.map(\.cue), [.blast])
        let ordinaryDamage = closeTarget.health - noFocus.units[0].health
        XCTAssertGreaterThan(ordinaryDamage, 0)
        XCTAssertEqual(closeTarget.health - focused.units[0].health, 1.65 * ordinaryDamage, accuracy: 1e-8)
        XCTAssertLessThan(focused.units[1].health, edgeTarget.health)
        XCTAssertEqual(noFocus.units[1].health, edgeTarget.health)
    }

    func testRocketRemovedWithLifetimeRemainingDoesNotBlast() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .missiles, slot: .shR))
        let battle = try fixture([mount])
        addExpiringRocket(mount, to: battle, endingAt: BattlePoint(x: 150, y: 0), lifetime: 1, hitsLeft: 0)

        battle.moveShots(tick)

        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.kind == .blast })
        XCTAssertTrue(battle.snapshot.rocketAudioPulses.isEmpty)
    }

    func testAudioTrackIsBoundedFreshAndIndependentFromSimulationIDs() {
        let battle = Battle(seed: 6453)
        let simulationID = battle.issueID()
        for _ in 0..<40 { battle.armory.recordRocketAudio(.launch, at: battle.visualTime) }

        XCTAssertEqual(battle.snapshot.rocketAudioPulses.map(\.id), Array(9...40))
        XCTAssertEqual(battle.issueID(), simulationID + 1)
        battle.visualTime = 0.31
        XCTAssertTrue(battle.snapshot.rocketAudioPulses.isEmpty)

        battle.armory.recordRocketAudio(.blast, at: battle.visualTime)
        XCTAssertEqual(battle.snapshot.rocketAudioPulses.map(\.id), [41])
        XCTAssertEqual(battle.snapshot.rocketAudioPulses.first?.time, 0.31)
    }

    private func fixture(_ mounts: [EquippedWeapon]) throws -> Battle {
        let loadout = try XCTUnwrap(RobotLoadout(weapons: mounts))
        return Battle(seed: 6453, configuration: BattleConfiguration(bossTimeScale: 50, waveIntervalScale: 20_000),
                      startingLoadout: loadout)
    }

    private func enemy(kind: EnemyKind = .brute, position: BattlePoint = BattlePoint(x: 260, y: 0), id: Int = 1_000) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 50_000, speed: 0, radius: 15,
                       damage: 0, position: position, health: 50_000, shotCooldown: 60)
    }

    private func rocket(_ mount: EquippedWeapon, at point: BattlePoint, salvo: Int? = nil, airLock: Bool = false) -> Shot {
        var flight = WeaponFlight(mount: mount, style: .rocket, splash: 20, splashDamage: 20)
        flight.salvo = salvo
        flight.interceptorAirLock = airLock
        return Shot(id: 901, side: .player, velocity: BattlePoint(x: 100, y: 0), radius: 5,
                    damage: 20, position: point, remaining: 0, hitsLeft: 0, armory: flight)
    }

    private func addExpiringRocket(_ mount: EquippedWeapon, to battle: Battle, endingAt endpoint: BattlePoint,
                                   salvo: Int? = nil, lifetime: Double = 1.0 / 60, hitsLeft: Int = 1) {
        var flight = WeaponFlight(mount: mount, style: .rocket, splash: 20, splashDamage: 20)
        flight.salvo = salvo
        flight.ignitesGround = mount.evolution == .carpet
        let direction = BattlePoint(x: 1, y: 0)
        let speed = 120.0
        XCTAssertTrue(battle.addShot(side: .player, from: endpoint - direction * (speed * tick), direction: direction,
                                     speed: speed, damage: 20, life: lifetime, radius: 5, pierce: hitsLeft, armory: flight))
    }

    private func runArmory(_ battle: Battle, at time: Double) {
        battle.time = time
        battle.visualTime = time
        battle.runArmory(tick, walked: 0, walkingDirection: .zero)
    }
}
