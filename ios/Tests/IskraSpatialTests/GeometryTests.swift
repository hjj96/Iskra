import XCTest
import IskraCore
@testable import IskraSpatial

final class GeometryTests: XCTestCase {
    func testCloseUpKeepsTheDeckButClearsObjectsInFrontOfTheParts() throws {
        let frame = SpatialFrame()
        let marker = ink(0xFF7634)
        func draw(focus: Float) {
            frame.begin(focus: .zero, span: .init(width: 128, height: 224))
            frame.groundPlane()
            frame.mesh.box(XYZ(0, -20, 42), XYZ(30, 20, 42), marker, edge: marker)
            frame.mesh.shadow(.zero, radius: 34)
            frame.mesh.beacon(XYZ(0, -40, 30), radius: 3, color: marker)
            frame.mesh.dimSurroundings(0.58 * focus, focus: focus)
        }
        draw(focus: 0)
        XCTAssertGreaterThan(frame.mesh.solids.count, 6)
        let deck = frame.mesh.solids.prefix(6).map(\.p)
        let edge = try XCTUnwrap(frame.mesh.edges.first)
        draw(focus: 0.5)
        XCTAssertEqual(frame.mesh.solids.map(\.p), deck)
        XCTAssertTrue(frame.mesh.glass.contains { $0.p.z == 84 && $0.color.w < 1 })
        let fading = try XCTUnwrap(frame.mesh.edges.first)
        XCTAssertGreaterThan(fading.color.w, 0)
        XCTAssertLessThan(fading.color.w, edge.color.w)
        draw(focus: 1)
        XCTAssertEqual(frame.mesh.solids.map(\.p), deck)
        XCTAssertTrue(frame.mesh.edges.isEmpty)
        XCTAssertTrue(frame.mesh.light.isEmpty)
        XCTAssertTrue(frame.mesh.glass.isEmpty)
        draw(focus: 0)
        XCTAssertGreaterThan(frame.mesh.solids.count, 6)
        XCTAssertEqual(frame.mesh.edges.first?.color, edge.color)
    }

    @MainActor private func walk(_ robot: RobotID, _ chassis: ChassisBuild, requireMotion: Bool) throws {
        let fit=try XCTUnwrap(LiveMixedHeroFit.match(robot:robot,chassis:chassis,loadout:nil))
        let rig=LiveHeroMeshPresentation(family:.mixedHero)
        let info="\(robot.rawValue) \(chassis[.legs]) \(fit.baseModel)"
        var views=Set<Int>()
        for heading in 0..<8 {
            let angle=Double(heading)*Double.pi/4
            var poses=Set<Int>()
            for step in 0..<(requireMotion ? ChassisGait.frameCount:1) {
                let t=Double(step)/Double(ChassisGait.frameCount)
                var pose=LiveHeroMeshPresentation.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                                        stridePhase:t,strideWeight:1,recoil:0)
                pose.mixedTreadPhase=t
                XCTAssertTrue(rig.render(fit:fit,pose:pose,at:.zero,depth:0),info)
                let mesh=rig.shape
                XCTAssertGreaterThan(mesh.solids.count,60,info)
                XCTAssertGreaterThan(mesh.edges.count,12,info)
                var hash=Hasher()
                // Only the bottom portion counts. A moving visor must never
                // hide a frozen set of legs from this test.
                let middle=Float(rig.geometryBounds.midY)
                for v in mesh.solids where v.p.z<middle {
                    hash.combine(v.p.x.bitPattern)
                    hash.combine(v.p.y.bitPattern)
                    hash.combine(v.p.z.bitPattern)
                }
                let fingerprint=hash.finalize()
                if step==0 {views.insert(fingerprint)}
                poses.insert(fingerprint)
            }
            if requireMotion {XCTAssertEqual(poses.count,ChassisGait.frameCount,info)}
        }
        XCTAssertEqual(views.count,8,info)
    }

    @MainActor func testLegsHaveEightHeadingsAndAllSpiderStepsAreDistinct() async throws {
        for robot:RobotID in [.iskra,.osa] {
            for branch:ChassisBranchID in [.a,.b,.c,.d,.e,.f,.g] {
                for rank in [3,4,5] {
                    guard let gear=ChassisModule(part:.legs,rank:rank,branch:branch) else { continue }
                    var chassis=ChassisBuild(robot:robot)
                    chassis.fit(gear)
                    try walk(robot,chassis,requireMotion:branch == .c)
                }
            }
        }
    }

    @MainActor func testStockLowerHullsArePosedForAllPrototypesAndHeadings() async throws {
        for robot in RobotID.allCases {
            try walk(robot,ChassisBuild(robot:robot),requireMotion:true)
        }
    }

    func testBufferLayoutAndCameraBasis() {
        XCTAssertEqual(MemoryLayout<SpatialVertex>.stride,32)
        XCTAssertEqual(MemoryLayout<SpatialEdge>.stride,48)
        XCTAssertEqual(SpatialAxes.eye.dot3(SpatialAxes.up),0,accuracy:0.00001)
        for z:Float in [0,15,62] {
            let p=XYZ(-37,127,z)
            let projected=SpatialAxes.screen(p)
            let unprojected=SpatialAxes.at(projected,lift:z)
            XCTAssertLessThan((p-unprojected).magnitude,0.0001)
        }
    }

    func testEveryCollectibleIsFacetedAndBothBoxesStayUpright() {
        for kind in FieldLootFigure.allCases {
            let mesh=SpatialMesh()
            let angle=SpatialLoot.angle(kind,id:71,time:17.3,quiet:false)
            SpatialLoot.emit(kind,at:.zero,yaw:angle,to:mesh)
            XCTAssertGreaterThan(mesh.solids.count,6,kind.rawValue)
            let xyz=mesh.solids.map { $0.p }
            for i in 0..<3 {
                let values=xyz.map { $0[i] }
                XCTAssertGreaterThan((values.max() ?? 0)-(values.min() ?? 0),0.5,kind.rawValue)
            }
            if kind == .supply || kind == .cache {
                XCTAssertEqual(angle,0)
                XCTAssertEqual(SpatialLoot.angle(kind,id:9,time:99,quiet:true),0)
            }
        }
    }

    func testTelegraphIsCoplanarAndFollowsCollisionWidth() {
        let mesh=SpatialMesh()
        let deck=Deck(mesh:mesh)
        let a=deck.point(.init(x:14,y:5)),b=deck.point(.init(x:47,y:5))
        deck.strip(a,b,24,44,edge:ink(0xFFFFFF),body:ink(0xFF5533,0.2),charge:0.58)
        let points=mesh.glass.map { $0.p }
        XCTAssertTrue(mesh.solids.isEmpty && !points.isEmpty)
        XCTAssertTrue(points.allSatisfy { $0.z==a.z && $0.x>=13.999 && $0.x<=47.001 })
        XCTAssertTrue(mesh.edges.allSatisfy { $0.start.z==a.z && $0.end.z==a.z })
        XCTAssertEqual(points.map(\.y).max()!/SpatialAxes.stretch,27,accuracy:0.0001)
        mesh.reset()
        deck.strip(a,b,20,20,edge:ink(0xFFFFFF),body:ink(0xEEFFE6,0.3),round:true)
        XCTAssertEqual(mesh.glass.map { $0.p.x }.min()!,4,accuracy:0.001)
        XCTAssertEqual(mesh.glass.map { $0.p.x }.max()!,57,accuracy:0.001)
    }
}
