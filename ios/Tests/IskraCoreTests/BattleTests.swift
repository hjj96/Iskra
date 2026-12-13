import Foundation
import XCTest
@testable import IskraCore

final class BattleTests: XCTestCase {
    private static let step = 1.0 / 60.0

    func testRustCampaignKeepsEncounterOrderAndAdvertisedTimes() {
        let map = MapID.rust.data
        XCTAssertTrue(map.isImplemented)
        XCTAssertEqual(map.bosses, [.hammer, .dockkeeper, .warden, .serpent, .hive])
        XCTAssertEqual(map.bosses.map { $0.data.appearsAt }, [180, 360, 540, 720, 900])
        XCTAssertEqual(Set(map.bosses.map { $0.data.name }).count, 5)
        XCTAssertEqual(Set(map.bosses.map { $0.data.tactic }).count, 5)
        XCTAssertEqual(MapID.campaignCases, [.rust, .cryo, .neon, .orbit, .hive])
    }

    func testDefaultTimelineDeploysFirstBossAtThreeMinutes() {
        let battle = Battle(seed: 30, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        for _ in 0..<179 { battle.step(seconds: 1, movement: .zero) }
        XCTAssertEqual(battle.snapshot.hud.elapsed, 179, accuracy: 1e-8)
        XCTAssertNil(battle.snapshot.hud.boss)
        battle.step(seconds: 1, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.elapsed, 180, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.hud.boss, .hammer)
    }

    func testSeededCombatStepsRepeatWithSameInput() {
        let first = Battle(seed: 0x15_4A)
        let second = Battle(seed: 0x15_4A)
        for frame in 0..<1_800 {
            let phase = Double(frame) * Self.step
            let movement = Vector2(x: cos(phase * 0.6) * 0.41, y: sin(phase * 0.6) * 0.41)
            advance(first, movement: movement)
            advance(second, movement: movement)
        }
        let a = first.snapshot
        let b = second.snapshot
        XCTAssertGreaterThan(a.hud.elapsed, 20)
        XCTAssertGreaterThan(a.hud.kills, 0)
        XCTAssertEqual(a, b)
    }

    func testXPFromARealKillOpensOneChoiceAndStopsCombatTime() throws {
        let battle = Battle(seed: 0x1A_0C)
        for frame in 0..<3_600 {
            let snapshot = battle.snapshot
            guard snapshot.phase == .playing else { break }
            battle.step(seconds: Self.step, movement: towardExperience(snapshot, frame: frame))
        }
        let choice = battle.snapshot
        XCTAssertEqual(choice.phase, .choosingUpgrade)
        XCTAssertGreaterThan(choice.hud.kills, 0)
        XCTAssertGreaterThan(choice.hud.level, 1)
        XCTAssertNil(choice.result)
        XCTAssertEqual(choice.upgradeChoices.count, 3)
        XCTAssertEqual(Set(choice.upgradeChoices.map(\.id)).count, 3)

        let unoffered = try XCTUnwrap(Upgrade.allCases.first { !choice.upgradeChoices.contains($0) })
        battle.choose(unoffered)
        battle.step(seconds: 0.04, movement: Vector2(x: 1, y: 1), dash: true, overdrive: true)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertEqual(battle.snapshot.hud, choice.hud)
        XCTAssertEqual(battle.snapshot.playerPosition, choice.playerPosition)
        XCTAssertEqual(battle.snapshot.upgradeChoices, choice.upgradeChoices)

        battle.choose(try XCTUnwrap(choice.upgradeChoices.first))
        for _ in 0..<30 where battle.snapshot.phase == .choosingUpgrade {
            battle.choose(try XCTUnwrap(battle.snapshot.upgradeChoices.first))
        }
        battle.step(seconds: Self.step, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertGreaterThan(battle.snapshot.hud.elapsed, choice.hud.elapsed)
    }

    func testDashConsumesChargeAndInvalidInputCannotPoisonState() {
        let battle = Battle(seed: 11)
        let before = battle.snapshot
        XCTAssertEqual(before.hud.dashProgress, 1)
        battle.step(seconds: -Self.step, movement: Vector2(x: 1, y: 0), dash: true)
        battle.step(seconds: .nan, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.elapsed, before.hud.elapsed)
        XCTAssertEqual(battle.snapshot.playerPosition, before.playerPosition)
        battle.step(seconds: Self.step, movement: Vector2(x: .infinity, y: .nan))
        XCTAssertTrue(battle.snapshot.playerPosition.x.isFinite)
        XCTAssertTrue(battle.snapshot.playerPosition.y.isFinite)

        let start = battle.snapshot.playerPosition
        battle.step(seconds: Self.step, movement: Vector2(x: 1, y: 0), dash: true)
        XCTAssertTrue(battle.snapshot.isDashing)
        XCTAssertLessThan(battle.snapshot.hud.dashProgress, 1)
        XCTAssertGreaterThan(battle.snapshot.playerPosition.x, start.x)
    }

    func testDashTravelEndsBeforeTheAssemblyPoseSettles() {
        let battle = Battle(seed: 11)
        battle.step(seconds: 0.10, movement: Vector2(x: 1), dash: true)
        let separated = battle.snapshot
        XCTAssertTrue(separated.isDashing)
        XCTAssertTrue(separated.isDashPoseActive)
        XCTAssertEqual(separated.visualTime, 0.10, accuracy: 1e-8)
        XCTAssertEqual(separated.dashHeading, 0, accuracy: 1e-8)
        XCTAssertEqual(separated.dashProgress, 0.10 / 0.22, accuracy: 1e-8)

        battle.step(seconds: 0.119, movement: .zero)
        XCTAssertTrue(battle.snapshot.isDashing)
        XCTAssertEqual(battle.snapshot.playerPosition.x, 640 * 0.219, accuracy: 1e-8)
        battle.step(seconds: 0.002, movement: .zero)
        let landing = battle.snapshot
        XCTAssertFalse(landing.isDashing)
        XCTAssertTrue(landing.isDashPoseActive)
        XCTAssertEqual(landing.dashProgress, 1, accuracy: 1e-8)
        XCTAssertEqual(landing.playerPosition.x, 640 * 0.22, accuracy: 1e-8)

        battle.step(seconds: 0.038, movement: .zero)
        XCTAssertTrue(battle.snapshot.isDashPoseActive)
        battle.step(seconds: 0.002, movement: .zero)
        XCTAssertFalse(battle.snapshot.isDashPoseActive)
        XCTAssertEqual(battle.snapshot.playerPosition, landing.playerPosition)
        XCTAssertEqual(battle.snapshot.visualTime, 0.261, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.hud.elapsed, battle.snapshot.visualTime, accuracy: 1e-8)
    }

    func testWithdrawingFreezesSimulationAndKeepsOneResult() throws {
        let battle = Battle(seed: 25)
        for _ in 0..<180 { battle.step(seconds: Self.step, movement: Vector2(x: 0.25, y: 0)) }
        battle.withdraw()
        let end = battle.snapshot
        let result = try XCTUnwrap(end.result)
        XCTAssertEqual(end.phase, .withdrawn)
        XCTAssertEqual(result.phase, .withdrawn)
        XCTAssertEqual(result.map, .rust)
        XCTAssertEqual(result.robot, .iskra)
        XCTAssertEqual(result.elapsed, end.hud.elapsed)
        XCTAssertEqual(result.scrap, end.hud.scrap)

        battle.withdraw()
        battle.step(seconds: Self.step, movement: Vector2(x: -1, y: 1), dash: true, overdrive: true)
        XCTAssertEqual(battle.snapshot.result, result)
        XCTAssertEqual(battle.snapshot.playerPosition, end.playerPosition)
    }

    func testEnemyContactCanDefeatPilotAndPreservesResult() throws {
        let battle = Battle(seed: 55)
        for _ in 0..<7_200 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            if let choice = snapshot.upgradeChoices.first {
                battle.choose(snapshot.upgradeChoices.first(where: { $0 == .servos || $0 == .magnet }) ?? choice)
            }
            let position = snapshot.playerPosition
            let nearest = snapshot.enemies.min { distance($0.position, position) < distance($1.position, position) }
            let move = nearest.map { direction(from: position, to: $0.position) } ?? .zero
            battle.step(seconds: Self.step, movement: move)
        }
        let snapshot = battle.snapshot
        let result = try XCTUnwrap(snapshot.result)
        XCTAssertEqual(result.phase, .defeated)
        XCTAssertEqual(snapshot.hud.health, 0)
        XCTAssertEqual(result.kills, snapshot.hud.kills)
        XCTAssertEqual(result.level, snapshot.hud.level)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result, result)
    }

