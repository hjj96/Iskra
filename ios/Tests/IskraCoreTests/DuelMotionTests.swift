import XCTest
@testable import IskraCore

final class DuelMotionTests: XCTestCase {
    func testAttackActionSeatsEachEmitterBeforeIgnition() {
        for weapon in [WorkshopTwinWeapon.flame,.cryo] {
            for hz in [30,60,120] {
                func pose(_ stage: BossPoseStage?, _ q:Double, _ vent:Double = 0, reduced:Bool = false) -> DuelWeaponAction {
                    .init(weapon:weapon,stage:stage,progress:q,vent:vent,reduceMotion:reduced)
                }
                let cold = pose(nil,0), aimed = pose(.wind,1)
                XCTAssertLessThan(cold.pitch,-0.30)
                XCTAssertEqual(aimed.pitch,0)
                XCTAssertEqual(aimed.slide,0)
                XCTAssertEqual(aimed.tilt,pose(.active,0).tilt,accuracy:1e-8)
                var maximum = 0.0
                for i in 0...hz {
                    let t = Double(i)/Double(hz)
                    let firing = pose(.active,t)
                    XCTAssertEqual(firing.pitch,0)
                    XCTAssertEqual(firing.slide,0)
                    XCTAssertEqual(firing.pressure,1)
                    maximum = max(firing.recoil,maximum)
                    XCTAssertEqual(pose(.wind,t,reduced:true).tilt,0)
                    XCTAssertEqual(pose(.active,t,reduced:true).recoil,0)
                    XCTAssertEqual(pose(.recover,t,1-t,reduced:true).pitch,0)
                }
                XCTAssertGreaterThan(maximum,0.75)
                XCTAssertEqual(pose(.active,1).tilt,pose(.recover,0,1).tilt,accuracy:1e-8)
                XCTAssertEqual(pose(.recover,1,0).pitch,cold.pitch,accuracy:1e-8)
            }
        }
    }

    func testOnlySpentTwinLeavesItsMarkAndCoolingNeverMovesALiveLane() throws {
        for phase in [1,2] {
            let origins = [BattlePoint(x:-77,y:111),BattlePoint(x:77,y:112)]
            let pattern = WorkshopBossPattern(boss:.twins, center:origins[0],partner:origins[1],
                                               target:.zero,aim:-1.57,phase:phase)
            let first = pattern.attackPart(for:0)
            let second = pattern.attackPart(for:1)
            var seen = [false,false]
            for i in 0...700 {
                let t = Double(i)/120
                let positions = [pattern.position(of:0,at:t),pattern.position(of:1,at:t)]
                let progress = [pattern.residualHeat(of:0,at:t),pattern.residualHeat(of:1,at:t)]
                if let frame = pattern.frame(at:t) {
                    for mark in frame.marks {
                        let j = pattern.attackPart(for:mark.pass)
                        XCTAssertEqual(positions[j],origins[j])
                        XCTAssertEqual(progress[j],0)
                        if mark.isActive { seen[j] = true }
                    }
                    if seen[first], !seen[second], progress[first] > 0 {
                        XCTAssertEqual(positions[second],origins[second])
                    }
                }
                XCTAssertGreaterThan((positions[1] - positions[0]).length,100)
            }
            XCTAssertEqual(seen,[true,true])
            XCTAssertGreaterThan((pattern.position(of:first,at:5.7)-origins[first]).length,25)
            XCTAssertGreaterThan((pattern.position(of:second,at:5.7)-origins[second]).length,25)
        }
    }

    func testDuelOpensWithCrossStepAndKeepsBodiesInBounds() throws {
        for scenario in WorkshopPracticeScenario.bossDuels {
            let battle = Battle(seed:scenario.seed,startingPracticeScenario:scenario)
            battle.step(seconds:1.0/60,movement:.zero)
            let p = battle.units.map(\.position)
            for _ in 0..<32 { battle.step(seconds:1.0/60,movement:.zero) }
            XCTAssertFalse(p.isEmpty)
            for i in p.indices { XCTAssertGreaterThan((battle.units[i].position - p[i]).length,10) }
            for _ in 0..<970 {
                battle.step(seconds:1.0/60,movement:.zero)
                for unit in battle.units {
                    XCTAssertLessThanOrEqual(abs(unit.position.x)+unit.radius,WorkshopPracticeScenario.halfWidth+0.001)
                    XCTAssertLessThanOrEqual(abs(unit.position.y)+unit.radius,WorkshopPracticeScenario.halfHeight+0.001)
                }
            }
        }
    }
}
