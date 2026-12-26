import XCTest
import IskraCore
@testable import IskraSpatial

final class CatalogTests: XCTestCase {
    @discardableResult
    private func volume(_ mesh: SpatialMesh?, _ context: String,
                        file: StaticString = #filePath, line: UInt = #line) -> Int {
        guard let mesh else {
            XCTFail("Missing mesh for \(context)", file: file, line: line)
            return 0
        }
        let bounds = mesh.bounds
        XCTAssertTrue(bounds.width.isFinite && bounds.height.isFinite && !bounds.isEmpty,
                      context, file: file, line: line)
        XCTAssertGreaterThan(mesh.solids.count, 6, context, file: file, line: line)
        var minP = XYZ(repeating: .greatestFiniteMagnitude)
        var maxP = -minP
        var hash = Hasher()
        var finite = true
        for p in mesh.solids {
            for axis in 0..<3 {
                let v = p.p[axis]
                finite = finite && v.isFinite
                minP[axis] = min(minP[axis], v)
                maxP[axis] = max(maxP[axis], v)
                hash.combine(v.bitPattern)
            }
        }
        XCTAssertTrue(finite && (maxP-minP).min() > 0.01, context, file: file, line: line)
        return hash.finalize()
    }

    @MainActor func testModelCloseUpsRotateInDepthAndSettleAtAllThreeSizes() async throws {
        var subjects: [(String,SpatialMesh?)] = [
            ("blueprint", SpatialModel.blueprint()),
            ("pilot", SpatialCatalog.hero(.iskra))
        ]
        for map in MapID.campaignCases {
            for id in map.data.bosses {
                subjects.append(("\(map)-\(id)", SpatialCatalog.boss(id, sector: map.rawValue)))
            }
        }
        for weapon in WeaponID.allCases {
            subjects.append((weapon.rawValue, SpatialCatalog.weapon(weapon, stage: 3)))
        }
        for (key, source) in subjects {
            let item = try XCTUnwrap(source.flatMap { SpatialModel($0) }, key)
            let geometry = item.source.solids.map(\.p)
            let edges = item.source.edges.map(\.color)
            let frame = SpatialFrame()
            XCTAssertGreaterThan(item.memoryCost, 0)
            for size: CGSize in [.init(width:18,height:18), .init(width:48,height:48), .init(width:160,height:100)] {
                for step in [0, 1, 3, 5, 8, 10, 12] {
                    item.pose(in: frame, size: size, progress: Float(step) / 12)
                    XCTAssertTrue(frame.transparent)
                    let bounds = frame.mesh.bounds
                    let camera = CGRect(x: frame.focus.x - frame.span.width * 0.5,
                                        y: frame.focus.y - frame.span.height * 0.5,
                                        width: frame.span.width, height: frame.span.height)
                    // Require a margin on each side so the edge extruded by
                    // the GPU also fits in the view, down to an 18 pt slot.
                    let horizontal = min(bounds.minX - camera.minX, camera.maxX - bounds.maxX)
                    let vertical = min(bounds.minY - camera.minY, camera.maxY - bounds.maxY)
                    XCTAssertGreaterThan(horizontal / camera.width, 0.054, "\(key) \(camera) \(bounds)")
                    XCTAssertGreaterThan(vertical / camera.height, 0.054, "\(key) \(camera) \(bounds)")
                    XCTAssertEqual(camera.width / camera.height, size.width / size.height, accuracy: 1e-6)
                    if step == 0 {
                        XCTAssertNotEqual(frame.mesh.solids.first?.p, geometry.first, key)
                    } else if step == 12 {
                        XCTAssertEqual(frame.mesh.solids.map(\.p), geometry, key)
                        XCTAssertEqual(frame.mesh.edges.map(\.color), edges, key)
                    }
                }
            }
            XCTAssertEqual(item.source.solids.map(\.p), geometry, key)
            XCTAssertEqual(item.source.edges.map(\.color), edges, key)
        }
    }

