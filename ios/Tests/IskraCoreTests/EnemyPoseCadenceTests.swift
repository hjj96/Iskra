import XCTest
@testable import IskraCore

final class EnemyPoseCadenceTests: XCTestCase {
    func testOneMissDoesNotThrottleAndThreeConsecutiveMissesRecover() {
        var cadence = EnemyPoseCadence()
        for frame in 0...1 { cadence.recordFrame(at: Double(frame) / 30) }
        XCTAssertFalse(cadence.isConstrained)
        for frame in 2...3 { cadence.recordFrame(at: Double(frame) / 30) }
        XCTAssertTrue(cadence.isConstrained)
        for frame in 1...15 { cadence.recordFrame(at: 0.1 + Double(frame) / 60) }
        XCTAssertFalse(cadence.isConstrained)
        for frame in 1...4 { cadence.recordFrame(at: 0.35 + Double(frame) / 30) }
        XCTAssertTrue(cadence.isConstrained)
        cadence.recordFrame(at: 4)
        XCTAssertFalse(cadence.isConstrained)
    }

    func testAGroupHasStaggeredRasterWorkWithoutStarvingOneEnemy() {
        for (rate, expected) in [(120, 60), (60, 60), (40, 24), (30, 24)] {
            var cadence = EnemyPoseCadence()
            var totals = Array(repeating: 0, count: 6)
            for i in 0...rate { cadence.recordFrame(at: Double(i) / Double(rate)) }
            var last = (0..<6).map { cadence.strideSample(for: $0) }
            for i in 1...rate {
                cadence.recordFrame(at: 1 + Double(i) / Double(rate))
                var changed = 0
                for actor in 0..<6 {
                    let sample = cadence.strideSample(for: actor)
                    if last[actor] != sample {
                        changed += 1
                        totals[actor] += 1
                        last[actor] = sample
                    }
                }
                if rate == 120 { XCTAssertEqual(changed, 3) }
            }
            XCTAssertEqual(totals, Array(repeating: expected, count: 6))
        }
    }
}
