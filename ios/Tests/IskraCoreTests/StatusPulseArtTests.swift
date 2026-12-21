import Foundation
import XCTest
@testable import IskraCore

final class StatusPulseArtTests: XCTestCase {
    private func sample(_ reaction:StatusReaction, _ tick:Int, hz:Double = 60,
                        quiet:Bool = false, crowded:Bool = false) -> StatusPulseArt {
        let pulse = StatusReactionPulse(id:84,reaction:reaction,origin:.zero,
                    targetPoints:[.init(x:41,y:-25),.init(x:81,y:75),.init(x:115,y:-10)],
                    radius:64,impactTime:4,duration:0.9,showsCaption:true,poolRadius:nil,poolDuration:nil)
        return StatusPulseArt(event:pulse,time:4+Double(tick)/hz,floor:0.72,quiet:quiet,crowded:crowded)
    }

    func testOnlyIceRelaysHitInOrderAndFireFansFromOrigin() {
        let start=sample(.superconductor,1)
        XCTAssertEqual(start.links.count,1)
        let ice=sample(.superconductor,10)
        let fire=sample(.plasma,10)
        XCTAssertEqual(ice.links.count,3)
        XCTAssertEqual(fire.links.count,3)
        var previous=ice.origin
        for link in ice.links {
            XCTAssertTrue(link.damage)
            XCTAssertEqual(link.trace.conductor.first,previous)
            XCTAssertEqual(link.trace.conductor.last,link.target)
            previous=link.target
        }
        for link in fire.links {
            XCTAssertEqual(link.trace.conductor.first,fire.origin)
            XCTAssertEqual(link.trace.conductor.last,link.target)
        }
        XCTAssertEqual(ice.links.first?.target,CGPoint(x:41,y:-12))
        XCTAssertEqual(sample(.short,6).links.filter(\.damage).count,3)
        XCTAssertEqual(sample(.short,6).links.filter{ !$0.damage }.count,5)
    }

    func testOnlyGameplayTransfersRemainInReducedMotionAndOldFramesClear() {
        for kind in StatusReaction.allCases {
            let frame=sample(kind,5,quiet:true)
            XCTAssertTrue(frame.flakes.isEmpty)
            XCTAssertTrue(frame.links.allSatisfy(\.damage))
            XCTAssertLessThan(frame.heat,0.5)
            for outside in [-1,28,150] {
                let aged=sample(kind,outside)
                XCTAssertEqual(aged.heat,0)
                XCTAssertEqual(aged.ash,0)
                XCTAssertTrue(aged.links.isEmpty)
                XCTAssertTrue(aged.flakes.isEmpty)
            }
        }
    }

    func testCommonTicksHaveIdenticalContactsWithoutHistory() {
        for kind in StatusReaction.allCases {
            for i in 1...12 {
                let a=sample(kind,i,hz:30)
                let b=sample(kind,4*i,hz:120)
                XCTAssertEqual(a.flakes,b.flakes)
                XCTAssertEqual(a.links.map(\.trace.conductor),b.links.map(\.trace.conductor))
                XCTAssertTrue(a.flakes.allSatisfy { [$0.root,$0.left,$0.tip,$0.right].allSatisfy { $0.x.isFinite && $0.y.isFinite } })
                XCTAssertLessThanOrEqual(a.flakes.count,13)
                XCTAssertLessThanOrEqual(a.links.count,9)
            }
            let busy=sample(kind,6,crowded:true)
            XCTAssertLessThan(busy.flakes.count,sample(kind,6).flakes.count)
            XCTAssertEqual(busy.links.filter(\.damage).map(\.target),sample(kind,6).links.filter(\.damage).map(\.target))
        }
    }
}
