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
