#if canImport(AVFoundation)
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

/// Encode the frames produced by the stage one at a time for sharing or inspection.
@available(iOS 16, macOS 13, *)
public enum BuildShowcaseMovie {
    private static let width = 720
    private static let height = 1280
    private enum ExportError: Error { case unavailable }

    /// The caller renders a fresh 3D pose when the encoder has space. The
    /// standard share sheet keeps the original nine-second timeline.
    public static func render(to output: URL, fps: Int32 = Int32(AssemblySequence.fps),
                              frameCount: Int = AssemblySequence.frameCount,
                              frameAt: @escaping @MainActor @Sendable (Int) async throws -> CGImage) async throws {
        guard fps > 0, frameCount > 0, !FileManager.default.fileExists(atPath: output.path) else {
            throw ExportError.unavailable
        }
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        var completed = false
        defer {
            if !completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: output)
            }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoExpectedSourceFrameRateKey: Int(fps),
                AVVideoAverageBitRateKey: fps > 30 ? 10_000_000 : 4_000_000
            ]
        ])
        let buffers = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw ExportError.unavailable }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ExportError.unavailable }
        writer.startSession(atSourceTime: .zero)
        guard let pool = buffers.pixelBufferPool else { throw ExportError.unavailable }

        let clock = ContinuousClock()
        for frame in 0..<frameCount {
            try Task.checkCancellation()
            // Bound continuous back-pressure. Encoding a longer reel on a
            // warm or slower device may legitimately take over 45s in total.
            let deadline = clock.now.advanced(by: .seconds(45))
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, clock.now < deadline else { throw writer.error ?? ExportError.unavailable }
                try await Task.sleep(for: .milliseconds(5))
            }
            let image = try await frameAt(frame)
            guard image.width == width && image.height == height else { throw ExportError.unavailable }
            try Task.checkCancellation()
            let time = CMTime(value: Int64(frame), timescale: fps)
            let appended = try autoreleasepool {
                let buffer = try makeFrame(pool: pool, image: image)
                return buffers.append(buffer, withPresentationTime: time)
            }
            guard appended else { throw writer.error ?? ExportError.unavailable }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: Int64(frameCount), timescale: fps))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ExportError.unavailable }
        try Task.checkCancellation()
        completed = true
    }

    private static func makeFrame(pool: CVPixelBufferPool, image: CGImage) throws -> CVPixelBuffer {
        var output: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &output) == kCVReturnSuccess,
              let output,
              CVPixelBufferLockBaseAddress(output, []) == kCVReturnSuccess else { throw ExportError.unavailable }
        defer { CVPixelBufferUnlockBaseAddress(output, []) }
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let address = CVPixelBufferGetBaseAddress(output),
              let context = CGContext(data: address, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(output),
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: flags) else { throw ExportError.unavailable }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setBlendMode(.copy)
        context.draw(image, in: rect)
        return output
    }
}
#endif
