import XCTest
@testable import IskraCore

final class BreakerDriveTests: XCTestCase {
    func testEachArmFoldsAtItsOwnElbowAndLightsOnlyDuringItsPass() {
        for phase in [1,2] {
            for hz in [30,60,120] {
                let plan = WorkshopBossPattern(boss:.breaker,center:BattlePoint(x:43,y:89),
                                              partner:nil,target:.zero,aim:-1.6,phase:phase)
                var live = [0,0]
                var charged = [0.0,0.0]
                var extended = [0.0,0.0]
                var last = [1.0,1.0]
                for i in 0...hz*6 {
                    let t = Double(i)/Double(hz)
                    let frame = plan.frame(at:t)
                    for part in 0...1 {
                        let p = plan.breakerDrive(of:part,at:t)
                        let side = part == 0 ? -1:1
                        XCTAssertEqual(p.motorRoll(side:side,quiet:true),0)
                        XCTAssertEqual(p.motorRoll(side:side,quiet:false),-p.motorRoll(side:-side,quiet:false))
                        let inMotion = frame?.marks.contains(where:{ plan.attackPart(for:$0.pass) == part && $0.isActive }) == true
                        XCTAssertEqual(inMotion,p.phase == .active)
                        if inMotion {
                            XCTAssertEqual(p.fold,1,accuracy:1e-8)
                            XCTAssertEqual(p.motorPitch,.pi/2,accuracy:1e-8)
                            XCTAssertEqual(p.extensionLength,BreakerDrive.reach,accuracy:1e-8)
                            live[part] += 1
                        } else {
                            XCTAssertEqual(p.exhaust,0)
                        }
                        if i > 0 { XCTAssertLessThan(abs(last[part]-p.fold),0.17) }
                        charged[part] = max(charged[part],p.preload)
                        extended[part] = max(extended[part],p.exhaust)
                        last[part] = p.fold
                    }
                }
                for part in 0...1 {
                    XCTAssertGreaterThan(live[part],hz/3)
                    XCTAssertEqual(charged[part],1,accuracy:1e-8)
                    XCTAssertEqual(extended[part],1,accuracy:1e-8)
                    XCTAssertEqual(last[part],0)
                }
            }
        }
    }

    func testContactStaysAtTheEndOfTheLaneDuringCurvedReturn() {
        for phase in [1,2] {
            for angle in [-2.7,-1.23,0.12,2.1] {
                let plan = WorkshopBossPattern(boss:.breaker,center:BattlePoint(x:103,y:94),
                                               partner:nil,target:BattlePoint(x:40,y:-42),aim:angle,phase:phase)
                for part in 0...1 {
                    var first: Double?
                    var point: Vector2?
                    var armHome = BattlePoint(x:0,y:0)
                    var hand = armHome
                    for frame in 0...800 {
                        let time = Double(frame)/120
                        let drive = plan.breakerDrive(of:part,at:time)
                        let location = plan.position(of:part,at:time)
                        let height = plan.height(of:part,at:time)
                        if frame == 0 { armHome = location }
                        else {
                            XCTAssertLessThan((location-hand).length,8.5)
                            XCTAssertGreaterThanOrEqual(height,11.59)
                        }
                        hand = location
                        guard let contact = drive.contact else { continue }
                        if first == nil {
                            XCTAssertEqual(height,11.6,accuracy:0.02)
                            XCTAssertEqual(contact.position,location.vector)
                            first = time
                            point = contact.position
                        }
                        XCTAssertEqual(point,contact.position)
                        XCTAssertTrue((0...1).contains(contact.fraction))
                        XCTAssertFalse(plan.strike(at:location,from:time,to:time).contains(part == plan.attackPart(for:0) ? 0:1))
                    }
                    XCTAssertNotNil(first)
                    XCTAssertLessThan((armHome-hand).length,0.001)
                }
            }
        }
    }
}
