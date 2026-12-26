import XCTest
import IskraCore
@testable import IskraSpatial

final class GeometryTests: XCTestCase {
    /// Keep the upload ABI testable on hosts that cannot instantiate Metal.
    func testVertexEdgeAndCameraFieldsMatchTheShader() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("IskraIOS/IskraStage.metal")
        let msl = try String(contentsOf: path, encoding: .utf8)
        func layout<T>(_ host: T.Type, _ name: String, _ fields: [(String, KeyPath<T, SIMD4<Float>>)]) throws {
            let start = try XCTUnwrap(msl.range(of: "struct \(name) {")?.upperBound)
            let end = try XCTUnwrap(msl[start...].firstIndex(of: "}"))
            let body = msl[start..<end].split(separator: "\n")
                .map { $0.prefix(while: { $0 != "/" }) }.joined(separator: " ")
            let words = body.split { $0.isWhitespace || $0 == ";" }.map(String.init)
            XCTAssertEqual(words, fields.flatMap { ["float4", $0.0] }, name)
            XCTAssertEqual(MemoryLayout<T>.stride, 16 * fields.count, name)
            for (index, field) in fields.enumerated() {
                XCTAssertEqual(MemoryLayout<T>.offset(of: field.1), 16 * index, field.0)
            }
        }
        try layout(SpatialVertex.self, "Face", [("point", \.p), ("paint", \.color)])
        try layout(SpatialEdge.self, "Edge", [("start", \.start), ("finish", \.end), ("paint", \.color)])
        try layout(SpatialUniforms.self, "Camera", [
            ("lens", \.lens), ("screen", \.screen), ("grid", \.grid),
            ("levels", \.levels), ("lamp", \.lamp)
        ])
        XCTAssertTrue(SpatialUniforms.matchesDeviceLayout)
        let frame = SpatialFrame()
        frame.begin(focus: CGPoint(x: -72, y: 13), span: CGSize(width: 320, height: 640), transparent: true)
        frame.illuminate(XYZ(33, 54, 72), radius: 85, power: 0.6, hot: true)
        let camera = SpatialUniforms(frame, width: 960, height: 1920)
        XCTAssertEqual(camera.lens, SIMD4(-72, 13, 1/160, 1/320))
        XCTAssertEqual(camera.screen, SIMD4(960, 1920, SpatialAxes.s, SpatialAxes.c))
        XCTAssertEqual(camera.lamp, SIMD4(33, 54, 85, -0.6))
        XCTAssertEqual(camera.levels.w, 1)
    }

    func testCloseUpsPreserveRelativeStrokeWidthWithoutChangingFieldEdges() {
        let frame = SpatialFrame()
        func ratio(_ span: CGFloat, transparent: Bool = true, width: Int = 132) -> Float {
            frame.begin(focus: .zero, span: CGSize(width: span, height: span * 2), transparent: transparent)
            return SpatialUniforms(frame, width: width, height: width * 2).grid.w
        }
        XCTAssertEqual(ratio(210), 1)
        XCTAssertEqual(ratio(9, transparent: false), 1)
        XCTAssertEqual(ratio(13), ratio(13, width: 204))
        XCTAssertEqual(ratio(9)/9, ratio(22)/22, accuracy: 1e-6)
        XCTAssertLessThan(ratio(9), 0.25)
    }

    func testDriveTrailTracksBothMountsAndStopsAtTheObstacle() {
        var trail = DriveTrail()
        let mesh = SpatialMesh()
        func sample(_ x: Float, _ t: Double, active: Bool) {
            mesh.reset()
            let base = XYZ(x, 6, 0)
            trail.sample(at: base, left: base + XYZ(0, -8, 24), right: base + XYZ(0, 8, 29),
                         time: t, active: active, color: ink(0x64E7FF), to: mesh)
        }
        sample(0, 5, active: false)
        XCTAssertTrue(mesh.isEmpty)
        for i in 1...8 { sample(Float(i * 5), 5 + Double(i) / 60, active: true) }
        XCTAssertEqual(mesh.edges.count, 16)
        XCTAssertEqual(mesh.edges.suffix(2).map(\.b), [XYZ(40, -2, 24), XYZ(40, 14, 29)])
        XCTAssertTrue(mesh.light.allSatisfy { (0...40).contains($0.p.x) })
        let peak = mesh.edges.last?.color.w ?? 0
        sample(40, 5.14, active: true)
        XCTAssertEqual(mesh.edges.count, 16, "stationary dash is not another interval")
        sample(46, 5.21, active: false)
        XCTAssertLessThan(mesh.edges.last?.color.w ?? 1, peak)
        XCTAssertEqual(mesh.edges.last?.b.x, 40)
        sample(57, 5.36, active: false)
        XCTAssertTrue(mesh.isEmpty)
        sample(63, 5.39, active: true)
        XCTAssertFalse(mesh.isEmpty)
        sample(0, 1, active: true)
        XCTAssertTrue(mesh.isEmpty, "no line on a clock reset")
        sample(0, 1.01, active: true)
        XCTAssertTrue(mesh.isEmpty, "no line on a blocked launch")
    }

    @MainActor func testSerpentFeetTurretsAndGlowingPlatesFollowTheSameJoint() async throws {
        for sector in ["rust", "cryo", "neon", "hive"] {
            let serpent = LiveSerpentMeshPresentation()
            let batch = SpatialMesh()
            let ground = XYZ(27, -64, 0)
            let anchor = SpatialAxes.screen(ground)
            for i in 0..<8 {
                let yaw = Double(i) * .pi / 4
                serpent.beginFrame()
                for index in 0...1 {
                    batch.reset()
                    let height: Float = index == 0 ? 0 : 11
                    let point = CGPoint(x: anchor.x, y: anchor.y + CGFloat(height * SpatialAxes.c))
                    XCTAssertTrue(serpent.renderLink(id: index, sector: sector, index: index,
                              heading: yaw, time: 0.37, hitFlash: 0, at: point, depth: 0, radius: 17,
                              height: height, in: batch))
                    let model = try XCTUnwrap(serpent.link(index))
                    XCTAssertEqual(model.origin.y, ground.y, accuracy: 0.001)
                    XCTAssertEqual(model.origin.z, height)
                    XCTAssertEqual(try XCTUnwrap(batch.solids.map { $0.p.z }.min()), height, accuracy: 0.26)
                    let green = batch.solids.filter { $0.color.y > $0.color.x * 1.36 && $0.color.y > $0.color.z * 1.4 }
                    XCTAssertGreaterThanOrEqual(green.count, 12, sector)
                    if index == 1 {
                        let barrel = try XCTUnwrap(model.socket3("muzzle"))
                        XCTAssertEqual(barrel.z - height, 24.5 * 1.3, accuracy: 0.001)
                        XCTAssertTrue(green.contains { ($0.point - barrel).magnitude < 2 })
                    }
                }
                serpent.endFrame()
            }
        }
    }

    func testFloorLightFollowsThePilotAndNeverLeaksIntoAPreview() {
        let frame = SpatialFrame()
        frame.begin(focus: CGPoint(x: -630, y: 240), span: CGSize(width: 350, height: 740))
        frame.groundPlane()
        frame.illuminate(XYZ(-624, 597, 11), radius: 61, power: 0.075, hot: false)
        XCTAssertTrue(frame.hasFloor)
        XCTAssertEqual(frame.floorLight, SIMD4<Float>(-624, 597, 61, 0.075))
        frame.illuminate(XYZ(-600, 521, 14), radius: 50, power: 0.095, hot: true)
        XCTAssertEqual(frame.floorLight, SIMD4<Float>(-600, 521, 50, -0.095))
        frame.begin(focus: .zero, span: CGSize(width: 44, height: 44), transparent: true)
        XCTAssertFalse(frame.hasFloor)
        XCTAssertEqual(frame.floorLight.w, 0)
        XCTAssertTrue(frame.mesh.solids.isEmpty)
    }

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
