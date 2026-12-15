import XCTest
@testable import IskraCore

final class FieldLootRendererTests: XCTestCase {
    func testEveryRewardHasADistinctSolidIncludingBothTrophies() {
        let kinds: [PickupKind] = [.experience, .scrap, .repair, .attractor, .freeze, .emp, .supply, .trophy]
        var figures = kinds.map {
            FieldLootFigure(PickupState(id: 1, kind: $0, position: .zero, isLargeTrophy: false))
        }
        figures.append(FieldLootFigure(PickupState(id: 2, kind: .trophy, position: .zero, isLargeTrophy: true)))
        figures.append(.cache)
        XCTAssertEqual(Set(figures), Set(FieldLootFigure.allCases))
        var shapes = Set<Data>()
        for kind in figures {
            let mesh = FieldLootMesh(kind)
            let points = mesh.faces.flatMap(\.vertices)
            for coordinate in 0..<3 {
                let values = points.map { $0[coordinate] }
                XCTAssertGreaterThan((values.max() ?? 0) - (values.min() ?? 0), 2)
            }
            // Compare just the opaque silhouette. Recolouring the same item isn't enough.
            let bytes = FieldLootRenderer(kind).pixels(frame: kind.restingPose)
            let mask = Data(stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] == 255 ? UInt8(1) : 0 })
            XCTAssertTrue(shapes.insert(mask).inserted, kind.rawValue)
        }
        XCTAssertGreaterThan(FieldLootMesh(.largeTrophy).faces.count, FieldLootMesh(.trophy).faces.count)
    }

    func testAllPosesFitTheirPagesHaveReadableSolidsAndUsePremultipliedAlpha() {
        var totalBytes = 0
        for kind in FieldLootFigure.allCases {
            let renderer = FieldLootRenderer(kind)
            let n = renderer.size
            let width = n * kind.poseCount
            let data = renderer.strip()
            XCTAssertLessThanOrEqual(width, 4096)
            XCTAssertEqual(data.count, width * n * 4)
            totalBytes += data.count
            let rest = renderer.pixels(frame: kind.restingPose)
            for frame in 0..<kind.poseCount {
                var minX = n, maxX = 0, minY = n, maxY = 0
                var count = 0
                for y in 0..<n {
                    let row = (y * width + frame * n) * 4
                    if frame == kind.restingPose {
                        let j = y * n * 4
                        XCTAssertEqual(data[row..<row + n * 4], rest[j..<j + n * 4])
                    }
                    for x in 0..<n {
                        let i = row + x * 4
                        let alpha = data[i + 3]
                        if max(data[i], data[i+1], data[i+2]) > alpha {
                            XCTFail("Premultiplied coverage exceeded for \(kind), \(frame)")
                            return
                        }
                        if alpha == 255 {
                            count += 1
                            minX = min(minX, x)
                            minY = min(minY, y)
                            maxX = max(maxX, x)
                            maxY = max(maxY, y)
                        }
                    }
                }
                let context = "\(kind) frame \(frame)"
                XCTAssertGreaterThan(min(minX, minY, n-1-maxX, n-1-maxY), 3, context)
                if kind.poseCount > 1 {
                    let shadow = kind.pose(id: 1, time: 0, reduceMotion: true).lift
                    let bottom = Double(maxY + 1 - n / 2) / Double(FieldLootRenderer.scale)
                    XCTAssertGreaterThanOrEqual(shadow, bottom, context)
                }
                XCTAssertGreaterThan(count, n * n / 20, context)
                XCTAssertGreaterThanOrEqual(maxX - minX + 1, 6 * FieldLootRenderer.scale, context)
                XCTAssertGreaterThanOrEqual(maxY - minY + 1, 8 * FieldLootRenderer.scale, context)
            }
        }
        XCTAssertLessThan(totalBytes, 8 * 1024 * 1024)
    }

    func testCrateAndHatchFaceStraightAlongTheGridAtAllTimes() throws {
        for kind in [FieldLootFigure.supply, .cache] {
            let rest = kind.pose(id: 1, time: 0, reduceMotion: true)
            XCTAssertEqual(kind.poseCount, 1)
            XCTAssertEqual(kind.restingPose, 0)
            XCTAssertEqual(kind.heading(frame: rest.frame), 0)
            for i in 0...120 {
                XCTAssertEqual(kind.pose(id: i, time: Double(i) / 7, reduceMotion: false), rest)
            }
            // With straight sides the projected silhouette mirrors around x = 0.
            // Compare coverage only. Facets on the lit side remain brighter.
            let renderer = FieldLootRenderer(kind)
            let n = renderer.size, pixels = renderer.pixels(frame: rest.frame)
            for y in 0..<n {
                let left = (0..<n).first { pixels[4 * (y * n + $0) + 3] == 255 }
                let right = (0..<n).last { pixels[4 * (y * n + $0) + 3] == 255 }
                if let left, let right { XCTAssertEqual(left + right, n - 1, "\(kind) row \(y)") }
            }
        }
        let base = try XCTUnwrap(FieldLootMesh(.supply).faces.flatMap(\.vertices).map(\.z).min())
        let pose = FieldLootFigure.supply.pose(id: 3, time: 20, reduceMotion: false)
        XCTAssertEqual(pose.lift + base * cos(FieldLootFigure.cameraPitch), 0, accuracy: 1e-8)
    }

    func testOcclusionDoesNotDependOnFaceSubmissionOrder() {
        // The dark centre of a token and the rear of a waveguide should never
        // overwrite nearer surfaces. Check solid interiors, excluding shared edges.
        for kind in [FieldLootFigure.scrap, .attractor, .emp, .largeTrophy] {
            let renderer = FieldLootRenderer(kind)
            for frame in [0, 12, 24] {
                let pixels = renderer.pixels(frame: frame)
                var reversed = FieldLootMesh(kind)
                reversed.faces.reverse()
                let other = renderer.render(reversed, frame: frame, scale: FieldLootRenderer.scale)
                var changed = 0
                for i in stride(from: 0, to: pixels.count, by: 4) {
                    let delta = (0..<3).map { abs(Int(pixels[i + $0]) - Int(other[i + $0])) }
                    if delta.contains(where: { $0 > 24 }) { changed += 1 }
                }
                XCTAssertLessThan(changed, renderer.size, "\(kind) angle \(frame)")
            }
        }
    }

    func testMotionUsesOnlySessionTimeAndHoldsStillForReducedMotion() {
        for kind in FieldLootFigure.allCases {
            let rest = kind.pose(id: 7, time: 0, reduceMotion: true)
            XCTAssertEqual(rest.frame, kind.restingPose)
            XCTAssertEqual(rest, kind.pose(id: 32, time: 472, reduceMotion: true))
            XCTAssertEqual(rest, kind.pose(id: 1, time: .nan, reduceMotion: false))
            XCTAssertEqual(rest, kind.pose(id: 1, time: .greatestFiniteMagnitude, reduceMotion: false))
            var frames = Set<Int>()
            for i in 0...420 {
                let time = Double(i) / 60
                let pose = kind.pose(id: 7, time: time, reduceMotion: false)
                XCTAssertEqual(pose, kind.pose(id: 7, time: time, reduceMotion: false))
                XCTAssertLessThanOrEqual(abs(pose.lift - rest.lift), 1.06)
                frames.insert(pose.frame)
            }
            XCTAssertEqual(frames, Set(0..<kind.poseCount))
            if kind == .cache { XCTAssertEqual(rest.lift, 0) }
        }
    }
}
