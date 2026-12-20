#if canImport(AVFoundation)
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

/// Encodes rendered cards of a completed robot assembly for the system share sheet.
@available(iOS 16, macOS 13, *)
public enum BuildShowcaseMovie {
    private static let width = 720
    private static let height = 1280
    private static let fps = Int32(AssemblySequence.fps)
    private static let frameCount = AssemblySequence.frameCount

    private enum ExportError: Error { case unavailable }

    public static func write(_ cards: [CGImage], to output: URL) async throws {
        guard (2...6).contains(cards.count),
              cards.allSatisfy({ $0.width == width && $0.height == height }),
              !FileManager.default.fileExists(atPath: output.path) else { throw ExportError.unavailable }
        try await encode(to: output) { frame in
            let position = Double(frame * cards.count) / Double(frameCount)
            let current = min(cards.count - 1, Int(position))
            let next = min(cards.count - 1, current + 1)
            let opacity = max(0, min(1, (position - Double(current) - 0.81) / 0.19))
            return (cards[current], cards[next], opacity)
        }
    }

    /// The encoder provides back pressure. Retain one new rendered image per
    /// accepted frame, including on slow devices or while cancelling an export.
    public static func render(to output: URL,
                              frameAt: @escaping @MainActor @Sendable (Int) throws -> CGImage) async throws {
        try await encode(to: output) { index in
            let image = try await frameAt(index)
            guard image.width == width && image.height == height else { throw ExportError.unavailable }
            return (image, image, 0)
        }
    }

    private static func encode(to output: URL,
                               provide: @Sendable (Int) async throws -> (CGImage, CGImage, Double)) async throws {
        guard !FileManager.default.fileExists(atPath: output.path) else { throw ExportError.unavailable }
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
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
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
        let deadline = clock.now.advanced(by: .seconds(45))
        for frame in 0..<frameCount {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, clock.now < deadline else { throw writer.error ?? ExportError.unavailable }
                try await Task.sleep(for: .milliseconds(5))
            }
            let (current, next, opacity) = try await provide(frame)
            try Task.checkCancellation()
            let time = CMTime(value: Int64(frame), timescale: fps)
            let appended = try autoreleasepool {
                let buffer = try makeFrame(pool: pool, from: current, to: next, opacity: opacity)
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

    private static func makeFrame(pool: CVPixelBufferPool, from current: CGImage, to next: CGImage,
                                  opacity: Double) throws -> CVPixelBuffer {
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
        context.draw(current, in: rect)
        if opacity > 0, current !== next {
            context.setBlendMode(.normal)
            context.setAlpha(CGFloat(opacity))
            context.draw(next, in: rect)
        }
        return output
    }
}
#endif
