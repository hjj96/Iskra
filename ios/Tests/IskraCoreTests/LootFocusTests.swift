import XCTest
@testable import IskraCore

final class LootFocusTests: XCTestCase {
    let far = CGPoint(x: 800, y: -490)

    func testOneDropOrOneShotDoesNotDimTheMap() {
        var f = LootFocus()
        f.register(.zero, hostile:false)
        XCTAssertEqual(f.opacity(.experience, at:.zero, hero:far), 1)
        f.register(.zero, hostile:true)
        XCTAssertGreaterThan(f.opacity(.scrap, at:.zero, hero:far), 0.89)
        XCTAssertEqual(f.opacity(.scrap, at:CGPoint(x:186,y:-176), hero:far), 1)
        f.begin()
        XCTAssertEqual(f.opacity(.scrap, at:.zero, hero:far), 1)
    }

    func testDenseDangerOnlyDimsCommonRewardsAndRetainsApproachCue() {
        for p in [CGPoint.zero, CGPoint(x:-31,y:-31),CGPoint(x:118,y:16)] {
            var f = LootFocus()
            for i in 0..<90 {
                f.register(CGPoint(x:p.x+CGFloat(i%9)*3-12, y:p.y+CGFloat(i/9)*3-12),hostile:i%2 == 0)
            }
            for kind: PickupKind in [.experience,.scrap] {
                let crowded = f.opacity(kind,at:p,hero:far)
                XCTAssertGreaterThan(crowded,0.28)
                XCTAssertLessThan(crowded,0.40)
                XCTAssertGreaterThan(f.opacity(kind,at:p,hero:p),0.72)
            }
            for valuable: PickupKind in [.attractor,.emp,.repair,.supply,.trophy,.freeze] {
                XCTAssertEqual(f.opacity(valuable,at:p,hero:far),1)
            }
        }
    }

    func testMoveAcrossCellBoundaryIsContinuousEvenForNegativeCoordinates() {
        var f = LootFocus()
        for i in -3...3 {
            f.register(CGPoint(x:-55+CGFloat(i)*9,y:32),hostile:i>0)
        }
        let a = f.opacity(.scrap,at:CGPoint(x:-62.0001,y:34),hero:far)
        let b = f.opacity(.scrap,at:CGPoint(x:-61.9999,y:34),hero:far)
        XCTAssertEqual(a,b,accuracy:0.0001)
        XCTAssertLessThan(b,1)
        f.register(CGPoint(x:CGFloat.nan,y:CGFloat.infinity),hostile:true)
        XCTAssertEqual(f.opacity(.experience,at:CGPoint(x:CGFloat.infinity,y:0),hero:far),1)
    }

    func testSubmissionOrderDoesNotChangeTheSignal() {
        let samples = (0..<35).map { CGPoint(x:CGFloat($0%5)*23-51, y:CGFloat($0/5)*17-45) }
        func energy(_ indices: [Int]) -> CGFloat {
            var f = LootFocus()
            for i in indices { f.register(samples[i],hostile:i%5==1) }
            return f.opacity(.experience,at:CGPoint(x:-19,y:28),hero:far)
        }
        XCTAssertEqual(energy(Array(samples.indices)),energy(samples.indices.reversed()),accuracy:1e-5)
    }
}
