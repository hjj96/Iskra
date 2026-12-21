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

extension HangarShowcaseTests {
    func testIntakeIsTheOnlyCommonDatumAtHandoff() throws {
        let q = RigAssembly.swap
        let seats = ["part_head", "part_legs", "part_core", "part_back", "slot_armL",
                     "slot_armR", "slot_shL", "slot_shR", "slot_back", "slot_chest",
                     "tool_armL", "tool_armR"]
        for n in 0...120 {
            let time = Double(n)/120
            let incoming = try XCTUnwrap(RigAssembly(phase:min(0.99999,q + (1-q)*time)))
            let outgoing = try XCTUnwrap(RigAssembly(phase:max(0.00001,q - q*time)))
            for key in seats {
                XCTAssertTrue((0...1).contains(incoming.material(key)))
                XCTAssertTrue((0...1).contains(outgoing.material(key)))
                if n == 0 { XCTAssertEqual(incoming.material(key),0,accuracy:1e-8) }
                if n == 120 { XCTAssertEqual(incoming.material(key),1,accuracy:1e-8) }
            }
            XCTAssertEqual(incoming.material("slot_armL"),incoming.material("slot_armR"))
            XCTAssertEqual(incoming.material("tool_armL"),incoming.material("tool_armR"))
            if incoming.material("slot_shL")>0 { XCTAssertEqual(incoming.chassis.presence,1,accuracy:1e-8) }
            if incoming.material("tool_armR") > 0 { XCTAssertGreaterThan(incoming.material("slot_armR"),0.54) }
        }
        let swap = try XCTUnwrap(RigAssembly(phase:q))
        let canvas = CGSize(width:362,height:338)
        for hub in [CGPoint(x:-8,y:22),CGPoint(x:14,y:44)] {
            let delta = swap.framing(canvas:canvas, origin:CGPoint(x:181,y:130), scale:3.75,
                                     hub:hub, rim:CGPoint(x:hub.x+7,y:hub.y))
            XCTAssertEqual(delta.origin.x + delta.scale*hub.x,canvas.width/2,accuracy:1e-5)
            XCTAssertEqual(delta.origin.y + delta.scale*hub.y,canvas.height/2,accuracy:1e-5)
            XCTAssertEqual(delta.scale*7,canvas.height*0.075,accuracy:1e-5)
        }
    }

    func testArrivalsAreReversibleAndDoNotRunForReducedMotion() throws {
        for t in [-1,0,0.1,0.4,1,2,.infinity,.nan] as [Double] {
            XCTAssertNil(RigAssembly.arrival(at:t,quiet:true))
        }
        XCTAssertNil(RigAssembly.arrival(at:RigAssembly.unveiling,quiet:false))
        for hz in [30,60,120] {
            var previous = 0.0
            for i in 0...hz {
                let t = Double(i)/Double(hz)
                let sample = try XCTUnwrap(RigAssembly.arrival(at:t,quiet:false))
                XCTAssertTrue(sample.incoming)
                XCTAssertGreaterThanOrEqual(sample.drive.presence,previous)
                XCTAssertEqual(sample, RigAssembly(phase:sample.phase))
                previous = sample.drive.presence
            }
        }
    }
}
