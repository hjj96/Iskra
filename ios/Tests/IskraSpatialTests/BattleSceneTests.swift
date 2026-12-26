import XCTest
@testable import IskraCore
@testable import IskraSpatial

/// Exercise the production simulation and the buffers handed to Metal together.
/// No screenshot fixtures or test-only rendering path.
final class BattleSceneTests: XCTestCase {
    private let slowWaves = BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)

    func testPresentationTracksShownFramesWithoutMixingPausesOrDroppedDrawables() throws {
        var meter = DisplayPacing()
        let wave = SceneFramePacing.Phase.wave(afterBosses: 1)
        let a = meter.submit(phase: wave, enemies: 40, shots: 19)
        let b = meter.submit(phase: wave, enemies: 41, shots: 21)
        let c = meter.submit(phase: wave, enemies: 42, shots: 23)
        let d = meter.submit(phase: .fitting, enemies: 43, shots: 23)
        XCTAssertTrue(meter.presented(a, at: 1).isEmpty)
        XCTAssertTrue(meter.presented(d, at: 1.075).isEmpty)
        XCTAssertTrue(meter.presented(c, at: 1.060).isEmpty)
        let report = try XCTUnwrap(meter.presented(b, at: 0).first)
        XCTAssertEqual(report.phase, wave)
        XCTAssertEqual(report.count, 2)
        XCTAssertEqual(report.over50MS, 1)
        XCTAssertEqual(report.worstMS, 60, accuracy: 0.0001)
        XCTAssertEqual(report.enemiesAtWorst, 40)
        XCTAssertEqual(report.peakProjectiles, 23)
        XCTAssertTrue(meter.presented(d, at: 1.5).isEmpty)
        let late = meter.submit(phase: .fitting, enemies: 3, shots: 1)
        XCTAssertNil(meter.finish())
        let e = meter.submit(phase: .chassis, enemies: 20, shots: 0)
        let f = meter.submit(phase: .chassis, enemies: 20, shots: 0)
        XCTAssertTrue(meter.presented(e, at: 101).isEmpty)
        XCTAssertTrue(meter.presented(late, at: 1.1).isEmpty)
        XCTAssertTrue(meter.presented(f, at: 101.016).isEmpty)
        let resumed = try XCTUnwrap(meter.finish())
        XCTAssertEqual(resumed.count, 1)
        XCTAssertEqual(resumed.peakEnemies, 20)
        XCTAssertEqual(resumed.meanMS, 16, accuracy: 0.0001)
    }

    func testMissingMetalCallbackCannotBlockTheRestOfTheSession() throws {
        var meter = DisplayPacing()
        for i in 1...20 {
            let frame = meter.submit(phase: .wreck, enemies: 4, shots: 2)
            if i != 4 { XCTAssertTrue(meter.presented(frame, at: Double(i) / 60).isEmpty) }
        }
        let report = try XCTUnwrap(meter.finish())
        XCTAssertEqual(report.count, 18)
        XCTAssertEqual(report.overBudget, 1)
        XCTAssertEqual(report.worstMS, 1000 / 30, accuracy: 0.0001)
    }

    private func signature(_ mesh: SpatialMesh) -> Int {
        var hash = Hasher()
        for v in mesh.solids where v.p.w < 0.5 {
            hash.combine(v.p.x.bitPattern)
            hash.combine(v.p.y.bitPattern)
            hash.combine(v.p.z.bitPattern)
        }
        return hash.finalize()
    }

    private func verify(_ mesh: SpatialMesh, _ context: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(mesh.edges.isEmpty, context, file: file, line: line)
        XCTAssertGreaterThan(mesh.solids.count, 6, context, file: file, line: line)
        for group in [mesh.solids, mesh.glass, mesh.light] {
            XCTAssertTrue(group.count.isMultiple(of: 3), context, file: file, line: line)
            XCTAssertTrue(group.allSatisfy {
                $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite && $0.color.w.isFinite
            }, context, file: file, line: line)
        }
    }

    @MainActor func testInstallingRackPausesCombatAndThenReturnsCamera() async throws {
        var chassis = ChassisBuild(robot: .iskra)
        for part: ChassisPart in [.head, .legs, .back] {
            chassis.fit(try XCTUnwrap(ChassisModule(part: part, rank: 1)))
        }
        let battle = Battle(seed: 18, configuration: slowWaves, armoryEnabled: true, startingChassis: chassis)
        battle.drop(.experience, at: .zero, value: 10)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let pick = try XCTUnwrap(battle.snapshot.armoryChoices.first {
            if case .equip(.missiles, _) = $0.kind { return true }
            return false
        })
        let scene = BattleScene(map: .rust, robot: .iskra, seed: 18, restoredBattle: battle)
        await scene.prepareForDisplay()
        scene.attach()
        defer { scene.detach() }
        scene.setSuspended(false)
        let start = scene.frame.span.width
        let combatTime = scene.currentSnapshot.visualTime
        scene.chooseArmory(pick)
        XCTAssertNotNil(scene.fittingMount)
        var closest = start
        var poses = Set<Int>()
        var count = 0
        for i in 0..<200 {
            scene.update(1 + Double(i) / 60)
            closest = min(closest, scene.frame.span.width)
            XCTAssertEqual(scene.currentSnapshot.visualTime, combatTime)
            if scene.fittingMount == nil { break }
            count += 1
            if (i % 9) == 1 {
                verify(scene.frame.mesh, "rack installation \(i)")
                poses.insert(signature(scene.frame.mesh))
                await Task.yield()
            }
        }
        XCTAssertGreaterThan(count, 60)
        XCTAssertNil(scene.fittingMount)
        XCTAssertGreaterThan(poses.count, 8)
        XCTAssertLessThan(closest, start * 0.45)
        XCTAssertEqual(scene.frame.span.width, start, accuracy: 1)
        XCTAssertTrue(scene.currentSnapshot.loadout?.weapons.contains { $0.weapon == .missiles } == true)
        XCTAssertTrue(scene.missingModels.isEmpty)
        scene.update(6)
        scene.update(6.05)
        XCTAssertGreaterThan(scene.currentSnapshot.visualTime, combatTime)
    }

    @MainActor func testSocketsStaySolidAtTheHandoffOnEveryStarter() async throws {
        for robot in RobotID.allCases {
            let hero = LiveHeroMeshPresentation(family: .mixedHero)
            let scale = Float(ChassisGait.modelScale(robot: robot, formScale: 1))
            var gear = RobotLoadout()
            _ = gear.equip(.blaster, in: .armR)
            _ = gear.equip(.flamer, in: .armL)
            let fit = try XCTUnwrap(LiveMixedHeroFit.match(robot: robot,
                chassis: ChassisBuild(robot: robot), loadout: gear))
            let fixture = SpatialMesh()
            for heading in 0..<8 {
                let yaw = Double(heading) * .pi / 4
                let pose = LiveHeroMeshPresentation.Pose(torsoHeading: yaw, legsHeading: yaw, headHeading: yaw,
                    stridePhase: 0, strideWeight: 0, recoil: 0)
                XCTAssertTrue(hero.render(fit: fit, pose: pose, at: CGPoint(x: -670, y: 430), depth: 0))
                for part in ChassisPart.allCases {
                    let drives: [ChassisBranchID?] = part == .legs ? [.a, .b, .c, .d, .e, .f, .g] : [nil]
                    for drive in drives {
                        var middle: XYZ?
                        for phase in [0.08, 0.49999, 0.50001, 0.94] {
                            fixture.reset()
                            let exchange = ChassisExchange(part: part, change: true, oldTracks: false,
                                newTracks: drive == .a, phase: phase, compact: false)
                            ChassisCoupling.emit(exchange, drive: drive, heading: yaw,
                                                 scale: scale, on: hero, into: fixture)
                            let key = "\(robot) \(heading) \(part) \(phase) \(String(describing: drive))"
                            guard abs(phase - 0.5) < 0.05 else {
                                XCTAssertTrue(fixture.isEmpty, key)
                                continue
                            }
                            let mean = fixture.solids.reduce(XYZ.zero) { $0 + $1.point }
                                / Float(max(1, fixture.solids.count))
                            XCTAssertGreaterThan(fixture.solids.count, 90, key)
                            XCTAssertLessThan((mean - hero.origin).magnitude, 65 * scale, key)
                            XCTAssertTrue(fixture.solids.contains { $0.color.z > 1 }, key)
                            if let middle { XCTAssertLessThan((middle - mean).magnitude, 0.05, key) }
                            middle = mean
                        }
                    }
                }
            }
        }
    }

    @MainActor func testSpiderLegsKeepTheArmourVisibleDuringContact() async throws {
        var gear = RobotLoadout()
        for (item, slot): (WeaponID, MountSlot) in [
            (.blaster, .armR), (.missiles, .shR), (.arc, .shL), (.flamer, .armL)
        ] {
            XCTAssertTrue(gear.equip(item, in: slot, level: item == .blaster ? 4 : 3))
        }
        var chassis = ChassisBuild(robot: .iskra)
        for part: ChassisPart in [.head, .legs, .back, .core, .arms] {
            chassis.fit(try XCTUnwrap(ChassisModule(part: part, rank: part == .legs ? 2 : 1)))
        }
        let battle = Battle(seed: 2, configuration: slowWaves, armoryEnabled: true,
                            startingLoadout: gear, startingChassis: chassis)
        battle.drop(.experience, at: .zero, value: 10)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let scene = BattleScene(map: .rust, robot: .iskra, seed: 2, restoredBattle: battle)
        await scene.prepareForDisplay()
        scene.attach(size: .init(width: 390, height: 844))
        defer { scene.detach() }
        scene.setSuspended(false)
        scene.chooseArmory(try XCTUnwrap(scene.currentSnapshot.armoryChoices.first { $0.kind == .module(.legs) }))
        scene.chooseArmory(try XCTUnwrap(scene.currentSnapshot.armoryChoices.first { $0.kind == .branch(.legs, .c) }))
        var seen = Set<Int>()
        var peak = 0
        for i in 0..<165 {
            scene.update(1 + Double(i) / 60)
            guard (60...80).contains(i) else { continue }
            let mesh = scene.frame.mesh
            // Only the contact seams are cyan. Inner creases should stay
            // below bloom threshold, not form a white ball at the waist.
            let seams = mesh.edges.filter { $0.color.z > 1.01 && $0.color.y > $0.color.x * 1.24 }
            peak = max(peak, seams.count)
            let white = mesh.edges.filter { $0.color.x > 1.12 && $0.color.y > 1.25 && $0.color.w > 0.6 }
            XCTAssertLessThan(white.count, 10, "overexposed edges in frame \\(i)")
            seen.insert(signature(mesh))
        }
        XCTAssertGreaterThan(peak, 8)
        XCTAssertGreaterThan(seen.count, 15)
        XCTAssertNil(scene.currentSnapshot.chassisAssembly)
        XCTAssertEqual(scene.currentSnapshot.chassis?[.legs].branch, .c)
        XCTAssertTrue(scene.missingModels.isEmpty)
    }

    @MainActor func testJoystickPauseResizeAndFreshClock() async throws {
        let scene = BattleScene(map: .rust, robot: .iskra, seed: 77)
        await scene.prepareForDisplay()
        scene.attach(size: .init(width: 375, height: 812))
        scene.setCombatControlInsets(top: 96, bottom: 116)
        defer { scene.detach() }
        let start = scene.currentSnapshot.playerPosition
        XCTAssertTrue(scene.touchBegan(.init(x: -70, y: -110)))
        scene.touchMoved(.init(x: -8, y: -110))
        XCTAssertNotNil(scene.joystick)
        for i in 0..<12 { scene.update(1 + Double(i) / 60) }
        XCTAssertGreaterThan(scene.currentSnapshot.playerPosition.x, start.x)
        scene.setSuspended(true)
        XCTAssertNil(scene.joystick)
        let elapsed = scene.currentSnapshot.visualTime
        let revision = scene.frame.revision
        scene.update(115)
        XCTAssertEqual(scene.frame.revision, revision)
        scene.resize(.init(width: 430, height: 932))
        XCTAssertGreaterThan(scene.frame.revision, revision)
        let resized = scene.frame.span
        XCTAssertEqual(resized.width / resized.height, 430 / 932.0, accuracy: 0.00001)
        scene.setSuspended(false)
        scene.update(500)
        XCTAssertEqual(scene.currentSnapshot.visualTime, elapsed)
        scene.update(500 + 1.0 / 60)
        XCTAssertEqual(scene.currentSnapshot.visualTime, elapsed + 1.0 / 60, accuracy: 1e-6)
        verify(scene.frame.mesh, "resumed on a new drawable")
        XCTAssertTrue(scene.missingModels.isEmpty)
    }

    @MainActor func testCampaignBossRigsReachTheBattleRenderer() async {
        var seen = Set<BossID>()
        for map in MapID.allCases {
            for boss in map.data.bosses where !boss.isWorkshopDuel {
                let b = Battle(map: map, robot: .iskra, seed: 42, configuration: slowWaves, armoryEnabled: true)
                b.deployBoss(boss, campaignEntry: .init(x: 42, y: 140))
                let scene = BattleScene(map: map, robot: .iskra, seed: 42, restoredBattle: b)
                await scene.prepareForDisplay()
                scene.attach()
                scene.setSuspended(false)
                var poses = Set<Int>()
                for i in 0..<7 {
                    scene.update(1 + Double(i) * 0.08)
                    if scene.visibleModels > 0 { poses.insert(signature(scene.frame.mesh)) }
                    await Task.yield()
                }
                let context = "\(map) / \(boss)"
                XCTAssertTrue(scene.missingModels.isEmpty, context)
                XCTAssertGreaterThan(scene.visibleModels, 0, context)
                XCTAssertGreaterThan(poses.count, 1, context)
                verify(scene.frame.mesh, context)
                seen.insert(boss)
                scene.detach()
            }
        }
        XCTAssertEqual(seen, Set(BossID.allCases.filter { !$0.isWorkshopDuel }))
    }

    @MainActor func testPracticeCrowdAndBothDuelsUseSpatialBatches() async throws {
        var gear = RobotLoadout()
        for item: WeaponID in [.blaster, .flamer, .missiles, .arc, .shock, .nanites] {
            XCTAssertTrue(gear.equip(item, level: 3), item.rawValue)
        }
        XCTAssertEqual(gear.weapons.count, 6)
        for style: WorkshopPracticeScenario in [.encirclement, .twins, .breaker] {
            let scene = BattleScene(map: style.map, robot: .iskra, seed: 7071, startingLoadout: gear,
                                    sandbox: true, startingPracticeScenario: style, startingDuelArmor: .titan)
            await scene.prepareForDisplay()
            scene.attach()
            var peak = 0, lights = 0
            let initial = signature(scene.frame.mesh)
            for i in 0..<18 {
                scene.update(1 + Double(i) / 30)
                peak = max(scene.visibleModels, peak)
                lights = max(scene.frame.mesh.light.count, lights)
                await Task.yield()
            }
            XCTAssertGreaterThanOrEqual(peak, style == .encirclement ? 24 : (style == .twins ? 2 : 1))
            XCTAssertGreaterThan(lights, 0)
            XCTAssertNotEqual(initial, signature(scene.frame.mesh))
            XCTAssertTrue(scene.missingModels.isEmpty, "\(scene.missingModels)")
            verify(scene.frame.mesh, style.rawValue)
            scene.detach()
        }
    }

    @MainActor func testMovieFramingAndRenderingUseIdenticalPoses() async throws {
        typealias Frame = BuildShowcaseHistory.Frame
        var tools = RobotLoadout()
        let shell = ChassisBuild(robot: .iskra)
        XCTAssertTrue(tools.equip(.beltgun, in: .armR, level: 5))
        let start = Frame(robot: .iskra, chassis: shell, loadout: tools, elapsed: 0)
        XCTAssertTrue(tools.equip(.beltgun, in: .armL, level: 4))
        let dual = Frame(robot: .iskra, chassis: shell, loadout: tools, elapsed: 40)
        XCTAssertTrue(tools.equip(.missiles, in: .shL, level: 5))
        XCTAssertTrue(tools.equip(.missiles, in: .shR, level: 5))
        let finish = Frame(robot: .iskra, chassis: shell, loadout: tools, elapsed: 120)
        let film = try XCTUnwrap(AssemblySequence([start, dual, finish]))
        let rig = LiveHeroMeshPresentation.FilmRig()
        var poses = Set<Int>()
        for index in stride(from: 0, to: AssemblySequence.frameCount, by: 11) {
            let shot = film.sample(index: index)
            let mesh = SpatialMesh()
            let measured = try XCTUnwrap(rig.sample(shot))
            XCTAssertEqual(measured, rig.sample(shot, into: mesh))
            XCTAssertFalse(measured.isEmpty)
            verify(mesh, "movie at \(index)")
            poses.insert(signature(mesh))
        }
        XCTAssertGreaterThan(poses.count, 12)
    }
}
