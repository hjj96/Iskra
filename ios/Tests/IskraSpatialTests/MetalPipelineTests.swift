#if canImport(MetalKit) && os(macOS)
import XCTest
import MetalKit
import CoreGraphics
import IskraCore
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

    /// One render target and one aligned readback buffer for a complete
    /// take. A private texture also works with discrete Mac GPUs.
    @MainActor private final class Output {
        let surface: MTLTexture
        let result: MTLBuffer
        let row: Int
        let queue: MTLCommandQueue
        let stage: MetalStage
        enum Failure: Error { case gpu }

        init(_ device: MTLDevice, stage: MetalStage, width: Int, height: Int) throws {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                      height: height, mipmapped: false)
            descriptor.storageMode = .private
            descriptor.usage = .renderTarget
            self.stage = stage
            let stride = (width * 4 + 255) & ~255
            row = stride
            surface = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            result = try XCTUnwrap(device.makeBuffer(length: stride * height, options: .storageModeShared))
            queue = try XCTUnwrap(device.makeCommandQueue())
        }

        func render(_ scene: SpatialFrame) throws -> Data {
            guard stage.draw(scene, to: surface) else { throw Failure.gpu }
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            let copy = try XCTUnwrap(command.makeBlitCommandEncoder())
            let size = MTLSize(width: surface.width, height: surface.height, depth: 1)
            copy.copy(from: surface, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                      sourceSize: size, to: result, destinationOffset: 0, destinationBytesPerRow: row,
                      destinationBytesPerImage: row * surface.height)
            copy.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw Failure.gpu }
            // The encoder can outlive this call. Copy only the finished frame.
            return Data(bytes: result.contents(), count: row * surface.height)
        }

        func image(_ scene: SpatialFrame) throws -> CGImage {
            let data = try render(scene)
            let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
            let alpha = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
            return try XCTUnwrap(CGImage(width: surface.width, height: surface.height, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: [.byteOrder32Little, alpha], provider: provider, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent))
        }
    }

    @MainActor private func pixels(_ scene: SpatialFrame, width: Int, height: Int,
                                   on device: MTLDevice, stage: MetalStage) throws -> [UInt8] {
        let output = try Output(device, stage: stage, width: width, height: height)
        let data = try output.render(scene)
        var pixels = [UInt8]()
        for y in 0..<height {
            let start = y * output.row
            pixels.append(contentsOf: data[start..<(start + width * 4)])
        }
        return pixels
    }

    /// The normal preflight exercises one live scene. To save all seven
    /// scenes to a new MP4, set ISKRA_METAL_REEL to a full output path.
    @MainActor func testBattleRecording() async throws {
        let (device, stage) = try deviceAndStage()
        let output = try Output(device, stage: stage, width: 720, height: 1280)
        let reel = FieldReel()
        defer { reel.close(); stage.releaseMemory() }
        guard let path = ProcessInfo.processInfo.environment["ISKRA_METAL_REEL"], !path.isEmpty else {
            let start = try await reel.frame(0)
            let bytes = try output.render(start)
            // Confirm the render includes lit geometry as well as a dark floor.
            XCTAssertTrue(stride(from: 0, to: bytes.count, by: 4).contains { bytes[$0] > 196 })
            XCTAssertTrue(stride(from: 0, to: bytes.count, by: 4).contains { bytes[$0] < 48 && bytes[$0+3] == 255 })
            return
        }
        let url = URL(fileURLWithPath: path)
        try await BuildShowcaseMovie.render(to: url, fps: 60, frameCount: FieldReel.frames) { index in
            let scene = try await reel.frame(index)
            return try autoreleasepool { try output.image(scene) }
        }
        XCTAssertEqual(reel.maxVisible, 40)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }

    @MainActor func testShadowMovesWithElevationWithoutCoveringFloorWarnings() async throws {
        let (device, stage) = try deviceAndStage()
        let frame = SpatialFrame()
        func centerBlue(at height: Float, marking: Bool) throws -> Int {
            frame.begin(focus: .zero, span: .init(width: 128, height: 128))
            frame.background = ink(0x748394)
            frame.grid = .zero
            frame.glow = 0
            frame.groundPlane()
            // The authored key light projects the plate onto (0,0) at z=36.
            // At z=12 the plate and its shadow are both to the left.
            frame.mesh.box(XYZ(-21, -27.5, height), XYZ(8, 8, 1), ink(0x7C91AB))
            if marking { frame.mesh.box(XYZ(0, 0, 0.2), XYZ(4, 4, 0.1), ink(0x00BFFF)) }
            let bytes = try pixels(frame, width: 128, height: 128, on: device, stage: stage)
            return Int(bytes[4 * (64 * 128 + 64)])
        }
        let clear = try centerBlue(at: 12, marking: false)
        let dark = try centerBlue(at: 36, marking: false)
        XCTAssertGreaterThan(clear - dark, 38)
        XCTAssertGreaterThan(try centerBlue(at: 36, marking: true), 246)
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
