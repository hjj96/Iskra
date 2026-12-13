import XCTest
@testable import IskraCore

final class TriangleArtProjectionTests: XCTestCase {
    func testSeatOrientationRetainsAllThreeAuthoredTips() throws {
        let nose = Vector2(x: 18, y: 7)
        let left = Vector2(x: 3, y: -4)
        let right = Vector2(x: 8, y: 12)
        let seat = try XCTUnwrap(TriangleArtProjection(seatTips: [nose, right, left]))
        for (projected, expected) in zip(seat.tips, [nose, left, right]) {
            assertEqual(projected, expected)
        }
        XCTAssertNil(TriangleArtProjection(seatTips: [nose, nose, nose]))
    }

    func testBankRaisesFrameAndNarrowsBothRearTips() {
        let center = Vector2(x: 0, y: 0)
        let level = TriangleArtProjection.flying(center: center, heading: 0, radius: 20, bank: 0, groundScale: 0.75)
        let banked = TriangleArtProjection.flying(center: center, heading: 0, radius: 20, bank: 1, groundScale: 0.75)
        XCTAssertEqual(banked.center.y, 3.2, accuracy: 1e-8)
        XCTAssertEqual(banked.forward.x, level.forward.x, accuracy: 1e-8)
        XCTAssertEqual(banked.sideways.y, level.sideways.y * 0.75, accuracy: 1e-8)
        XCTAssertEqual(banked.tips[0].y, 3.2, accuracy: 1e-8)
    }

    func testHalfTurnIntoDockDoesNotFlattenTheFrame() throws {
        let center = Vector2(x: 0, y: 0)
        let flight = TriangleArtProjection.flying(center: center, heading: .pi, radius: 20, bank: 0, groundScale: 0.75)
        let mounted = TriangleArtProjection.flying(center: center, heading: 0, radius: 20, bank: 0, groundScale: 0.75)
        let seat = try XCTUnwrap(TriangleArtProjection(seatTips: mounted.tips))
        let middle = seat.blended(toward: flight, flightProgress: 0.5)
        XCTAssertEqual(hypot(middle.forward.x, middle.forward.y), 20, accuracy: 1e-8)
        XCTAssertEqual(hypot(middle.sideways.x, middle.sideways.y), 15, accuracy: 1e-8)
        XCTAssertEqual(abs(middle.forward.y), 20, accuracy: 1e-8)
        XCTAssertEqual(seat.blended(toward: flight, flightProgress: 0), seat)
        XCTAssertEqual(seat.blended(toward: flight, flightProgress: 1), flight)
        XCTAssertEqual(TriangleArtProjection.separationProgress(distance: 1, reach: 4), 0.0625)
        XCTAssertEqual(TriangleArtProjection.separationProgress(distance: 3, reach: 4), 0.9375)
    }

    func testWakeClipsAtTheFrameEdgesInBothDirections() {
        let pose = TriangleArtProjection.flying(center: Vector2(x: 0, y: 0), heading: 0,
                                                 radius: 20, bank: 0, groundScale: 0.75)
        let start = Vector2(x: -25, y: 0)
        let end = Vector2(x: 25, y: 0)
        let outward = pose.trailOutside(from: start, to: end)
        let inward = pose.trailOutside(from: end, to: start)
        XCTAssertEqual(outward.count, 2)
        XCTAssertEqual(inward.count, 2)
        guard outward.count == 2, inward.count == 2 else { return }
        assertEqual(outward[0].start, start)
        assertEqual(outward[0].end, Vector2(x: -10, y: 0))
        assertEqual(outward[1].start, Vector2(x: 20, y: 0))
        assertEqual(outward[1].end, end)
        assertEqual(inward[0].end, outward[1].start)
        assertEqual(inward[1].start, outward[0].end)
        XCTAssertTrue(pose.trailOutside(from: Vector2(x: 1, y: 1), to: Vector2(x: 2, y: 1)).isEmpty)
    }

    private func assertEqual(_ point: Vector2, _ expected: Vector2, line: UInt = #line) {
        XCTAssertEqual(point.x, expected.x, accuracy: 1e-8, line: line)
        XCTAssertEqual(point.y, expected.y, accuracy: 1e-8, line: line)
    }
}
