import XCTest
@testable import IskraCore

final class PilotClearanceTests: XCTestCase {
    func testHullFollowsHelmetAndShoulderWithoutExpandingToWeapons() {
        let sockets: [String:CGPoint] = [
            "reactor": .init(x:14,y:24), "pelvis": .init(x:6,y:12),
            "helmetBrow": .init(x:16,y:52), "socket_shL": .init(x:-24,y:39),
            "armR": .init(x:58,y:12), "shLNose0": .init(x:-43,y:69)
        ]
        let mask = PilotClearance(ground:.zero,radius:14,sockets:sockets)
        XCTAssertEqual(mask.chest, sockets["reactor"])
        for key in ["reactor","helmetBrow","pelvis","socket_shL"] {
            XCTAssertTrue(mask.overlaps(sockets[key]!,pad:0))
        }
        for key in ["armR","shLNose0"] { XCTAssertFalse(mask.overlaps(sockets[key]!,pad:0)) }
        XCTAssertFalse(mask.overlaps(.init(x:0,y:-9),pad:3))
    }

    func testThinTrailCannotSlipThroughFromOutsideOppositeSides() {
        let mask = PilotClearance(ground:.zero,radius:12,sockets:[:])
        let a = CGPoint(x:-22,y:7), b = CGPoint(x:65,y:84)
        XCTAssertTrue(mask.crosses(from:a,to:b,pad:0))
        XCTAssertTrue(mask.crosses(from:b,to:a,pad:0))
        XCTAssertFalse(mask.crosses(from:.init(x:0,y:76),to:.init(x:70,y:12),pad:2))
        XCTAssertTrue(mask.crosses(from:.init(x:0,y:-61),to:.init(x:0,y:69),pad:1))
        let parallel = CGPoint(x:mask.body.maxX+1,y:13)
        XCTAssertTrue(mask.crosses(from:parallel,to:parallel,pad:1))
        XCTAssertFalse(mask.crosses(from:parallel,to:parallel,pad:0))
    }

    private func missile(_ side: CGFloat, angle: Double) -> ShotCorrection {
        let aim = ProjectileAim(risingFrom:.zero,direction:BattlePoint(angle:angle),toward:nil,speed:210,radius:3)
        let port = CGPoint(x:17*side,y:24)
        let rail = ShotCorrection.Rail(port:port,base:CGPoint(x:15*side,y:9),pilot:.zero,side:side)
        return ShotCorrection(originDelta:port,projectileOrigin:.init(x:0,y:0),duration:0.6,
                              holdsElevation:false,aim:aim,groundScale:0.74,rail:rail)
    }

    func testPairedShouldersFanOutThenJoinSimulationWithoutMovingHit() {
        for i in -8...8 {
            let angle = Double.pi*Double(i)/8
            let left = missile(-1,angle:angle), right = missile(1,angle:angle)
            XCTAssertEqual(left.offset(at:0),CGPoint(x:-17,y:24))
            XCTAssertEqual(right.offset(at:0),CGPoint(x:17,y:24))
            let t = right.duration*0.25
            XCTAssertGreaterThan(right.offset(at:t).x-left.offset(at:t).x,34)
            for path in [left,right] {
                XCTAssertEqual(path.offset(at:path.duration),.zero)
                XCTAssertEqual(path.offset(at:path.duration+0.15),.zero)
                let end = path.offset(at:path.duration-0.00001)
                XCTAssertLessThan(hypot(end.x,end.y),0.00001)
            }
        }
    }

    func testProjectedHeadingUsesRigAtLaunchAndVelocityAtContactOnAllDisplays() {
        let path = missile(1,angle:0)
        for hz in [30.0,60.0,120.0] {
            let dt = 1/hz
            let end = CGPoint(x:210*dt,y:0)
            let launch = path.projectedCourse(from:.zero,to:end,ascent:0,over:dt,age:0,fallback:-2)
            XCTAssertEqual(launch,1.44,accuracy:0.06)
            let approach = path.projectedCourse(from:.zero,to:end,ascent:CGFloat(-48*dt),over:dt,
                                                age:path.duration+0.01,fallback:-2)
            XCTAssertEqual(approach,atan2(CGFloat(-48),CGFloat(210)),accuracy:0.0001)
        }
        XCTAssertEqual(path.projectedCourse(from:.zero,to:.zero,ascent:2,over:0,age:0.002,fallback:1.04),1.04)
    }

    func testBloomClockRestartsAtUnstableOfficerImpact() {
        var field = CampaignFieldBurst(id:1,center:.zero,starts:2,damage:14)
        XCTAssertEqual(field.telegraph(at:field.impact).progress,1,accuracy:0.00001)
        field.fired = true
        XCTAssertEqual(field.telegraph(at:field.impact).progress,0)
        let flash = field.telegraph(at:(field.impact+field.expires)/2)
        XCTAssertEqual(flash.progress,0.5,accuracy:0.00001)
        XCTAssertTrue(flash.isActive)
        XCTAssertEqual(field.telegraph(at:field.expires+0.02).progress,1)
    }
}