    @MainActor func testRevealsUseTheRigForEveryBearingAndReturnToRest() async throws {
        var actors: [(String,SpatialModel.Motion)] = [
            ("hero", { SpatialCatalog.hero(.iskra, reveal: $0) })
        ]
        for boss in BossID.allCases {
            actors.append((boss.rawValue, { SpatialCatalog.boss(boss, sector: "rust", reveal: $0) }))
        }
        for weapon in WeaponID.allCases {
            actors.append((weapon.rawValue, { SpatialCatalog.weapon(weapon, stage: 3, reveal: $0) }))
        }
        let size = CGSize(width: 104, height: 88)
        for (name, pose) in actors {
            let frame = SpatialFrame()
            let source = try XCTUnwrap(pose(.rest), name)
            let item = try XCTUnwrap(SpatialModel(source, motion: pose), name)
            var seen = Set<Int>()
            var counts = Set<Int>()
            for t: Float in [0, 0.19, 0.35, 0.67, 0.99999, 1] {
                item.pose(in: frame, size: size, progress: t)
                let actual = frame.mesh
                let direct = try XCTUnwrap(pose(SpatialReveal(progress: t)), name)
                XCTAssertEqual(actual.solids.count, direct.solids.count, name)
                XCTAssertTrue(zip(actual.solids, direct.solids).allSatisfy { $0.p == $1.p }, name)
                XCTAssertEqual(actual.edges.count, direct.edges.count, name)
                seen.insert(volume(actual, name))
                counts.insert(actual.solids.count)
                let b = actual.bounds
                XCTAssertGreaterThan(frame.span.width * 0.90, b.width)
                XCTAssertGreaterThan(frame.span.height * 0.90, b.height)
                if t == 0.99999 {
                    // A reduced-motion pose with a rounded heading or a
                    // different armour gap must not snap in on the last tick.
                    XCTAssertEqual(b.midX, source.bounds.midX, accuracy: 0.2, name)
                    XCTAssertEqual(b.midY, source.bounds.midY, accuracy: 0.2, name)
                    XCTAssertEqual(b.width, source.bounds.width, accuracy: 0.25, name)
                    XCTAssertEqual(b.height, source.bounds.height, accuracy: 0.25, name)
                }
            }
            XCTAssertGreaterThan(seen.count, 3, name)
            if name == "hero" { XCTAssertGreaterThan(counts.count, 1) }
        }
        XCTAssertEqual(SpatialReveal.rest.turbine, .rest)
    }

