import XCTest
@testable import IskraCore

final class RailDischargeTests:XCTestCase {
    func testRidgesTravelOnlyAfterTheFlashAndFadeIndependently() {
        for rate in [30,60,120] {
            for length in [20.0,95,388,1024] {
                var old = [0.0,0.0]
                var previous = 1.0
                for i in 0...rate {
                    let t = Double(i)/Double(rate)
                    let sample=RailDischarge(progress:t,quiet:false)
                    XCTAssertLessThanOrEqual(sample.glow,previous)
                    previous=sample.glow
                    for j in 0..<2 {
                        guard let crest = sample.ridge(j,length:length) else { continue }
                        XCTAssertGreaterThan(crest.position,old[j])
                        XCTAssertLessThanOrEqual(crest.position,length)
                        XCTAssertLessThan(crest.span,crest.position)
                        XCTAssertTrue((0...1).contains(crest.opacity))
                        old[j]=crest.position
                    }
                }
                XCTAssertGreaterThan(old.min()!,length*0.89)
            }
        }
        let end=RailDischarge(progress:.infinity, quiet:false)
        XCTAssertEqual(end.glow,0)
        XCTAssertEqual(end.core,0)
        XCTAssertNil(end.ridge(0,length:175))
        let quiet=RailDischarge(progress:0.3,quiet:true)
        XCTAssertGreaterThan(quiet.core,0.4)
        XCTAssertNil(quiet.ridge(0,length:250))
    }

    private func game(slot:MountSlot, long:Bool = false) throws -> Battle {
        let gun = try XCTUnwrap(EquippedWeapon(weapon:.rail,slot:slot,level:long ? 12:1,evolution:long ? .longrail:nil))
        let kit = try XCTUnwrap(RobotLoadout(weapons:[gun]))
        let field = Battle(seed:75,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                           startingLoadout:kit,sandbox:true)
        field.units=[Unit(id:921,kind:.brute,boss:nil,maxHealth:20000,speed:0,radius:7,damage:0,
                          position:BattlePoint(x:129,y:-17),health:20000,shotCooldown:100)]
        return field
    }

    func testSightTracksTheRealSeatAndClearsAtRelease() throws {
        for rate in [30,60,120] {
            for mount:MountSlot in [.shL,.shR,.back] {
                for long in [true,false] {
                    let field = try game(slot:mount,long:long)
                    var cue:Int?
                    var progress:Double=0
                    var fired=false
                    var initialHeading:Double?
                    for step in 0..<rate {
                        if step==2 { field.units[0].position.y = 104 }
                        field.step(seconds:1/Double(rate),movement:.zero)
                        let frame = field.snapshot
                        let sight=frame.weaponEffects.first { $0.kind == .warning && $0.slot == mount }
                        if let beam = frame.weaponEffects.first(where:{ $0.kind == .beam && $0.slot == mount }) {
                            XCTAssertNil(sight)
                            XCTAssertTrue(frame.weaponEffects.contains { $0.kind == .impact && $0.slot == mount })
                            XCTAssertGreaterThan(abs(beam.heading - (initialHeading ?? 0)),0.4)
                            fired=true
                            break
                        }
                        let aim = try XCTUnwrap(sight)
                        let signal = try XCTUnwrap(frame.weaponMountSignals.first { $0.slot == mount })
                        XCTAssertEqual(signal.action,.charge(0))
                        XCTAssertEqual(aim.heading,signal.heading,accuracy:1e-8)
                        XCTAssertEqual(aim.time,signal.startedAt,accuracy:1e-8)
                        XCTAssertEqual(aim.id,cue ?? aim.id)
                        let elapsed=signal.progress(at:frame.visualTime)
                        XCTAssertGreaterThanOrEqual(elapsed,progress)
                        progress=elapsed
                        if initialHeading == nil { initialHeading=aim.heading }
                        cue=aim.id
                        let direction=BattlePoint(angle:aim.heading)
                        let toTarget=field.units[0].position-BattlePoint(x:aim.position.x,y:aim.position.y)
                        XCTAssertEqual(toTarget.dot(direction.perpendicular),0,accuracy:0.02)
                    }
                    XCTAssertTrue(fired)
                }
            }
        }
    }

    func testReplacementTargetBeforeDischargeUsesSamePrimer() throws {
        let field = try game(slot:.shL)
        field.step(seconds:0.04,movement:.zero)
        let first = try XCTUnwrap(field.snapshot.weaponEffects.first { $0.kind == .warning })
        field.units[0] = Unit(id:943,kind:.brute,boss:nil,maxHealth:20000,speed:0,radius:7,damage:0,
                               position:BattlePoint(x:40,y:183),health:20000,shotCooldown:100)
        field.step(seconds:0.03,movement:.zero)
        let reacquired = try XCTUnwrap(field.snapshot.weaponEffects.first { $0.kind == .warning })
        XCTAssertEqual(first.id,reacquired.id)
        XCTAssertGreaterThan(abs(first.heading-reacquired.heading),1)
    }
}
