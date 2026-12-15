import XCTest
@testable import IskraCore

final class HangarShowcaseTests: XCTestCase {
    func testEveryShuffleStartsWithTheActualRigAndShowsEachExampleExactlyOnce() {
        let catalog = WorkshopReadyBuild.catalog.map(\.id)
        for _ in 0..<24 {
            let tour = HangarShowcase()
            var seen = [ChassisFinish]()
            let count = catalog.count + (catalog.count + 1) / 2
            for index in 0..<count {
                let t = Double(index) * HangarShowcase.interval
                let frame = tour.frame(at: t)
                XCTAssertEqual(frame.finish == nil, index.isMultiple(of: 3))
                XCTAssertEqual(frame.next, tour.frame(at: t + HangarShowcase.interval).finish)
                XCTAssertNotEqual(frame.finish, frame.next)
                if let finish = frame.finish { seen.append(finish) }
            }
            XCTAssertEqual(Set(seen), Set(catalog))
            XCTAssertEqual(seen.count, catalog.count)
            XCTAssertNil(tour.frame(at: Double(count) * HangarShowcase.interval).finish)
        }
    }

    func testSwapAtMaximumSeparationKeepsMatchedArmsAndSeatsFeetBeforeHead() {
        let tour = HangarShowcase()
        var last = tour.frame(at: 0)
        var exchanges = 0
        for tick in 1...3180 {
            let frame = tour.frame(at: Double(tick) / 60)
            XCTAssertEqual(frame.spread(for: .leftArm), frame.spread(for: .rightArm))
            XCTAssertLessThan(abs(last.yaw - frame.yaw), 0.01)
            XCTAssertTrue((0...1).contains(frame.glow))
            for group in PhaseBlinkGroup.allCases {
                XCTAssertTrue((0...frame.spread).contains(frame.spread(for: group)))
                XCTAssertLessThan(abs(last.spread(for: group) - frame.spread(for: group)), 0.07)
                if last.finish != frame.finish {
                    XCTAssertEqual(frame.spread(for: group), 1, accuracy: 1e-8)
                    XCTAssertGreaterThan(frame.glow, 0.9)
                }
            }
            if last.finish != frame.finish { exchanges += 1 }
            last = frame
        }
        XCTAssertEqual(exchanges, 10)
        let latch = tour.frame(at: HangarShowcase.hold + HangarShowcase.change * 0.82)
        XCTAssertLessThan(latch.spread(for: .legs), 0.01)
        XCTAssertGreaterThan(latch.spread(for: .head), 0.25)
    }

    func testTapAndPauseCanOnlyLeaveCompleteModelsWhenMotionIsOff() {
        let tour = HangarShowcase()
        for tick in 0..<650 {
            let t = Double(tick) * 0.17
            let current = tour.frame(at: t)
            let stopped = tour.frame(at: HangarShowcase.seek(from: t, next: false, animate: false))
            XCTAssertEqual(stopped.finish, current.finish)
            XCTAssertEqual(stopped.spread, 0)
            let skipped = tour.frame(at: HangarShowcase.seek(from: t, next: true, animate: false))
            XCTAssertEqual(skipped.finish, current.next)
            XCTAssertEqual(skipped.spread, 0)
            let manual = HangarShowcase.seek(from: t, next: true, animate: true)
            XCTAssertEqual(tour.frame(at: manual).finish, current.finish)
            XCTAssertEqual(tour.frame(at: manual + HangarShowcase.change).finish, current.next)
        }
    }
}