    func testOsaUsesFasterMovementAndASeparateOrbitalWeapon() {
        let iskra = Battle(robot: .iskra, seed: 8)
        let osa = Battle(robot: .osa, seed: 8)
        let before = osa.snapshot.projectiles.filter(\.isOrbital)
        XCTAssertFalse(before.isEmpty)
        XCTAssertTrue(iskra.snapshot.projectiles.filter(\.isOrbital).isEmpty)
        XCTAssertLessThan(osa.snapshot.hud.maxHealth, iskra.snapshot.hud.maxHealth)

        for _ in 0..<18 {
            iskra.step(seconds: Self.step, movement: Vector2(x: 1))
            osa.step(seconds: Self.step, movement: Vector2(x: 1))
        }
        XCTAssertGreaterThan(osa.snapshot.playerPosition.x, iskra.snapshot.playerPosition.x)
        let after = osa.snapshot.projectiles.filter(\.isOrbital)
        XCTAssertEqual(before.map(\.id), after.map(\.id))
        XCTAssertNotEqual(before.map(\.heading), after.map(\.heading))
    }

    func testOsaOverdriveFreezesCombatForTheRevealAndAddsEightOrbitalsAtCommit() throws {
        let quietArena = BattleConfiguration(bossTimeScale: 10, waveIntervalScale: 10_000)
        let battle = Battle(robot: .osa, seed: 8, configuration: quietArena)
        for _ in 0..<850 {
            if battle.snapshot.hud.overdriveProgress >= 1 { break }
            battle.step(seconds: 1, movement: .zero)
        }
        let before = battle.snapshot
        XCTAssertEqual(before.hud.overdriveProgress, 1)
        let starterOrbit = before.projectiles.filter(\.isOrbital)
        XCTAssertEqual(starterOrbit.count, 2)
        let toward = Vector2(x: 1)

        for frame in 1...51 {
            battle.step(seconds: Self.step, movement: toward, overdrive: frame == 1)
            let snapshot = battle.snapshot
            let revealTime = Double(frame) * Self.step
            XCTAssertEqual(snapshot.visualTime, before.visualTime + revealTime, accuracy: 1e-8)
            XCTAssertEqual(snapshot.hud.elapsed, before.hud.elapsed, accuracy: 1e-8)
            XCTAssertEqual(snapshot.playerPosition, before.playerPosition)
            XCTAssertEqual(snapshot.projectiles.filter { $0.isOrbital && !$0.isOverdriveOrbital }, starterOrbit)
            XCTAssertEqual(snapshot.isOverdriven, frame >= 33)
            XCTAssertEqual(snapshot.projectiles.filter(\.isOverdriveOrbital).count, frame >= 33 ? 8 : 0)
            if frame < 51 {
                XCTAssertEqual(try XCTUnwrap(snapshot.overdriveTransitionElapsed), revealTime, accuracy: 1e-8)
            } else {
                XCTAssertNil(snapshot.overdriveTransitionElapsed)
            }
        }

        let ready = battle.snapshot
        let swarm = ready.projectiles.filter(\.isOverdriveOrbital)
        XCTAssertEqual(swarm.count, 8)
        XCTAssertEqual(Set((starterOrbit + swarm).map(\.id)).count, 10)
        for drone in swarm {
            XCTAssertEqual(distance(drone.position, ready.playerPosition), 62, accuracy: 1e-8)
        }
        XCTAssertEqual(ready.overdrivePoseProgress, 1)
        XCTAssertEqual(ready.hud.overdriveRemaining, RobotID.osa.data.overdriveDuration, accuracy: 1e-8)

        battle.step(seconds: Self.step, movement: toward)
        XCTAssertGreaterThan(battle.snapshot.playerPosition.x, ready.playerPosition.x)
        XCTAssertEqual(battle.snapshot.hud.elapsed, ready.hud.elapsed + Self.step, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.visualTime, ready.visualTime + Self.step, accuracy: 1e-8)
        XCTAssertLessThan(battle.snapshot.hud.overdriveRemaining, ready.hud.overdriveRemaining)
    }

