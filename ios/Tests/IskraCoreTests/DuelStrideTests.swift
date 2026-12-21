import XCTest
@testable import IskraCore

final class DuelStrideTests: XCTestCase {
    func testSidestepLiftsAlternatingShoesAndSettlesAtTheMark() {
        for wide in [false,true] {
            var maxTravel = [Double]()
            for rate in [30,60,120] {
                var gait = DuelStride()
                var left = 0.0, right = 0.0, extent = 0.0
                for i in 0...rate*2 {
                    let t = Double(i)/Double(rate)
                    let p = Vector2(x:48*min(1,t),y:0)
                    let pose = gait.sample(at:t,position:p,heading:-.pi/2,
                                           stage:i>=rate ? .wind:nil,progress:t-1,
                                           exposed:false,wide:wide,quiet:false)
                    let l = pose.foot(-1), r = pose.foot(1)
                    XCTAssertEqual(l.x,-r.x,accuracy:1e-8)
                    XCTAssertEqual(l.y,0,accuracy:1e-8)
                    XCTAssertEqual(min(l.z,r.z),0)
                    extent = max(extent,abs(l.x))
                    left = max(left,l.z)
                    right = max(right,r.z)
                    if t >= 1.5 {
                        XCTAssertEqual(l,.zero)
                        XCTAssertEqual(r,.zero)
                    }
                }
                XCTAssertGreaterThan(left,3.8)
                XCTAssertGreaterThan(right,3.8)
                XCTAssertGreaterThan(extent,4.0)
                maxTravel.append(extent)
            }
            XCTAssertLessThan(maxTravel.max()!-maxTravel.min()!,0.13)
        }
    }

    func testLockQuietAndPauseReset() {
        var tracker = DuelStride()
        func sample(_ t:Double,_ h:Double,_ phase:BossPoseStage?,_ progress:Double,
                    quiet: Bool = false) -> DuelStride.Pose {
            tracker.sample(at:t,position:.init(x:t*36,y:0),heading:h,stage:phase,
                           progress:progress,exposed:phase == .recover,wide:false,quiet:quiet)
        }
        let a = sample(0, .pi-0.01,nil,0)
        let b = sample(0.01,-.pi+0.01,.wind,0.01)
        XCTAssertLessThan(abs(a.heading-b.heading),0.03)
        let p = sample(0.02,0,.wind,0.1)
        XCTAssertGreaterThan(abs(p.heading),2.8)
        XCTAssertEqual(sample(0.04,0.22,.wind,0.78).heading,0.22)
        XCTAssertEqual(sample(0.1,0.31,.active,0.3).heading,0.31)
        let opening = sample(0.19,0.31,.recover,0.1)
        XCTAssertGreaterThan(opening.opening,0)
        XCTAssertLessThan(opening.opening,1)
        let snap = sample(2,-1,.recover,0.9)
        XCTAssertEqual(snap.foot(1),.zero)
        XCTAssertEqual(snap.opening,1)
        let quiet = sample(2.02,0.5,nil,0,quiet:true)
        XCTAssertEqual(quiet.idle,0)
        XCTAssertEqual(quiet.travel,.zero)
        XCTAssertEqual(quiet.lift,0)
        XCTAssertEqual(quiet.opening,0)
    }
}