    @MainActor func testInspectorLightsOnlyMountedSurfacesAndPreservesPose() async throws {
        let scene = WorkshopAssemblyScene()
        let size = CGSize(width: 350, height: 262)
        var chassis = ChassisBuild(robot: .iskra)
        chassis.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 2)))
        for heading in 0..<8 {
            var input = WorkshopAssemblyScene.Input(robot: .iskra, chassis: chassis,
                loadout: .init(), heading: heading, locomotion: nil, spiderMotion: nil)
            let original = try XCTUnwrap(scene.show(input, size: size))
            let positions = scene.frame.mesh.solids.map(\.p)
            let colors = scene.frame.mesh.solids.map(\.color)
            let edges = scene.frame.mesh.edges.map(\.color)
            let glow = scene.frame.mesh.light.count
            var lit = Set<Int>()
            for part in ChassisPart.allCases {
                let key = "\(part) \(heading)"
                input.inspectedPart = part
                XCTAssertEqual(scene.show(input, size: size), original, key)
                let mesh = scene.frame.mesh
                XCTAssertEqual(mesh.solids.map(\.p), positions, key)
                XCTAssertEqual(mesh.light.count, glow, key)
                XCTAssertEqual(mesh.edges.count, edges.count, key)
                XCTAssertFalse(mesh.edges.map(\.color) == edges, key)
                let changed = Set(colors.indices.filter { mesh.solids[$0].color != colors[$0] })
                XCTAssertFalse(changed.isEmpty, key)
                XCTAssertTrue(lit.isDisjoint(with: changed), key)
                lit.formUnion(changed)
            }
            input.inspectedPart = nil
            XCTAssertEqual(scene.show(input, size: size), original)
            XCTAssertTrue(scene.frame.mesh.solids.map(\.color) == colors)
            XCTAssertTrue(scene.frame.mesh.edges.map(\.color) == edges)
        }
    }

    @MainActor func testDriveChoicesShowTheirOwnMovingHardwareOnAllStarters() async throws {
        typealias Unit = LiveMixedHeroFit.Retrofit
        for robot in RobotID.allCases {
            let kit = robot.prototype.hangarLoadout
            let original = ChassisBuild(robot: robot)
            var signatures = Set<Int>()
            for unit in Unit.allCases {
                let key = robot.rawValue + "-" + unit.rawValue
                let modified = unit.applied(to: original)
                XCTAssertEqual(Unit(modified), unit)
                XCTAssertNil(Unit(original))
                let fit = try XCTUnwrap(LiveMixedHeroFit.match(robot: robot, chassis: modified, loadout: kit), key)
                let rest = try XCTUnwrap(SpatialCatalog.drive(fit), key)
                let final = volume(rest, key)
                signatures.insert(final)
                // Only the drive should be in frame, even on a large host.
                XCTAssertLessThan(rest.solids.count, 1_000)
                XCTAssertFalse(rest.light.isEmpty, "The luminous latch faces away on " + key)
                var poses = Set<Int>()
                for value in [0, 0.25, 0.55, 0.8, 1] as [Float] {
                    let posed = try XCTUnwrap(SpatialCatalog.drive(fit, reveal: .init(progress: value)), key)
                    XCTAssertFalse(posed.edges.isEmpty)
                    var hash = Hasher()
                    for point in (posed.solids + posed.glass) { hash.combine(point.p) }
                    poses.insert(hash.finalize())
                    XCTAssertFalse(posed.bounds.isEmpty)
                    if value == 1 { XCTAssertEqual(final, volume(posed, key)) }
                }
                XCTAssertEqual(poses.count, 5, key)
            }
            XCTAssertEqual(signatures.count, Unit.allCases.count, robot.rawValue)
        }
    }

    @MainActor func testActiveRigAndSocketsSurviveReleasingTheCatalog() async throws {
        typealias Hero = LiveHeroMeshPresentation
        let live = Hero(family: .mixedHero)
        let at = CGPoint(x: -56, y: 112)
        func pose(_ heading: Double) -> Hero.Pose {
            .init(torsoHeading: heading, legsHeading: heading + 0.1, headHeading: heading - 0.2,
                  stridePhase: 0.35, strideWeight: 0.6, recoil: 0)
        }
        let key = "tank"
        XCTAssertTrue(live.render(model: key, pose: pose(-0.74), at: at, depth: 0))
        let ports = live.worldSockets()
        XCTAssertGreaterThan(ports.count, 3)
        let oldPoints = live.shape.solids.map(\.p)
        let oldEdges = live.shape.edges.map(\.start)
        XCTAssertFalse(oldPoints.isEmpty)
        let discard = "tool-armR-blaster-1"
        XCTAssertTrue(Hero.hasResidentPart(key))
        XCTAssertTrue(Hero.hasPortrait(discard))
        Hero.releaseUnusedParts()
        XCTAssertFalse(Hero.hasResidentPart(discard))
        XCTAssertFalse(Hero.hasResidentPart(key))
        XCTAssertTrue(live.render(model: key, pose: pose(1.2), at: at, depth: 0))
        XCTAssertNotEqual(live.shape.solids.map(\.p), oldPoints)
        XCTAssertTrue(live.render(model: key, pose: pose(-0.74), at: at, depth: 0))
        XCTAssertEqual(live.shape.solids.map(\.p), oldPoints)
        XCTAssertEqual(live.shape.edges.map(\.start), oldEdges)
        XCTAssertEqual(live.worldSockets(), ports)
        XCTAssertFalse(Hero.hasResidentPart(key), "An already posed rig should not re-decode after a purge")
        live.recycle()
    }

    @MainActor func testAbilityCatalogHasInspectableGeometryAtEveryAngle() async throws {
        let entries = AbilityIndexCatalog.entries
        XCTAssertGreaterThanOrEqual(entries.count, 202)
        let size = CGSize(width: 177, height: 156)
        let frame = SpatialFrame()
        for entry in entries {
            let source = try XCTUnwrap(SpatialCatalog.ability(entry), entry.id)
            let initial = volume(source, entry.id)
            let item = try XCTUnwrap(SpatialModel(source, motion: { pose in
                SpatialCatalog.ability(entry, reveal: pose)
            }))
            var hashes = Set<Int>()
            var reference: CGSize?
            for turn in 0...8 {
                let angle = Double(turn) * .pi / 4
                let t: Float = turn == 0 ? 0.53 : 1
                let pose = SpatialReveal(progress: t, turn: angle)
                XCTAssertNotNil(SpatialCatalog.ability(entry, reveal: pose), entry.id)
                item.pose(in: frame, size: size, progress: t, turn: angle)
                let fingerprint = volume(frame.mesh, entry.id)
                if turn > 0 { hashes.insert(fingerprint) }
                if turn == 8 { XCTAssertEqual(initial, fingerprint, entry.id) }
                if turn == 1 { reference = frame.span }
                if let reference { XCTAssertEqual(frame.span, reference, entry.id) }
                let span = frame.span
                let box = frame.mesh.bounds
                XCTAssertEqual(frame.focus.x, box.midX, accuracy: 0.001, entry.id)
                XCTAssertEqual(frame.focus.y, box.midY, accuracy: 0.001, entry.id)
                XCTAssertLessThan(box.width / span.width, 0.891, entry.id)
                XCTAssertLessThan(box.height / span.height, 0.891, entry.id)
            }
            XCTAssertEqual(hashes.count, 8, entry.id)
            item.pose(in: frame, size: size, turn: .nan)
            XCTAssertEqual(initial, volume(frame.mesh, entry.id), entry.id)
        }
    }

    @MainActor func testEveryLegalMountedWeaponHasAnExactVolume() async {
        typealias Hero = LiveHeroMeshPresentation
        Hero.releaseUnusedParts()
        let old = "tool-armR-blaster-1"
        let popular = "tool-armR-blaster-2"
        XCTAssertTrue(Hero.hasPortrait(old))
        XCTAssertTrue(Hero.hasPortrait(popular))
        var seen = Set<String>()
        var slots = Set<MountSlot>()
        for id in WeaponID.allCases {
            for slot in MountSlot.allCases where id.canMount(in: slot) {
                for level in 1...Armory.campaignLevelLimit {
                    for variant in [nil] + id.variants.map({ Optional($0.id) }) {
                        for path in [nil] + id.evolutions.map(Optional.some) {
                            guard let weapon = EquippedWeapon(weapon: id, slot: slot, level: level,
                                                              evolution: path, variant: variant) else { continue }
                            let name = LiveMixedHeroFit.portrait(weapon: weapon)
                            guard seen.insert(name).inserted else { continue }
                            XCTAssertTrue(name.contains("-" + slot.rawValue + "-"), name)
                            if let variant { XCTAssertTrue(name.hasSuffix("-" + variant), name) }
                            if let path { XCTAssertTrue(name.contains("-" + path.rawValue), name) }
                            volume(SpatialCatalog.symbol(name), name)
                            if seen.count.isMultiple(of: 5) {
                                XCTAssertTrue(Hero.hasResidentPart(popular))
                                XCTAssertTrue(Hero.hasPortrait(popular))
                            }
                            slots.insert(slot)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(slots, Set(MountSlot.allCases))
        XCTAssertGreaterThan(seen.count, 100)
        XCTAssertFalse(Hero.hasResidentPart(old))
        XCTAssertTrue(Hero.hasResidentPart(popular))
    }

    func testPassiveUpgradesEachHaveADifferentSolid() {
        let hashes = SpatialUpgrade.allCases.map { volume($0.build(), $0.rawValue) }
        XCTAssertEqual(Set(hashes).count, hashes.count)
    }

    @MainActor func testEveryArmoryMarkAndEvolutionUsesLiveGeometry() async {
        for weapon in WeaponID.allCases {
            for rank in 1...3 {
                let id = weapon.iconName(stage: rank)
                volume(SpatialCatalog.symbol(id), id)
            }
            var branches = Set<Int>()
            for evolution in weapon.evolutions {
                let id = weapon.iconName(stage: 4, evolution: evolution)
                branches.insert(volume(SpatialCatalog.symbol(id), id))
            }
            XCTAssertEqual(branches.count, weapon.evolutions.count, weapon.rawValue)
            for variant in weapon.variants {
                let id = "armory-icon-\(weapon.rawValue)-edition-\(variant.id)"
                volume(SpatialCatalog.symbol(id), id)
            }
        }
    }

    @MainActor func testChassisDonorsAndFormPortraits() async {
        for part in ChassisPart.allCases {
            let id = "module-icon-\(part.rawValue)"
            volume(SpatialCatalog.symbol(id), id)
            let yaw = part == .back ? 2.3 : -1.02
            let pose = LiveHeroMeshPresentation.Pose(torsoHeading: yaw, legsHeading: yaw, headHeading: yaw,
                                                     stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
            for branch in [nil] + ChassisBranchID.allCases.map(Optional.some) {
                for rank in 0...5 {
                    guard let gear = ChassisModule(part: part, rank: rank, branch: branch),
                          let donor = LiveMixedHeroFit.portrait(robot: .iskra, module: gear) else { continue }
                    volume(LiveHeroMeshPresentation.partPortrait(donor, pose: pose)?.volume, donor)
                }
            }
        }
        for family in ChassisFamily.allCases {
            for path in ChassisFormPath.allCases {
                let id = "form-tree-\(family.rawValue)-\(path.rawValue)"
                volume(SpatialCatalog.symbol(id), id)
            }
        }
    }

    @MainActor func testTurntableShowsEachReadyBuildAndAllAttachments() async throws {
        for robot in RobotID.allCases { volume(SpatialCatalog.hero(robot), robot.rawValue) }
        let canvas = CGSize(width: 350, height: 262)
        let scene = WorkshopAssemblyScene()
        for item in WorkshopShowcase.kits + WorkshopShowcase.frames + WorkshopShowcase.loadedFrames {
            let kit = item.blueprint
            volume(SpatialCatalog.hero(kit.robot, build: kit.chassis, loadout: kit.loadout), item.id.key)
            var seen = Set<Int>()
            for heading in 0..<8 {
                let input = WorkshopAssemblyScene.Input(robot: kit.robot, chassis: kit.chassis,
                    loadout: kit.loadout, heading: heading, locomotion: nil, spiderMotion: nil, fitsAllHeadings: true)
                let projection = try XCTUnwrap(scene.show(input, size: canvas), item.id.key)
                for slot in MountSlot.allCases {
                    let p = try XCTUnwrap(projection.weaponSocket(slot), "\(item.id.key) \(slot)")
                    XCTAssertTrue(p.x.isFinite && p.y.isFinite, "\(item.id.key) \(slot)")
                }
                seen.insert(volume(scene.frame.mesh, item.id.key))
            }
            XCTAssertEqual(seen.count, 8, item.id.key)
        }
    }

    @MainActor func testEveryEnemyAndEncounterHasAThreeDimensionalPortrait() async {
        let kinds: [EnemyKind] = [.skitter, .brute, .gunner, .swarm, .drone, .charger, .shielder,
            .egg, .mini, .blinker, .saucer, .splitter, .spitter, .eater, .nest, .coreNode, .medic, .wingdrone]
        for kind in kinds { volume(SpatialCatalog.enemy(kind), kind.rawValue) }
        for boss in BossID.allCases {
            volume(SpatialCatalog.boss(boss, sector: "rust"), boss.rawValue)
        }
        for sector in MapID.allCases {
            volume(SpatialCatalog.landmark(sector), sector.rawValue)
            for boss in sector.data.bosses {
                volume(SpatialCatalog.boss(boss, sector: sector.rawValue), "\(sector) \(boss)")
            }
        }
    }
}
