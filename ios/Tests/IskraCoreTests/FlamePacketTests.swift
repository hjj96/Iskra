import XCTest
@testable import IskraCore

final class FlamePacketTests: XCTestCase {
    let source = CGPoint(x:2,y:10)
    private func shot(age: Double, last: CGPoint? = nil, delta: CGPoint = CGPoint(x:126,y:0),
                      floor: CGFloat = 0.65, quiet: Bool = false) -> FlamePacket? {
        FlamePacket(first:source,last:last ?? source,span:delta,radius:14,floor:floor,
                    age:age,duration:0.18,lifetime:0.42,seed:77,quiet:quiet)
    }

    func testNovaColumnsGrowReleaseAndShareTheDamageClock() throws {
        func sample(_ second: Double, _ out: Int = 0, release: Double = 0, quiet: Bool = false) -> SolarPlume? {
            SolarPlume(from: source, heading: second*2.2+Double(out)*2*Double.pi/3, spin: 2.2,
                       length: 166, floor: 0.74, width: 14, time: second, burning: second, stopped: release,
                       phase: out, quiet: quiet)
        }
        XCTAssertNil(sample(0))
        XCTAssertNil(sample(.nan))
        XCTAssertNil(sample(0.9,release:0.41))
        let a = try XCTUnwrap(sample(0.02))
        XCTAssertLessThan(hypot(a.tip.x-source.x,(a.tip.y-source.y)/0.74), 40)
        let hot = try XCTUnwrap(sample(1.0))
        let cold = try XCTUnwrap(sample(1.25,release:0.32))
        XCTAssertEqual(hot.root,source)
        XCTAssertLessThan(cold.intensity,hot.intensity)
        XCTAssertGreaterThan(hypot(cold.root.x-source.x,(cold.root.y-source.y)/0.74),120)
        XCTAssertTrue(try XCTUnwrap(sample(1.2,quiet:true)).embers.isEmpty)
        for hz in [30,60,120] {
            var prior = [CGPoint]()
            for n in 1...hz {
                var tips = [CGPoint]()
                for k in 0..<3 {
                    let p = try XCTUnwrap(sample(Double(n)/Double(hz),k))
                    XCTAssertEqual(p.embers.count,7)
                    XCTAssertEqual(p.sheath.count,40)
                    XCTAssertTrue((p.sheath+p.stream+p.core).allSatisfy { $0.x.isFinite && $0.y.isFinite })
                    tips.append(CGPoint(x:p.tip.x-source.x,y:(p.tip.y-source.y)/0.74))
                    if !prior.isEmpty, n > hz/3 {
                        let shift = hypot(tips[k].x-prior[k].x,tips[k].y-prior[k].y)
                        XCTAssertLessThan(shift,465/CGFloat(hz))
                    }
                }
                XCTAssertEqual(tips.reduce(0){ $0+$1.x },0,accuracy:0.0001)
                XCTAssertEqual(tips.reduce(0){ $0+$1.y },0,accuracy:0.0001)
                prior=tips
            }
        }
    }

    func testSweepFollowsTheCurvedJetAndStopsAtTheLeadingEdge() throws {
        for f in [30,60,120] {
            for frame in 2...f {
                let t=Double(frame)/Double(f)
                let sweep=SupernovaSweep(count:3,radius:166,spin:2.2,heading:2.2*t,age:t,flameRate:60,beamScale:1)
                for port in 0..<3 {
                    let elapsed=t-Double(port)/60
                    if elapsed <= 0 {continue}
                    let theta=t*2.2+Double(port)*Double.pi*2/3
                    for quiet in [true,false] {
                        let jet=try XCTUnwrap(SolarPlume(from:.zero,heading:theta,spin:2.2,length:166,floor:0.74,
                                                         width:14.3,time:t,burning:elapsed,stopped:0,phase:port,quiet:quiet))
                        let tip=BattlePoint(x:jet.tip.x,y:jet.tip.y/0.74)
                        XCTAssertTrue(sweep.contains(tip,clearance:4))
                        XCTAssertFalse(sweep.contains(tip+tip.normalized()*9,clearance:4))
                    }
                }
                if t>0.28 {
                    // A straight cone would incorrectly hit here, far ahead of the actual tip.
                    XCTAssertFalse(sweep.contains(BattlePoint(angle:sweep.heading)*161,clearance:7))
                }
            }
        }
    }

    func testSupernovaDoesNotFireIntoAnEmptyRoom() {
        var kit=RobotLoadout()
        XCTAssertTrue(kit.equip(.flamer,in:.armL,level:12))
        XCTAssertTrue(kit.evolve(.flamer,at:.armL,into:.supernova,catalystRanks:[.back:5],progression:.campaign))
        let game=Battle(seed:5,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                        startingLoadout:kit,sandbox:true)
        game.units=[]
        for _ in 0..<60 { game.step(seconds:1.0/60,movement:.zero) }
        XCTAssertFalse(game.snapshot.weaponEffects.contains { $0.evolution == .supernova })
        XCTAssertFalse(game.snapshot.weaponMountSignals.contains { $0.evolution == .supernova })
    }

