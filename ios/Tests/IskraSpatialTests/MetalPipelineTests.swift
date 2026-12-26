#if canImport(MetalKit) && os(macOS)
import XCTest
import MetalKit
@testable import IskraSpatial

/// Run the actual shipping shader and pipeline on an Apple GPU as part of
/// release-preflight --native, without a signing identity or a simulator.
final class MetalPipelineTests: XCTestCase {
    @MainActor private func deviceAndStage() throws -> (MTLDevice, MetalStage) {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device for release verification")
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("IskraIOS/IskraStage.metal")
        let source = try String(contentsOf: path, encoding: .utf8)
        let shaders = try device.makeLibrary(source: source, options: nil)
        let gpu = try IskraMetal(device: device, shaders: shaders)
        return (device, MetalStage(gpu))
    }

    /// A private texture plus an explicit GPU copy works on both discrete and unified-memory Macs.
    @MainActor private func pixels(_ scene: SpatialFrame, width: Int, height: Int,
                                   on device: MTLDevice, stage: MetalStage) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = .renderTarget
        let image = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        XCTAssertTrue(stage.draw(scene, to: image))
        let row = width * 4
        let result = try XCTUnwrap(device.makeBuffer(length: row * height, options: .storageModeShared))
        let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
        let copy = try XCTUnwrap(command.makeBlitCommandEncoder())
        copy.copy(from: image, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1), to: result, destinationOffset: 0,
                  destinationBytesPerRow: row, destinationBytesPerImage: row * height)
        copy.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        return Array(UnsafeBufferPointer(start: result.contents().assumingMemoryBound(to: UInt8.self), count: row * height))
    }

    @MainActor func testMetalOccludesGroundInkButAllowsAProjectileAboveTheArmour() async throws {
        let (device, stage) = try deviceAndStage()
        let frame = SpatialFrame()
        frame.begin(focus: .zero, span: .init(width: 128, height: 128))
        frame.glow = 0
        frame.groundPlane()
        let mesh = frame.mesh
        let front = SpatialAxes.at(.zero, lift: 12)
        mesh.box(front, XYZ(13, 16, 5), ink(0x003080))
        let floor = Deck(mesh: mesh)
        floor.strip(floor.point(.init(x: -48, y: 0)), floor.point(.init(x: 48, y: 0)), 12, 12,
                    edge: ink(0xFF0000), body: ink(0xFF0000, 0.8), charge: 0.5)
        mesh.line(XYZ(-48, 0, 0), XYZ(48, 0, 0), ink(0xFF0000), 2)
        let p = try pixels(frame, width: 128, height: 128, on: device, stage: stage)
        let center = 4 * (64 * 128 + 64)
        XCTAssertLessThan(p[center + 2], 5, "Warning is visible through armour")
        XCTAssertGreaterThan(p[center], 60, "Armour disappeared")
        XCTAssertGreaterThan(p[center + 30 * 4 + 2], 160, "Warning is missing outside armour")
        let tip = SpatialAxes.at(.zero, lift: 26)
        mesh.tube(tip - XYZ(8, 0, 0), tip + XYZ(8, 0, 0), 2, ink(0x00FF00), sides: 8, pass: .light)
        let q = try pixels(frame, width: 128, height: 128, on: device, stage: stage)
        XCTAssertGreaterThan(q[center + 1], 200, "The shot in front of the armour was occluded")
    }

    @MainActor func testRealHeroAndTransparentBackgroundSurviveResizingAndRestoringTargets() async throws {
        let (device, stage) = try deviceAndStage()
        let hero = try XCTUnwrap(SpatialCatalog.hero(.iskra))
        let frame = SpatialFrame()
        for width in [192, 256, 192] {
            frame.begin(focus: .init(x: hero.bounds.midX, y: hero.bounds.midY),
                        span: .init(width: 120, height: 120), transparent: true)
            frame.mesh.merge(hero, at: .zero)
            let p = try pixels(frame, width: width, height: width, on: device, stage: stage)
            XCTAssertLessThan(p[3], 8)
            let occupied = stride(from: 3, to: p.count, by: 4).filter { p[$0] > 232 }.count
            XCTAssertGreaterThan(occupied, width * width / 32)
            XCTAssertLessThan(occupied, width * width / 2)
            stage.releaseMemory()
        }
    }
}
#endif
