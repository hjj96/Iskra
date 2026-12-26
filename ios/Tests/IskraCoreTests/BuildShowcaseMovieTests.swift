import XCTest
@testable import IskraCore
#if canImport(AVFoundation)
import AVFoundation
import CoreGraphics
#endif

final class BuildShowcaseMovieTests: XCTestCase {
    func testNativeMovieContainsNineSecondsOfPortraitVideo() async throws {
        #if canImport(AVFoundation)
        guard #available(macOS 13, iOS 16, *) else { throw XCTSkip("Requires the release encoder") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iskra-test-\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try await BuildShowcaseMovie.render(to: url) { index in
            try Self.card(red: CGFloat(index) / CGFloat(AssemblySequence.frameCount))
        }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        let rate = try await track.load(.nominalFrameRate)
        XCTAssertEqual(duration.seconds, 9, accuracy: 1.0 / 24)
        XCTAssertEqual(size, CGSize(width: 720, height: 1280))
        XCTAssertEqual(rate, Float(AssemblySequence.fps), accuracy: 0.1)
        XCTAssertEqual(tracks.count, 1)
        #else
        throw XCTSkip("Native AVFoundation test runs on macOS and iOS")
        #endif
    }

    #if canImport(AVFoundation)
    private static func card(red: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 720, height: 1280, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: red, green: 0.32, blue: 0.4, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 720, height: 1280))
        return try XCTUnwrap(context.makeImage())
    }
    #endif
}
