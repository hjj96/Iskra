import Foundation
import XCTest
@testable import IskraCore

final class EvolutionCombatTests: XCTestCase {
    let axis = BattlePoint(x: 1, y: 0)
    let tick = 1.0 / 60

    private func field(_ move: EvolutionMove, enabled: Bool = true) throws -> Battle {
        var build = ChassisBuild()
        if let recipe = move.family?.definition.requirements {
            for r in recipe { build.fit(try XCTUnwrap(ChassisModule(part: r.part, rank: r.rank, branch: r.branch))) }
        } else {
            build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .g)))
        }
        let battle = Battle(seed: 843, configuration: .init(waveIntervalScale: 900, evolutionRules: enabled),
                            startingLoadout: .init(), startingChassis: build)
        XCTAssertEqual(battle.evolutionCombat.move, enabled ? move : nil)
        return battle
    }

    private func enemy(in battle: Battle, at p: BattlePoint, kind: EnemyKind = .skitter) {
        battle.units.append(IskraCore.Unit(id: 740 + battle.units.count, kind: kind, boss: nil, maxHealth: 300, speed: 0,
                                          radius: 8, damage: 0, position: p, health: 300, shotCooldown: 60))
    }

    func testRealPartsRequiredForMoveAndLegacyIsolation() throws {
        for move in EvolutionMove.allCases {
            _ = try field(move)
            _ = try field(move, enabled: false)
        }
        var build = ChassisBuild()
        XCTAssertTrue(build.selectWorkshopFamily(.fort))
        XCTAssertNil(build.evolutionMove)
    }

    func testBrakingAndFrontShieldConsumeOneIncomingRound() throws {
        let battle = try field(.fort)
        _ = battle.evolutionCombat.beginDash(from: .zero, direction: axis, time: 0)
        battle.evolutionCombat.land(at: .zero, time: 0)
        battle.evolutionCombat.brake(at: .zero, moving: false, time: 0.1)
        XCTAssertNil(battle.evolutionCombat.intercept(from: axis * -80, to: axis * 70, radius: 3, at: 0.2))
        XCTAssertNil(battle.evolutionCombat.intercept(from: .init(x: 50, y: 42), to: .init(x: 0, y: 42), radius: 3, at: 0.2))
        battle.time = 0.28
        for _ in 0..<2 {
            battle.addShot(side: .hostile, from: axis * 74, direction: axis * -1, speed: 900, damage: 16,
                           life: 1, radius: 3, guardable: true)
        }
        battle.moveShots(0.055)
        XCTAssertEqual(battle.snapshot.projectiles.count, 1)
        XCTAssertEqual(battle.snapshot.evolutionPose?.strength, 0)
        _ = battle.evolutionCombat.beginDash(from: .zero, direction: axis, time: 2)
        battle.evolutionCombat.land(at: .zero, time: 2.2)
        battle.evolutionCombat.brake(at: .zero, moving: false, time: 2.3)
        battle.evolutionCombat.brake(at: .zero, moving: true, time: 2.4)
        XCTAssertNil(battle.evolutionCombat.intercept(from: axis * 80, to: .zero, radius: 3, at: 2.45))
    }

    func testFollowupUsesSameButtonAndCannotChain() throws {
        let battle = try field(.interceptor)
        let initialCharges = battle.snapshot.dashCharges
        battle.step(seconds: 0.25, movement: axis.vector, dash: true)
        XCTAssertTrue(battle.snapshot.evolutionPose?.extraDash == true)
        XCTAssertEqual(battle.snapshot.dashCharges, initialCharges)
        let first = battle.position
        battle.step(seconds: 0.21, movement: axis.perpendicular.vector, dash: true)
        XCTAssertFalse(battle.snapshot.evolutionPose?.extraDash == true)
        XCTAssertEqual(battle.snapshot.dashCharges, initialCharges - 1)
        XCTAssertGreaterThan(battle.position.y - first.y, 56)
        XCTAssertLessThan(battle.position.y - first.y, 125)
        let timeout = try field(.interceptor)
        timeout.step(seconds: 0.28, movement: axis.vector, dash: true)
        timeout.step(seconds: 0.95, movement: .zero)
        XCTAssertEqual(timeout.snapshot.dashCharges, initialCharges - 1)
    }

    func testThreadFollowsRouteSlowsOnlyThreeGroundTargets() throws {
        let battle = try field(.trapper)
        _ = battle.evolutionCombat.beginDash(from: .zero, direction: axis, time: 0)
        battle.evolutionCombat.land(at: axis * 100, time: 0.22)
        enemy(in: battle, at: axis * 10, kind: .wingdrone)
        for i in 1...4 { enemy(in: battle, at: axis * Double(i * 20)) }
        enemy(in: battle, at: .init(x: 40, y: 42))
        battle.time = 0.40
        battle.advanceEvolution(dt: tick, movement: .zero, travel: .zero, dashing: false)
        XCTAssertEqual(battle.units.map { $0.slow > 0 }, [false, true, true, true, false, false])
        XCTAssertEqual(battle.snapshot.evolutionPose?.web?.catches, 3)
        XCTAssertNil(battle.snapshot.spiderDriveWeb)
        battle.time = 0.73
        battle.advanceEvolution(dt: tick, movement: .zero, travel: .zero, dashing: false)
        XCTAssertNil(battle.snapshot.evolutionPose?.web)
    }

    func testTailNeedsResolvedTravelTurnAndCooldown() throws {
        let battle = try field(.serpent)
        enemy(in: battle, at: .init(x: 32, y: 2))
        enemy(in: battle, at: .init(x: 32, y: 2), kind: .wingdrone)
        for i in 0..<30 {
            battle.time += tick
            battle.position = axis * Double(i * 2)
            battle.advanceEvolution(dt: tick, movement: axis, travel: axis * 2, dashing: false)
        }
        XCTAssertEqual(battle.snapshot.evolutionPose?.activation, 0)
        battle.position.y += 2
        battle.time += tick
        battle.advanceEvolution(dt: tick, movement: axis.perpendicular, travel: axis.perpendicular * 2, dashing: false)
        XCTAssertEqual(battle.snapshot.evolutionPose?.activation, 1)
        XCTAssertLessThan(battle.units[0].health, 300)
        XCTAssertEqual(battle.units[1].health, 300)
        battle.advanceEvolution(dt: tick, movement: axis, travel: axis * 2, dashing: false)
        XCTAssertEqual(battle.snapshot.evolutionPose?.activation, 1)
    }

    func testLanceRequiresRunUpAndOnlyFiresAtFront() throws {
        let battle = try field(.lancet)
        enemy(in: battle, at: .init(x: -100, y: 0))
        for _ in 0..<26 { battle.advanceEvolution(dt: tick, movement: axis, travel: axis * 2, dashing: false) }
        XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
        enemy(in: battle, at: .init(x: 120, y: 9))
        battle.advanceEvolution(dt: tick, movement: axis, travel: axis * 2, dashing: false)
        XCTAssertEqual(battle.snapshot.projectiles.count, 1)
        XCTAssertEqual(battle.snapshot.projectiles.first?.chassisEmitter, "lancet")
        for _ in 0..<27 { battle.advanceEvolution(dt: tick, movement: axis, travel: .zero, dashing: false) }
        XCTAssertEqual(battle.snapshot.projectiles.count, 1)
    }

    func testCarouselSpreadsRealProjectilesInOverdrive() throws {
        let battle = try field(.carousel)
        battle.overdriveRemaining = 2
        enemy(in: battle, at: axis * 108)
        battle.advanceEvolution(dt: tick, movement: axis, travel: axis, dashing: false)
        battle.advanceChassis(tick, walked: 0, motion: .zero, dashDirection: .zero, dashing: false, endedDash: false)
        let shots = battle.snapshot.projectiles.filter { $0.chassisMechanic == .miniGuns }
        XCTAssertEqual(shots.count, 2)
        XCTAssertEqual(shots.first?.chassisEmitter, shots.last?.chassisEmitter)
        XCTAssertNotEqual(shots.first?.heading, shots.last?.heading)
    }

    func testProjectionPreservesEveryOtherSocketAndNeverMutatesBuild() throws {
        let battle = try field(.fort)
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, in: .armR))
        XCTAssertTrue(loadout.equip(.blaster, in: .armL))
        let build = try XCTUnwrap(battle.chassisBuild)
        let offer = ArmoryChoicePreview(choice: .init(kind: .rankUp(.blaster), level: 2, addressedSlot: .armL),
                                         loadout: loadout, chassis: build)
        let view = try XCTUnwrap(offer.projection(chassis: build, loadout: loadout, guide: battle.currentEvolutionGuide))
        XCTAssertEqual(view.loadout[.armL]?.level, 2)
        XCTAssertEqual(view.loadout[.armR]?.level, 1)
        XCTAssertEqual(loadout[.armL]?.level, 1)
        XCTAssertEqual(view.chassis, battle.chassisBuild)
    }
}

