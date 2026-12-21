import XCTest
@testable import IskraCore

final class TwinIgnitionTests: XCTestCase {
    func testVisibleFlameAndDamageFrontArriveTogether() throws {
        for rate in [30,60,120] {
            for target in [BattlePoint(x:80,y:18),BattlePoint(x:-50,y:-140),.zero] {
                let plan = WorkshopBossPattern(boss:.twins,center:BattlePoint(x:-77,y:120),
                                               partner:BattlePoint(x:77,y:120),target:target,aim:-1.6,phase:1)
                let launch = plan.warningDuration
                let idle = try XCTUnwrap(plan.frame(at:0.01)?.marks.first)
                guard case let .fan(a,b,near,far) = idle.shape else { return XCTFail("Missing fire cone") }
                let span = b-a
                let axis = span.normalized()
                let base = CGPoint(x:a.x,y:a.y*0.74+27)
                let view = CGPoint(x:span.x,y:span.y*0.74-27)
                var jet = FlameCurrent()
                let duration = WorkshopTwinWeapon.flame.activeDuration
                let transit = FlameCurrent.flightTime(over:span.length)
                var count = 0
                for i in 1...Int(0.35*Double(rate)) {
                    let dt = 1/Double(rate), t = Double(i)*dt
                    let q = min(1,t/transit)
                    let flame = try XCTUnwrap(jet.sample(from:base,vector:view,radius:36,floor:0.74,
                                                         time:t,ignition:0,shutoff:duration,seed:1,quiet:false,
                                                         fixedRange:span.length))
                    let dx = Double(flame.lip.x-base.x), dy = Double(flame.lip.y-base.y)/0.74
                    let vx = Double(view.x), vy = Double(view.y)/0.74
                    let head = (dx*vx+dy*vy)/(vx*vx+vy*vy)
                    XCTAssertEqual(head,q,accuracy:0.00001)
                    let time = launch+t
                    func hit(_ p: BattlePoint) -> Bool {
                        plan.strike(at:p,from:time-dt,to:time).contains(0)
                    }
                    XCTAssertTrue(hit(a+span*(q-0.002)))
                    if q < 0.99 {
                        XCTAssertFalse(hit(a+span*(q+0.006)))
                        count += 1
                    }
                    let f = q*0.9
                    let half = 0.5*(near+(far-near)*f)
                    XCTAssertTrue(hit(a+span*f + axis.perpendicular*(half-0.1)))
                    XCTAssertFalse(hit(a+span*f + axis.perpendicular*(half+0.1)))
                }
                XCTAssertGreaterThanOrEqual(count,4)
            }
        }
    }

    func testReenteringLateDoesNotReigniteTheFront() throws {
        var stream = FlameCurrent()
        for t in [0.02,0.44,0.60] {
            let frame = try XCTUnwrap(stream.sample(from:.zero,vector:CGPoint(x:163,y:0),radius:34,floor:0.74,
                                                   time:t,ignition:0,shutoff:0.72,seed:11,quiet:false,
                                                   fixedRange:163))
            if t > 0.4 { XCTAssertEqual(frame.lip.x,163,accuracy:1e-6) }
        }
    }
}