    func testFractionalStepResumesAtTheEndOfOverdriveReveal() {
        let battle = Battle(robot: .osa, seed: 8,
                            configuration: BattleConfiguration(bossTimeScale: 10, waveIntervalScale: 10_000))
        for _ in 0..<850 where battle.snapshot.hud.overdriveProgress < 1 {
            battle.step(seconds: 1, movement: .zero)
        }
        let start = battle.snapshot
        XCTAssertEqual(start.hud.overdriveProgress, 1)
        let forward = Vector2(x: 1)
        battle.step(seconds: 0.53, movement: forward, overdrive: true)
        XCTAssertFalse(battle.snapshot.isOverdriven)
        battle.step(seconds: 0.3223, movement: forward)
        let resumed = battle.snapshot
        XCTAssertNil(resumed.overdriveTransitionElapsed)
        XCTAssertEqual(resumed.visualTime, start.visualTime + 0.8523, accuracy: 1e-8)
        XCTAssertEqual(resumed.hud.elapsed, start.hud.elapsed + 0.0023, accuracy: 1e-8)
        XCTAssertEqual(resumed.playerPosition.x, start.playerPosition.x + 0.0023 * RobotID.osa.data.moveSpeed,
                       accuracy: 1e-8)
    }

    func testBlasterReportsTheSweptContactPointAndTheRealEnemyBreak() throws {
        let battle = Battle(seed: 17)
        var previous = battle.snapshot
        for _ in 0..<240 {
            battle.step(seconds: Self.step, movement: .zero)
            let snapshot = battle.snapshot
            if let hit = snapshot.visualEvents.first(where: { $0.kind == .playerHit }) {
                let projectile = try XCTUnwrap(previous.projectiles.first { $0.side == .player })
                let debris = try XCTUnwrap(snapshot.visualEvents.first { $0.kind == .enemyBreak })
                XCTAssertGreaterThan(projectile.age, 0)
                XCTAssertEqual(hit.time, snapshot.visualTime, accuracy: 1e-8)
                XCTAssertEqual(hit.time, debris.time, accuracy: 1e-8)
                XCTAssertEqual(hit.heading, projectile.heading, accuracy: 1e-8)
                let dx = hit.position.x - projectile.position.x
                let dy = hit.position.y - projectile.position.y
                let along = dx * cos(hit.heading) + dy * sin(hit.heading)
                let across = dx * sin(hit.heading) - dy * cos(hit.heading)
                XCTAssertEqual(across, 0, accuracy: 1e-8)
                XCTAssertGreaterThan(along, 0)
                XCTAssertLessThan(along, 470 * Self.step)
                XCTAssertEqual(distance(hit.position, debris.position), hit.radius + debris.radius, accuracy: 1e-8)
                XCTAssertEqual(snapshot.hud.kills, previous.hud.kills + 1)
                return
            }
            previous = snapshot
        }
        XCTFail("The first blaster shot never hit a spawned enemy")
    }