extension EvolutionCombatTests {
    func testSweepUsesRigidLinksOnlyOncePerEnemyAndPersistsAcrossRestoring() throws {
        let battle = try field(.serpent)
        enemy(in: battle, at: .init(x: 32, y: 1))
        enemy(in: battle, at: .init(x: 64, y: -46))
        for i in 0..<30 {
            battle.time += tick
            battle.position = axis * Double(i * 2)
            battle.advanceEvolution(dt: tick, movement: axis, travel: axis * 2, dashing: false)
        }
        let lengths = try XCTUnwrap(battle.snapshot.evolutionPose?.tailJoints)
        XCTAssertEqual(lengths.count, SerpentineTail.linkCount + 1)
        var points = [Vector2]()
        for f in 0..<25 {
            battle.time += tick
            let step = f == 0 ? axis.perpendicular * 2 : .zero
            battle.position = battle.position + step
            battle.advanceEvolution(dt: tick, movement: step, travel: step, dashing: false)
            let pose = try XCTUnwrap(battle.snapshot.evolutionPose)
            let joints = pose.tailJoints
            XCTAssertEqual(joints.count, lengths.count)
            for i in 1..<joints.count {
                func distance(_ path: [Vector2]) -> Double {
                    hypot(path[i].x - path[i - 1].x, path[i].y - path[i - 1].y)
                }
                XCTAssertEqual(distance(joints), distance(lengths), accuracy: 1e-8)
            }
            if pose.strength > 0 {
                let tip = try XCTUnwrap(joints.last)
                XCTAssertEqual(tip.x + battle.position.x, pose.target.x, accuracy: 1e-7)
                XCTAssertEqual(tip.y + battle.position.y, pose.target.y, accuracy: 1e-7)
                XCTAssertEqual(pose.tailTrail.last, pose.target)
                XCTAssertLessThanOrEqual(pose.tailTrail.count, 10)
                points.append(tip)
            }
        }
        XCTAssertGreaterThan(points.count, 14)
        XCTAssertGreaterThan((points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0), 8)
        XCTAssertEqual(battle.units[0].health, 300 - 10 * battle.chassisPower, accuracy: 1e-8)
        XCTAssertEqual(battle.units[1].health, 300)
        XCTAssertTrue(battle.snapshot.evolutionPose?.tailTrail.isEmpty == true)

        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 777, configuration: SharedSortie.configuration,
                                           startingChassis: EvolutionEntry.serpent.trial.chassis)
        let active = setup.makeBattle(runID: UUID())
        for f in 0..<20 {
            active.step(seconds: tick, movement: f < 14 ? .init(x: 1) : .init(y: 1))
        }
        let save = try XCTUnwrap(active.makeCheckpoint())
        let replay = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(save)).restore()
        XCTAssertGreaterThan(try XCTUnwrap(active.snapshot.evolutionPose).strength, 0)
        XCTAssertEqual(replay.snapshot.evolutionPose, active.snapshot.evolutionPose)
        for _ in 0..<35 {
            for run in [replay, active] { run.step(seconds: tick, movement: .init(y: 1)) }
            XCTAssertEqual(replay.snapshot.evolutionPose, active.snapshot.evolutionPose)
        }
    }

    func testExhibitRunsAfterTheLatchAndHasNoBattleSideEffects() throws {
        for entry in EvolutionEntry.allCases where !entry.secret {
            let kit = entry.trial
            let stage = ChassisAssembly(id: 1, kind: entry == .serpent ? .module(.legs) : .form,
                                        before: .init(), after: kit.chassis, beforeForm: .combatUnit, afterForm: kit.chassis.form,
                                        compact: false, montageIndex: 1, montageCount: 1, startedAt: 0,
                                        discoveryKey: "test", extendedRepeat: true)
            XCTAssertEqual(stage.demonstrationMove, entry.move)
            func demo(_ t: Double, reduced: Bool = false) -> EvolutionPose? {
                stage.demonstration(at: t, origin: .init(x: 5, y: 10), heading: -0.5, scale: 1.2, reduced: reduced)
            }
            XCTAssertNil(demo(stage.commitTime))
            XCTAssertNil(demo(stage.demonstrationStart))
            XCTAssertNil(demo(stage.duration))
            let middle = (stage.demonstrationStart + stage.duration) / 2
            XCTAssertNil(demo(middle, reduced: true))
            let shot = try XCTUnwrap(demo(middle))
            XCTAssertEqual(shot.strength, 1)
            XCTAssertEqual(shot.move, entry.move)
            XCTAssertFalse(shot.extraDash)
            XCTAssertEqual(shot.activation, 0)
            XCTAssertEqual(shot.web != nil, entry == .trapper)
            XCTAssertEqual(shot.tailJoints.isEmpty, entry != .serpent)
        }
    }
}

