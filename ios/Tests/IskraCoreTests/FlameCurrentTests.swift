import XCTest
@testable import IskraCore

final class FlameCurrentTests: XCTestCase {
    private let reach = CGPoint(x:139,y:-26)
    private func jet(_ flow:inout FlameCurrent, t:Double,
                     x:CGFloat=0, end:Double=1, quiet:Bool=false) -> FlameCurrent.Frame? {
        flow.sample(from:CGPoint(x:x,y:18),vector:reach,radius:14,floor:0.74,time:t,
                    ignition:0,shutoff:end,seed:3,quiet:quiet)
    }

    func testFlowIsContinuousAcrossDamageTicksAndFrameRates() throws {
        var endpoints = [CGPoint]()
        for rate in [30,60,120] {
            var flow = FlameCurrent()
            for step in 0...rate {
                let t = Double(step)/Double(rate)
                let x = CGFloat(52*t)
                let sample = jet(&flow,t:t,x:x)
                if step == 0 { XCTAssertNil(sample); continue }
                let s = try XCTUnwrap(sample)
                XCTAssertEqual(s.root.x,x,accuracy:1e-6)
                XCTAssertEqual(s.root.y,18,accuracy:1e-6)
                XCTAssertGreaterThan(s.lip.x,s.root.x)
                if t>0.18 { XCTAssertGreaterThan(s.lip.x-s.root.x,125) }
                if step==rate { endpoints.append(s.lip) }
                for v in s.rind+s.body+s.light {
                    XCTAssertTrue(v.x.isFinite && v.y.isFinite)
                }
                XCTAssertFalse(s.cinders.isEmpty)
            }
        }
        for p in endpoints.dropFirst() {
            XCTAssertEqual(p.x,endpoints[0].x,accuracy:0.0001)
            XCTAssertEqual(p.y,endpoints[0].y,accuracy:0.0001)
        }
    }

    func testIgnitionMovesOutwardAndGasLeavesTheNozzleAtShutoff() throws {
        var a = FlameCurrent(), b = FlameCurrent()
        XCTAssertNil(jet(&a,t:-0.1))
        let first = try XCTUnwrap(jet(&a,t:0.01))
        XCTAssertLessThan(first.lip.x,15)
        for t in stride(from:0.02,through:0.3,by:0.02) {
            _ = jet(&a,t:t,end:0.3)
            _ = jet(&b,t:t,end:0.3)
        }
        let released = try XCTUnwrap(jet(&a,t:0.365,x:450,end:0.3))
        let stationary = try XCTUnwrap(jet(&b,t:0.365,x:0,end:0.3))
        XCTAssertEqual(released.root,stationary.root)
        XCTAssertEqual(released.lip,stationary.lip)
        XCTAssertGreaterThan(released.root.x,40)
        XCTAssertLessThan(released.energy,1)
        XCTAssertNil(jet(&a,t:0.55,end:0.3))
    }

    func testAJumpDoesNotPaintAFullScreenStrip() throws {
        var flow = FlameCurrent()
        _ = jet(&flow,t:0.15)
        let moved = try XCTUnwrap(jet(&flow,t:0.17,x:250))
        XCTAssertEqual(moved.root.x,250)
        XCTAssertLessThan(moved.lip.x,274)
        XCTAssertTrue(moved.rind.allSatisfy { $0.x >= 249 })
    }

    func testChangingTargetsCannotFoldTheStreamBackOnItself() throws {
        for hz in [30,60,120] {
            var flow = FlameCurrent()
            for step in 1...hz {
                let t=Double(step)/Double(hz)
                let yaw = Double(Int(t*5)%2)*1.44-0.72
                let vector = CGPoint(x:147*cos(yaw),y:147*sin(yaw)*0.74)
                let p = CGPoint(x:55*t,y:17*sin(8*t))
                let s = try XCTUnwrap(flow.sample(from:p,vector:vector,radius:14,floor:0.74,time:t,
                                                   ignition:0,shutoff:1.10,seed:1,quiet:false))
                let front = s.rind.count/2
                let axis=CGPoint(x:s.lip.x-s.root.x,y:(s.lip.y-s.root.y)/0.74)
                let scale=max(0.001,hypot(axis.x,axis.y))
                var previous:CGFloat = -1
                for j in 0..<front {
                    let a = s.rind[j], b = s.rind[s.rind.count-1-j]
                    let x = (a.x+b.x)*0.5-p.x, y = ((a.y+b.y)*0.5-p.y)/0.74
                    let advance = (x*axis.x+y*axis.y)/scale
                    XCTAssertGreaterThan(advance,previous-0.01)
                    previous=advance
                }
            }
        }
    }

    func testReducedEffectsKeepTheSameRangeAndRemoveCinders() throws {
        var a = FlameCurrent(), b = FlameCurrent()
        let vivid = try XCTUnwrap(jet(&a,t:0.5))
        let quiet = try XCTUnwrap(jet(&b,t:0.5,quiet:true))
        XCTAssertEqual(vivid.root,quiet.root)
        XCTAssertEqual(vivid.lip.x,quiet.lip.x,accuracy:2)
        XCTAssertLessThan(quiet.rind.count,vivid.rind.count)
        XCTAssertTrue(quiet.cinders.isEmpty)
        XCTAssertLessThan(quiet.energy,vivid.energy)
    }
}