    func testNovaUsesThreeDifferentPortsOnEachWrist() throws {
        var kit = RobotLoadout()
        for slot:MountSlot in [.armL,.armR] {
            XCTAssertTrue(kit.equip(.flamer,in:slot,level:12))
            XCTAssertTrue(kit.evolve(.flamer,at:slot,into:.supernova,catalystRanks:[.back:5],progression:.campaign))
        }
        let game = Battle(seed:733, configuration:.init(bossTimeScale:1000, waveIntervalScale:1000, patrols:true),
                          startingLoadout:kit,sandbox:true)
        game.units = [Unit(id:8100,kind:.brute,boss:nil,maxHealth:999,speed:0,radius:14,damage:0,
                           position:BattlePoint(x:80,y:0),health:999,shotCooldown:90)]
        for _ in 0..<8 { game.step(seconds:1.0/60,movement:.zero) } // The second wrist is staggered by 95 ms.
        let directions = game.snapshot.weaponEffects.filter { $0.kind == .beam }.map { $0.heading - 2.2*$0.time }
        for i in directions.indices {
            for j in directions.indices where i < j {
                XCTAssertLessThan(cos(directions[i]-directions[j]),0.51)
            }
        }
        XCTAssertEqual(WeaponMountPort.nova(3).sourceAnchor(in:.shR),"shR")
        XCTAssertEqual(WeaponMountPort.nova(4).sourceAnchor(in:.shL),"shLJet1")
        for slot:MountSlot in [.armL,.armR] {
            let jets = game.snapshot.weaponEffects.filter { $0.slot == slot && $0.kind == .beam }
            XCTAssertEqual(jets.count,3)
            let names=jets.compactMap { $0.mountPort?.sourceAnchor(in:slot) }
            XCTAssertEqual(Set(names),Set([slot.rawValue,slot.rawValue+"Jet1",slot.rawValue+"Jet2"]))
            XCTAssertEqual(jets.first?.flameEmission?.angularVelocity,2.2)
            XCTAssertTrue(game.snapshot.weaponMountSignals.contains { $0.slot == slot && $0.action == .spin(2.2) })
        }
    }

    func testNeverProjectsAFullBeamBeforeTheFlameArrives() throws {
        for age in [-1,0,0.6,1,.infinity,.nan] { XCTAssertNil(shot(age:age)) }
        XCTAssertNil(shot(age:0.1,delta:.zero))
        let jet = try XCTUnwrap(shot(age:0.105))
        XCTAssertEqual(jet.nose.x,33.5,accuracy:1e-6)
        XCTAssertEqual(jet.tail,source)
        let trail = try XCTUnwrap(shot(age:0.42))
        XCTAssertEqual(trail.nose.x,128,accuracy:1e-6)
        XCTAssertGreaterThan(trail.tail.x,70)
        XCTAssertLessThan(try XCTUnwrap(shot(age:0.58)).opacity,trail.opacity)
    }

    func testEmissionStaysInTheProjectedPlaneAndCannotFollowADashAcrossTheArena() throws {
        for i in 1...58 {
            let time = Double(i)*0.01
            let flat = try XCTUnwrap(shot(age:time,floor:1))
            let angled = try XCTUnwrap(shot(age:time))
            let projected = try XCTUnwrap(shot(age:time,delta:CGPoint(x:0,y:81.9)))
            XCTAssertEqual(projected.nose.y-source.y,(flat.nose.x-source.x)*0.65,accuracy:1e-6)
            for (p,q) in zip(flat.flame,angled.flame) {
                XCTAssertEqual(p.x,q.x,accuracy:1e-6)
                XCTAssertEqual((p.y-source.y)*0.65,q.y-source.y,accuracy:1e-6)
                XCTAssertGreaterThanOrEqual(q.x,flat.tail.x-0.01)
                XCTAssertLessThanOrEqual(q.x,flat.nose.x+0.01)
            }
            let jumped = try XCTUnwrap(shot(age:time,last:CGPoint(x:420,y:620)))
            XCTAssertEqual(jumped.nose,angled.nose)
            XCTAssertLessThan(hypot(jumped.tail.x-angled.tail.x,jumped.tail.y-angled.tail.y),35)
            let quiet = try XCTUnwrap(shot(age:time,quiet:true))
            XCTAssertLessThan(quiet.flame.count,flat.flame.count)
            XCTAssertLessThanOrEqual(quiet.opacity,flat.opacity)
        }
    }
}