extension EvolutionCombatTests {
    func testLighthouseNeedsAStopAndNeverStacksExistingDamageMarks() throws {
        let run = try field(.lighthouse)
        for x in [125.0, 100, 92, 83, 295] { enemy(in: run, at: axis * x) }
        run.armory.designations[run.units[3].id] = 10
        func advance(_ movement: IskraCore.BattlePoint, _ frames: Int) {
            for _ in 0..<frames {
                run.time += tick
                run.advanceEvolution(dt: tick, movement: movement, travel: movement, dashing: false)
            }
        }
        advance(.zero, 30)
        advance(axis, 3)
        advance(.zero, 30)
        XCTAssertEqual(run.snapshot.evolutionPose?.activation, 0)
        advance(.zero, 6)
        XCTAssertEqual(run.snapshot.evolutionPose?.activation, 1)
        XCTAssertEqual(run.snapshot.evolutionPose?.marks.map(\.x), [83, 92, 100])
        XCTAssertEqual(run.units.indices.map { run.chassisMarkedDamageMultiplier(at: $0) }, [1, 1.15, 1.15, 1.15, 1])
        run.units[1].position.x = 110
        run.units[2].health = 0
        XCTAssertEqual(run.snapshot.evolutionPose?.marks.map(\.x), [83, 110])
        advance(.zero, 151)
        XCTAssertEqual(run.snapshot.evolutionPose?.activation, 1)
        XCTAssertEqual(run.snapshot.evolutionPose?.marks, [])
        XCTAssertEqual(run.chassisMarkedDamageMultiplier(at: 1), 1)
        XCTAssertEqual(run.chassisMarkedDamageMultiplier(at: 3), 1.15)
    }
}