    func testPointBlankShotStillHasAnEmissionAfterItsProjectileIsGone() throws {
        let battle = Battle(seed: 55)
        for _ in 0..<3_600 {
            let before = battle.snapshot
            guard before.result == nil else { break }
            let position = before.playerPosition
            let nearest = before.enemies.min { distance($0.position, position) < distance($1.position, position) }
            let move = nearest.map { direction(from: position, to: $0.position) } ?? .zero
            advance(battle, movement: move)
            let after = battle.snapshot
            guard let emitted = after.playerShot, emitted.id != before.playerShot?.id,
                  !after.projectiles.contains(where: { $0.id == emitted.id }) else { continue }
            XCTAssertEqual(emitted.time, after.visualTime, accuracy: 1e-8)
            XCTAssertEqual(emitted.position, after.playerPosition)
            XCTAssertEqual(distance(emitted.position, emitted.projectileOrigin), hypot(13, 5), accuracy: 1e-8)
            XCTAssertTrue(after.visualEvents.contains { $0.kind == .playerHit && $0.time == emitted.time })
            advance(battle, movement: .zero)
            XCTAssertEqual(battle.snapshot.playerShot, emitted)
            return
        }
        XCTFail("The seeded pilot never fired a shot that hit on its emission step")
    }

    func testHammerShowsChargeLaneBeforeImpactAndThenRecovery() throws {
        let battle = Battle(seed: 0x44, configuration: BattleConfiguration(bossTimeScale: 0.02, waveIntervalScale: 100))
        var warning: TelegraphState?
        var activation: TelegraphState?
        var recovered = false
        var stages: [BossPoseStage] = []
        var previousPose: BossPoseState?
        for _ in 0..<1_500 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            if snapshot.hud.boss == .hammer {
                if let pose = snapshot.bossPose {
                    XCTAssertEqual(pose.boss, .hammer)
                    if pose.stage == .recover {
                        if snapshot.hud.bossVulnerable {
                            XCTAssertEqual(snapshot.hud.bossCue?.stage, .recover)
                            XCTAssertTrue(snapshot.hud.bossCue?.hint.contains("+35%") == true)
                        }
                    } else {
                        XCTAssertEqual(snapshot.hud.bossCue?.title, "Таран")
                        XCTAssertEqual(snapshot.hud.bossCue?.stage, pose.stage)
                    }
                    XCTAssertTrue((0...1).contains(pose.progress))
                    if let previousPose, previousPose.stage == pose.stage {
                        XCTAssertGreaterThanOrEqual(pose.progress, previousPose.progress)
                    } else {
                        stages.append(pose.stage)
                    }
                    previousPose = pose
                }
                for telegraph in snapshot.telegraphs {
                    if case .lane = telegraph.shape, !telegraph.isActive, warning == nil { warning = telegraph }
                    if telegraph.id == warning?.id, telegraph.isActive { activation = telegraph }
                }
                if activation != nil && snapshot.hud.bossVulnerable {
                    recovered = true
                    break
                }
            }
            advance(battle, movement: .zero)
        }
        let displayed = try XCTUnwrap(warning)
        let active = try XCTUnwrap(activation)
        XCTAssertEqual(displayed.shape, active.shape)
        XCTAssertTrue((0...1).contains(displayed.progress))
        XCTAssertGreaterThan(active.progress, displayed.progress)
        XCTAssertTrue(recovered)
        XCTAssertEqual(stages, [.wind, .active, .recover])
    }

    func testHammerBaysAndFissuresUseTheirOwnPoseAndWarning() {
        let tuning = BattleConfiguration(bossTimeScale: 100, bossHealthScale: 30, waveIntervalScale: 500)
        let battle = Battle(seed: 55, configuration: tuning)
        battle.maxHealth = 2_000
        battle.health = 2_000
        battle.deployBoss(.hammer)
        var cueTitles = [BossPoseVariant: String]()
        for _ in 0..<1_500 {
            let snapshot = battle.snapshot
            if let pose = snapshot.bossPose, pose.stage == .wind, let variant = pose.variant {
                cueTitles[variant] = snapshot.hud.bossCue?.title
            }
            if cueTitles.count == 2 { break }
            advance(battle, movement: .zero)
        }
        XCTAssertEqual(cueTitles[.bays], "Десант")
        XCTAssertEqual(cueTitles[.fissures], "Волна разломов")
    }

    func testHammerOnlyHitsWhenItsChassisReachesTheWarnedPlayer() throws {
        let battle = Battle(seed: 0x44, configuration: BattleConfiguration(bossTimeScale: 0.02, waveIntervalScale: 1_000))
        var activation: BattleSnapshot?
        var contact: BattleSnapshot?
        for _ in 0..<1_500 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            let boss = snapshot.enemies.first { $0.boss == .hammer }
            var movement = Vector2.zero
            if let boss, snapshot.bossPose == nil, distance(boss.position, snapshot.playerPosition) < 180 {
                movement = direction(from: boss.position, to: snapshot.playerPosition)
            }
            if snapshot.bossPose?.stage == .active {
                if activation == nil { activation = snapshot }
                if let activation, snapshot.hud.health < activation.hud.health {
                    contact = snapshot
                    break
                }
            }
            advance(battle, movement: movement)
        }
        let before = try XCTUnwrap(activation)
        let after = try XCTUnwrap(contact)
        let first = try XCTUnwrap(before.enemies.first { $0.boss == .hammer })
        let last = try XCTUnwrap(after.enemies.first { $0.boss == .hammer })
        let reach = last.radius + after.playerRadius - 3
        XCTAssertTrue(before.telegraphs.contains(where: \.isActive))
        XCTAssertGreaterThan(distance(first.position, before.playerPosition), reach + 70)
        XCTAssertEqual(before.hud.health, before.hud.maxHealth)
        XCTAssertLessThanOrEqual(distance(last.position, after.playerPosition), reach + 1e-8)
        XCTAssertGreaterThan(after.hud.elapsed - before.hud.elapsed, 0.08)
    }

    func testFiveBossesCanBeCompletedThroughTheBattleLoop() throws {
        let setup = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: 0.32,
                                        waveIntervalScale: 100, restBetweenBosses: 1.5)
        let battle = Battle(seed: 0x15, configuration: setup)
        var encounters: [BossID] = []
        var sawHook = false
        var sawSeamDuringRecovery = false
        var originalSeam: TelegraphState?
        var sawAnnulus = false
        var hiveStages: [(stage: BossPoseStage, time: Double)] = []
        var hiveCell: TelegraphState?
        for frame in 0..<8_400 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            if let boss = snapshot.hud.boss, boss != encounters.last { encounters.append(boss) }
            for cue in snapshot.telegraphs {
                switch (snapshot.hud.boss, cue.shape) {
                case (.dockkeeper, .lane): sawHook = true
                case (.warden, .lane):
                    if originalSeam == nil { originalSeam = cue }
                    if cue.id == originalSeam?.id && cue.isActive && snapshot.hud.bossVulnerable {
                        XCTAssertEqual(cue.shape, originalSeam?.shape)
                        XCTAssertEqual(snapshot.telegraphs.filter { $0.id == cue.id }.count, 1)
                        sawSeamDuringRecovery = true
                    }
                case (.serpent, .ring(let center, let inner, let outer)):
                    if !sawAnnulus, let boss = snapshot.enemies.first(where: { $0.boss == .serpent }) {
                        XCTAssertEqual(distance(center, boss.position), (inner + outer) / 2, accuracy: 1e-8)
                        sawAnnulus = true
                    }
                case (.hive, .safe) where hiveStages.count < 5:
                    if let hiveCell { XCTAssertEqual(cue.id, hiveCell.id) }
                    else { hiveCell = cue }
                default: break
                }
            }
            if let pose = snapshot.bossPose, pose.boss == .hive, hiveStages.count < 5, hiveStages.last?.stage != pose.stage {
                hiveStages.append((pose.stage, snapshot.hud.elapsed))
            }
            if let upgrade = snapshot.upgradeChoices.first {
                battle.choose(snapshot.upgradeChoices.first(where: { $0 == .repair }) ?? upgrade)
            }
            let movement = circleBoss(snapshot, frame: frame)
            battle.step(seconds: Self.step, movement: movement,
                        overdrive: snapshot.hud.overdriveProgress == 1 && snapshot.hud.boss != nil)
        }
        let snapshot = battle.snapshot
        let result = try XCTUnwrap(snapshot.result,
                                   "Elapsed \(snapshot.hud.elapsed), bosses \(snapshot.hud.bossesDefeated), remaining health \(snapshot.hud.health)")
        XCTAssertEqual(encounters, MapID.rust.data.bosses)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.bossesDefeated, 5)
        XCTAssertGreaterThan(result.scrap, 0)
        XCTAssertEqual(snapshot.hud.bossesDefeated, result.bossesDefeated)
        XCTAssertTrue(sawHook)
        XCTAssertTrue(sawSeamDuringRecovery)
        XCTAssertTrue(sawAnnulus)
        XCTAssertNotNil(hiveCell)
        XCTAssertEqual(hiveStages.map(\.stage), [.wind, .active, .wind, .active, .recover])
        if hiveStages.count == 5 {
            XCTAssertEqual(hiveStages[2].time - hiveStages[1].time, 0.23, accuracy: Self.step)
            XCTAssertEqual(hiveStages[3].time - hiveStages[2].time, 0.86, accuracy: Self.step)
            XCTAssertEqual(hiveStages[4].time - hiveStages[3].time, 0.23, accuracy: Self.step)
        }
    }

    private func advance(_ battle: Battle, movement: Vector2) {
        if let choice = battle.snapshot.upgradeChoices.first {
            battle.choose(choice)
        }
        battle.step(seconds: Self.step, movement: movement)
    }

    private func towardExperience(_ snapshot: BattleSnapshot, frame: Int) -> Vector2 {
        let point = snapshot.playerPosition
        let candidate = snapshot.pickups.filter { $0.kind == .experience }.min {
            distance($0.position, point) < distance($1.position, point)
        }
        if let candidate {
            return direction(from: point, to: candidate.position)
        }
        let phase = Double(frame) * Self.step * 0.6
        return Vector2(x: cos(phase) * 0.3, y: sin(phase) * 0.3)
    }

    private func circleBoss(_ snapshot: BattleSnapshot, frame: Int) -> Vector2 {
        let point = snapshot.playerPosition
        guard let boss = snapshot.enemies.first(where: { $0.boss != nil }) else {
            return towardExperience(snapshot, frame: frame)
        }
        let radial = direction(from: boss.position, to: point)
        let radius = distance(point, boss.position)
        let preferredRadius = boss.boss == .serpent ? 230.0 : 160.0
        let correction = max(-0.9, min(0.9, (preferredRadius - radius) / 80))
        let orbit = Vector2(x: -radial.y * 0.85 + radial.x * correction,
                            y: radial.x * 0.85 + radial.y * correction)
        guard boss.boss == .serpent else { return orbit }
        return steerAroundSerpent(snapshot, orbit: orbit)
    }

    private func steerAroundSerpent(_ snapshot: BattleSnapshot, orbit: Vector2) -> Vector2 {
        let point = snapshot.playerPosition
        let joints = snapshot.enemies.filter { $0.serpentBody != nil }
        let venom = snapshot.projectiles.filter(\.isSerpentVenom)
        let candidates = (0..<16).map { index in
            let angle = Double(index) * .pi / 8
            let direction = Vector2(x: cos(angle), y: sin(angle))
            let end = Vector2(x: point.x + 37 * direction.x, y: point.y + 37 * direction.y)
            let edge = Battle.halfArena - max(abs(end.x), abs(end.y))
            var score = 32 * (direction.x * orbit.x + direction.y * orbit.y) - max(0, 40 - edge) * 2
            for joint in joints {
                score -= max(0, 68 - distance(end, joint.position)) * 1.85
            }
            for round in venom {
                let ahead = Vector2(x: round.position.x + cos(round.heading) * 37,
                                    y: round.position.y + sin(round.heading) * 37)
                score -= max(0, 33 - distance(end, ahead)) * 2.4
            }
            return (direction: direction, score: score)
        }
        return candidates.max { $0.score < $1.score }?.direction ?? orbit
    }

    private func distance(_ a: Vector2, _ b: Vector2) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func direction(from point: Vector2, to target: Vector2) -> Vector2 {
        let length = distance(point, target)
        guard length > 0 else { return .zero }
        return Vector2(x: (target.x - point.x) / length, y: (target.y - point.y) / length)
    }
}
