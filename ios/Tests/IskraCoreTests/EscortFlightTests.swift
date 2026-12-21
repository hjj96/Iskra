import XCTest
@testable import IskraCore

final class EscortFlightTests: XCTestCase {
    private func makeFlight(_ id:EvolutionID) -> Battle {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.drones,in:.shL,level:12))
        XCTAssertTrue(kit.evolve(.drones,at:.shL,into:id,catalystRanks:[.back:5],progression:.campaign))
        let game=Battle(seed:5,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                        startingLoadout:kit,sandbox:true)
        game.units = [Unit(id:3029,kind:.brute,boss:nil,maxHealth:999,speed:0,radius:14,damage:0,
                           position:BattlePoint(x:103,y:28),health:999,shotCooldown:90)]
        return game
    }

    func testEscortsBankAroundPilotInsteadOfSwappingSidesInOneFrame() {
        for rate in [30,60,120] {
            var flight = EscortFlight(course: -.pi/2)
            let dt = 1.0/Double(rate)
            var last = flight.offset(right:true,outer:false)
            for _ in 0..<rate {
                _ = flight.advance(toward:.pi/2,target:BattlePoint(x:66,y:26),outer:false,dt:dt)
                let right = flight.offset(right:true,outer:false)
                let left = flight.offset(right:false,outer:false)
                XCTAssertLessThan((right-last).length,dt*230)
                XCTAssertEqual((right-left).length,78,accuracy:0.0001)
                last=right
            }
            XCTAssertEqual(sin(flight.course),1,accuracy:0.0001)
            XCTAssertTrue(flight.advance(toward:.pi/2,target:BattlePoint(x:66,y:26),outer:false,dt:dt))
        }
    }

    func testWingGunsLaunchAtIndividualNosesAndConverge() throws {
        let game = makeFlight(.wingpair)
        for _ in 0..<26 {
            game.step(seconds:1.0/60,movement:.zero)
            let frame = game.snapshot
            let rounds = frame.projectiles.filter { $0.evolution == .wingpair && !$0.isOrbital }
            if rounds.isEmpty { continue }
            let escorts = frame.projectiles.filter { $0.evolution == .wingpair && $0.isOrbital }
            XCTAssertEqual(escorts.count,2)
            XCTAssertEqual(rounds.count,2)
            for (index,escort) in escorts.enumerated() {
                let bullet = try XCTUnwrap(rounds.first { $0.mountPort == .escort(index) })
                let start = try XCTUnwrap(bullet.launchOrigin)
                XCTAssertEqual(start,escort.position)
                XCTAssertGreaterThan(cos(escort.heading-bullet.heading),0.977)
                XCTAssertNotNil(bullet.projectedAim)
            }
            return
        }
        XCTFail("No paired launch")
    }

    func testEveryHaloBeamReferencesItsOwnCrystalAcrossTheTwoOrbits() throws {
        let game = makeFlight(.halo)
        game.step(seconds:1.0/60,movement:.zero)
        let orbit = game.snapshot.projectiles.filter { $0.isOrbital && $0.evolution == .halo }
        let rays = game.snapshot.weaponEffects.filter { $0.kind == .beam && $0.evolution == .halo }
        XCTAssertEqual(orbit.count,12)
        XCTAssertGreaterThan(rays.count,2)
        for ray in rays {
            let crystal = try XCTUnwrap(orbit.first { $0.mountPort == ray.mountPort && $0.slot == ray.slot })
            XCTAssertEqual(ray.position,crystal.position)
            XCTAssertGreaterThan(ray.targetAltitude,0)
        }
        let signs=orbit.map { p in p.position.x*sin(p.heading)-p.position.y*cos(p.heading) }
        XCTAssertEqual(signs.filter{ $0<0 }.count,6)
        XCTAssertEqual(signs.filter{ $0>0 }.count,6)
    }
}
