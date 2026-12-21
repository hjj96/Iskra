import XCTest
@testable import IskraCore

final class DrivePulseTests: XCTestCase {
    func testReleaseMatchesTheActualDamageBoundary() throws {
        for hz in [30,60,120] {
            var previous = 0.0
            for i in -Int(DrivePulse.warmup*Double(hz))...Int(DrivePulse.cooldown*Double(hz)) {
                let elapsed = Double(i)/Double(hz)
                let sample = try XCTUnwrap(DrivePulse(age:elapsed, quiet:false))
                XCTAssertEqual(sample.radius,PrototypeOverdrive.activationPulse.radius)
                XCTAssertTrue((0...1).contains(sample.energy))
                XCTAssertGreaterThanOrEqual(sample.crest,previous)
                XCTAssertLessThanOrEqual(sample.crest,sample.radius)
                if i < 0 { XCTAssertEqual(sample.crest,0) }
                if i == 0 { XCTAssertEqual(sample.energy,1); XCTAssertGreaterThan(sample.crest,0) }
                previous = sample.crest
                for j in 0..<12 {
                    if let s = sample.stroke(index:j,blades:12) {
                        XCTAssertTrue(s.angle.isFinite)
                        XCTAssertTrue((0...1).contains(s.opacity))
                        XCTAssertLessThanOrEqual(s.nose,sample.radius)
                        XCTAssertLessThanOrEqual(s.tail,sample.radius)
                        if i < 0 { XCTAssertGreaterThan(s.tail,s.nose) }
                        else { XCTAssertLessThan(s.tail,s.nose) }
                    }
                }
            }
        }
        XCTAssertNil(DrivePulse(age:0.49,quiet:false))
        XCTAssertNil(DrivePulse(age:.infinity,quiet:false))
        XCTAssertNil(DrivePulse(age:-2,quiet:false))
    }

    func testReducedMotionSendsNoMovingStrokes() throws {
        for age in [-0.16,0,0.12,0.28] {
            let sample = try XCTUnwrap(DrivePulse(age:age,quiet:true))
            XCTAssertNil(sample.stroke(index:2,blades:6))
            XCTAssertEqual(sample.crest,age < 0 ? 0 : sample.radius)
        }
        for heat in [true,false] {
            let a = try XCTUnwrap(TrailHeat(remaining:0.2,id:29,heat:heat,quiet:true))
            let b = try XCTUnwrap(TrailHeat(remaining:1.55,id:41,heat:heat,quiet:true))
            XCTAssertEqual(a.glow,b.glow)
            XCTAssertEqual(a.lift,b.lift)
            XCTAssertEqual(a.bubble,b.bubble)
        }
    }

    func testVentsCoolIndependentlyAndExpireWithTheirContacts() throws {
        for heat in [true,false] {
            let life = heat ? TrailHeat.hotLifetime : TrailHeat.acidLifetime
            let a = try XCTUnwrap(TrailHeat(remaining:life,id:24,heat:heat,quiet:false))
            let b = try XCTUnwrap(TrailHeat(remaining:life,id:25,heat:heat,quiet:false))
            XCTAssertNotEqual(a.lift,b.lift)
            XCTAssertEqual(a.age,0)
            for i in 1...150 {
                let remaining = life*Double(i)/150
                let t = try XCTUnwrap(TrailHeat(remaining:remaining,id:i,heat:heat,quiet:false))
                XCTAssertTrue((0...1).contains(t.glow))
                XCTAssertTrue((0...1).contains(t.lift))
                XCTAssertTrue((0..<1).contains(t.bubble))
                if i == 1 { XCTAssertLessThan(t.glow,a.glow*0.52) }
            }
        }
        XCTAssertNil(TrailHeat(remaining:0,id:1,heat:true,quiet:false))
        XCTAssertNil(TrailHeat(remaining:.nan,id:1,heat:true,quiet:false))
    }
}
