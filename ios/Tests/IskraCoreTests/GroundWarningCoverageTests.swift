import XCTest
@testable import IskraCore

final class GroundWarningCoverageTests: XCTestCase {
    func testDistantWarningsDoNotDimUnrelatedEffectsAndNextFrameClearsCoverage() {
        var warnings = GroundWarningCoverage(groundScale: 0.74)
        let center = CGPoint(x: 10, y: 74)
        warnings.add(.circle(center: Vector2(x: 10, y: 100), radius: 20))
        XCTAssertEqual(warnings.opacity(at: center, radius: 10), 0.46)
        XCTAssertEqual(warnings.opacity(at: .zero, radius: 10), 1)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 10, y: 92.5), radius: 10), 0.73, accuracy: 1e-8)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 10, y: 97), radius: 10), 1)
        warnings.add(.safe(center: Vector2(x: 10, y: 100), radius: 22))
        XCTAssertEqual(warnings.opacity(at: center, radius: 10), 0.46)
        warnings.removeAll()
        XCTAssertEqual(warnings.opacity(at: center, radius: 10), 1)
    }

    func testRingOpeningAndGapsBetweenCrossArmsStayBright() {
        var warnings = GroundWarningCoverage()
        warnings.add(.ring(center: .zero, inner: 20, outer: 40))
        XCTAssertEqual(warnings.opacity(at: .zero, radius: 12), 1)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 0, y: -25), radius: 2), 0.46)
        warnings.removeAll()
        warnings.add(.cross(center: .zero, reach: 30, width: 10))
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: -20, y: -20), radius: 4), 1)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: -20, y: -3), radius: 4), 0.46)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 4, y: 29), radius: 4), 0.46)
    }

    func testDiagonalLaneHasFlatEndsAndFenceHasRoundContacts() {
        let end = Vector2(x: 60, y: 80)
        let beyond = CGPoint(x: 63, y: 84)
        var warnings = GroundWarningCoverage()
        warnings.add(.lane(start: .zero, end: end, width: 20))
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 30, y: 40), radius: 1), 0.46)
        XCTAssertEqual(warnings.opacity(at: beyond, radius: 1), 1)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 10, y: 60), radius: 2), 1)
        warnings.addFence(BattleHazardLane(start: .zero, end: end, width: 14), radius: 10)
        XCTAssertEqual(warnings.opacity(at: beyond, radius: 1), 0.46)
    }

    func testFanWidensTowardsEndAndDegenerateSegmentsAreIgnored() {
        var warnings = GroundWarningCoverage()
        warnings.add(.lane(start: .zero, end: .zero, width: 80))
        XCTAssertEqual(warnings.opacity(at: .zero, radius: 0), 1)
        warnings.add(.fan(start: .zero, end: Vector2(x: 100), nearWidth: 10, farWidth: 50))
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 12, y: 15), radius: 1), 1)
        XCTAssertEqual(warnings.opacity(at: CGPoint(x: 80, y: 15), radius: 1), 0.46)
    }

    func testPartiallyCoveredBeamRetainsItsVisibleLength() {
        var warnings = GroundWarningCoverage()
        let start = CGPoint(x: -90, y: 0), end = CGPoint(x: 90, y: 0)
        warnings.addRectangle(center: .zero, heading: .pi / 2, halfLength: 80, halfWidth: 20)
        let ratio = warnings.opacity(from: start, to: end, radius: 2)
        XCTAssertGreaterThan(ratio, 0.46)
        XCTAssertLessThan(ratio, 1)
        XCTAssertEqual(warnings.opacity(from: end, to: start, radius: 2), ratio, accuracy: 1e-8)
        XCTAssertEqual(warnings.opacity(from: .zero, to: .zero, radius: 0), 0.46)
    }
}
