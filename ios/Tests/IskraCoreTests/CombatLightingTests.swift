import XCTest
@testable import IskraCore

final class CombatLightingTests: XCTestCase {
    private func source(_ kind: WeaponEffectKind, _ weapon: WeaponID = .cannon,
                        from p: Vector2 = .init(x:10,y:0), to q: Vector2 = .init(x:60,y:0),
                        time: Double = 0, duration: Double = 0.3) -> WeaponEffectState {
        WeaponEffectState(id: 1, weapon: weapon, slot: .armR, evolution: nil, usesMountedOrigin: false,
                          kind: kind, position: p, target: q, heading: 0, radius: 32, time: time, duration: duration)
    }

    func testBeamAndReflectedLightStopAtTheEndOfTheActualSegment() {
        var field = CombatLighting()
        field.update([source(.beam,.cryo,to:.init(x:230,y:0))],time:0.02,quiet:false)
        let hotSpot = field.sample(at:.init(x:130,y:15))
        XCTAssertGreaterThan(hotSpot.power,0.12)
        XCTAssertLessThan(hotSpot.direction.y,0)
        XCTAssertGreaterThan(hotSpot.tint.z,hotSpot.tint.x)
        XCTAssertEqual(field.sample(at:.init(x:290,y:0)),.unlit)
        XCTAssertEqual(field.sample(at:.init(x:130,y:43)),.unlit)
        XCTAssertGreaterThan(hotSpot.exposure(on:SIMD3(0,-1,0)),hotSpot.exposure(on:SIMD3(0,1,0)))
    }

    func testGunCopiesShareExposureAndTheHeroRemainsNeutral() {
        let boom = source(.blast)
        var field = CombatLighting()
        field.update([boom],time:0,quiet:false)
        let first = field.sample(at:.zero)
        XCTAssertGreaterThan(first.tint.x,first.tint.z)
        XCTAssertGreaterThan(first.power,0.4)
        field.update(Array(repeating:boom,count:100),time:0,quiet:false)
        XCTAssertEqual(field.count,CombatLighting.capacity)
        XCTAssertEqual(first.power,field.sample(at:.zero).power,accuracy:1e-8)
        XCTAssertLessThanOrEqual(field.sample(at:.zero,pilot:true).power,0.32)
        field.update([boom],time:0,quiet:true)
        XCTAssertLessThan(field.sample(at:.zero).power,first.power*0.5)
    }

    func testNoLightFromPredictionsOrAfterAnEvent() {
        var field = CombatLighting()
        let events = [source(.arc,.arc,time:1),source(.warning,duration:20)]
        for t in [0.0,0.999,1.3,1.5,50] {
            field.update(events,time:t,quiet:false)
            XCTAssertEqual(field.sample(at:.zero),.unlit)
        }
        field.update(events,time:1.04,quiet:false)
        XCTAssertGreaterThan(field.sample(at:.zero).power,0.2)
        field.update([source(.impact,from:.init(x:.infinity,y:0))],time:0,quiet:false)
        XCTAssertEqual(field.sample(at:.zero),.unlit)
    }

    func testBandOfShotReflectionHasAnIndependentCutoff() {
        var field = CombatLighting()
        let shot = source(.shot,.beltgun)
        field.update([shot],time:0,quiet:false)
        XCTAssertGreaterThan(field.sample(at:.zero).power,0.1)
        field.update([shot],time:0.116,quiet:false)
        XCTAssertEqual(field.sample(at:.zero),.unlit)
    }

    func testImpactRecoilAnchorsTheFeetAndReturnsAtEveryDisplayRate() {
        let point = SIMD3<Double>(0,0,45)
        for hz in [30,60,120] {
            var hit = ArmorImpact()
            func moment(_ tick: Int, _ hp: Double) -> ArmorLight {
                hit.sample(light:.unlit,at:Double(tick)/Double(hz),health:hp,maximum:100,
                           towardsPilot:.init(x:55,y:0),quiet:false)
            }
            XCTAssertEqual(moment(-1,100),.unlit)
            let first = moment(0,55)
            XCTAssertGreaterThan(first.power,0.38)
            let again = moment(0,55)
            XCTAssertEqual(first,again)
            var seen = false
            for i in 1...hz/3 {
                let frame = moment(i,55)
                let displaced = frame.recoil(point)
                XCTAssertEqual(frame.recoil(.zero),.zero)
                XCTAssertEqual(hypot(displaced.x,displaced.z),45,accuracy:1e-8)
                if i == hz/30 { seen = displaced.x < -1 }
                if i >= hz/5 { XCTAssertEqual(frame,.unlit) }
            }
            XCTAssertTrue(seen)
        }
    }

    func testReducedMotionKeepsTheDamageCueAndNeverShiftsAWeapon() {
        var impact = ArmorImpact()
        let direction = Vector2(x:2,y:3)
        _ = impact.sample(light:.unlit,at:0,health:100,maximum:100,towardsPilot:direction,quiet:true)
        let pose = impact.sample(light:.unlit,at:0.04,health:40,maximum:100,towardsPilot:direction,quiet:true)
        XCTAssertTrue(pose.power > 0 && pose.power < 0.15)
        XCTAssertEqual(pose.recoil(SIMD3(2,4,50)),SIMD3(2,4,50))
    }

    func testEliteArmorBreakUsesOneClockAndPodsFireAtTheSpawn() throws {
        let battle = Battle(seed:40,armoryEnabled:true)
        battle.deployEnemy(.brute,at:BattlePoint(x:120,y:0),elite:CampaignEliteSpawn(kind:.brute,affix:.armored))
        let intact = try XCTUnwrap(battle.snapshot.enemies.first?.elite)
        XCTAssertEqual(intact.deployment(at:10,integrity:1,quiet:false),0)
        battle.damageUnit(at:0,amount:450)
        let opened = try XCTUnwrap(battle.snapshot.enemies.first?.elite)
        let hit = try XCTUnwrap(opened.breachedAt)
        XCTAssertEqual(opened.deployment(at:hit+0.155,integrity:0.5,quiet:false),0.5,accuracy:0.0001)
        XCTAssertEqual(opened.deployment(at:hit,integrity:0.5,quiet:true),1)
        XCTAssertEqual(opened.deployment(at:hit+0.4,integrity:0.5,quiet:false),1)
        battle.damageUnit(at:0,amount:2)
        XCTAssertEqual(battle.snapshot.enemies.first?.elite?.breachedAt,hit)
        var brood = CampaignEliteRuntime(affix:.brood)
        XCTAssertEqual(brood.status.deployment(at:15,integrity:1,quiet:false),0)
        brood.broodRemaining = 0.07
        XCTAssertGreaterThan(brood.status.deployment(at:15,integrity:1,quiet:false),0.96)
        let field = CampaignFieldBurst(id:1,center:.zero,starts:2,damage:14)
        XCTAssertTrue(field.telegraph(at:2.4).isEliteBurst)
        XCTAssertNil(field.telegraph(at:2.4).activeTimeRemaining)
    }
}
