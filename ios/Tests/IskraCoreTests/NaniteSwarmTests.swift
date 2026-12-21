import XCTest
@testable import IskraCore

final class NaniteSwarmTests: XCTestCase {
    private func fixture(_ path: EvolutionID?, slot: MountSlot = .back) throws -> Battle {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .nanites, slot: slot, level: path == nil ? 1 : 12, evolution: path))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        return Battle(seed: 74, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                      startingLoadout: loadout, sandbox: true)
    }

    func testSwarmOrientsEveryEmitterAlongItsOwnProjectedOrbit() throws {
        for slot:MountSlot in [.back, .chest] {
            for paired in [true,false] {
                let mount = try XCTUnwrap(fixture(.goo,slot:slot).snapshot.loadout?[slot])
                let swarm = NaniteSwarm(stats:mount.stats,area:1,evolution:.goo,slot:slot,paired:paired)
                for i in 0..<swarm.count(reduceMotion:false) {
                    for j in 0..<34 {
                        let time=Double(j)*0.103
                        func point(_ t:Double) -> NaniteSwarm.Particle {
                            swarm.particle(i,at:t,groundScale:0.72,reduceMotion:false)
                        }
                        let a=point(time-0.001), p=point(time), b=point(time+0.001)
                        let x=b.offset.x-a.offset.x, y=b.offset.y-a.offset.y
                        let dot = (cos(p.spin)*x + sin(p.spin)*y)/hypot(x,y)
                        XCTAssertEqual(dot,1,accuracy:1e-6)
                        XCTAssertEqual(p.front,p.facingDepth>0)
                        XCTAssertLessThanOrEqual(abs(p.facingDepth),1.00001)
                        XCTAssertTrue((0...1).contains(p.foreshortening))
                    }
                }
            }
        }
    }

    func testDashAndDirectionChangeKeepOneContinuousSwarmBetweenDamageTicks() throws {
        for slot in [MountSlot.chest, .back] {
            for path in [EvolutionID?.none, .goo, .repairSwarm] {
                let battle = try fixture(path, slot: slot)
                let initial = try XCTUnwrap(battle.snapshot.naniteSwarm)
                let dt = 1.0 / 60
                var eventIDs = Set<Int>()
                var greatestTravel = 0.0
                for frame in 0..<90 {
                    battle.step(seconds: dt, movement: Vector2(x: frame < 50 ? 1 : -1), dash: frame == 10)
                    let snapshot = battle.snapshot
                    greatestTravel = max(greatestTravel, snapshot.playerPosition.x)
                    XCTAssertEqual(snapshot.naniteSwarm, initial)
                    for pulse in snapshot.weaponEffects where pulse.kind == .zone && pulse.weapon == .nanites {
                        XCTAssertTrue(pulse.usesMountedOrigin)
                        XCTAssertEqual(pulse.radius, initial.radius)
                        eventIDs.insert(pulse.id)
                    }
                    let active = WeaponVisualBudget.active(snapshot.weaponEffects, at: snapshot.visualTime)
                    XCTAssertFalse(active.contains { $0.weapon == .nanites && $0.kind == .zone })
                }
                XCTAssertGreaterThan(greatestTravel, 100)
                XCTAssertGreaterThan(eventIDs.count, 2)
                XCTAssertLessThan(eventIDs.count, 12)
            }
        }
    }

    func testDamageStillPulsesAndGooDeathCloudKeepsItsOwnOrigin() throws {
        let battle = try fixture(.goo)
        let cloud = BattlePoint(x: -38, y: 7)
        let mount = try XCTUnwrap(battle.snapshot.loadout?[.nanites])
        battle.addField(WeaponField(id: battle.issueID(), mount: mount, behavior: .cloud,
                                    center: cloud, duration: 1.4, radius: 40, damage: 1))
        battle.units = [Unit(id: 1_000, kind: .brute, boss: nil, maxHealth: 1000, speed: 0, radius: 8,
                             damage: 0, position: BattlePoint(x: 86, y: 0), health: 1000, shotCooldown: 60)]
        let dt = 1.0 / 60
        battle.runArmory(dt, walked: 0, walkingDirection: .zero)
        let first = battle.units[0].health
        XCTAssertLessThan(first, 1000)
        battle.runArmory(dt, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(first, battle.units[0].health)
        for _ in 0..<28 { battle.step(seconds: dt, movement: Vector2(x: 1)) }
        let snapshot = battle.snapshot
        XCTAssertLessThan(battle.units[0].health, first)
        XCTAssertNotNil(snapshot.naniteSwarm)
        XCTAssertGreaterThan(snapshot.playerPosition.x, 40)
        let zones = WeaponVisualBudget.active(snapshot.weaponEffects, at: snapshot.visualTime).filter {
            $0.weapon == .nanites && $0.kind == .zone
        }
        XCTAssertEqual(zones.map(\.position), [cloud.vector])
        XCTAssertEqual(zones.first?.radius, 40)
    }

    func testOrbitPopulationDepthContinuityAndReducedMotion() throws {
        for (path, count) in [(EvolutionID?.none, 30), (.goo, 46), (.repairSwarm, 18)] {
            let swarm = try XCTUnwrap(fixture(path).snapshot.naniteSwarm)
            XCTAssertEqual(swarm.count(reduceMotion: false), count)
            XCTAssertEqual(swarm.count(reduceMotion: true), 12)
            var seen = Set<Bool>()
            for index in 0..<count {
                let first = swarm.particle(index, at: 180, groundScale: 0.74, reduceMotion: false)
                let next = swarm.particle(index, at: 180 + 1.0 / 60, groundScale: 0.74, reduceMotion: false)
                XCTAssertLessThan(hypot(next.offset.x - first.offset.x, next.offset.y - first.offset.y), swarm.radius * 0.031)
                seen.insert(first.front)
            }
            XCTAssertEqual(seen, [false, true])
            for index in 0..<12 {
                XCTAssertEqual(swarm.particle(index, at: 0, groundScale: 0.74, reduceMotion: true),
                               swarm.particle(index, at: 240, groundScale: 0.74, reduceMotion: true))
            }
        }
    }
}
