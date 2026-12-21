import Foundation
import XCTest
@testable import IskraCore

final class StreamAimTests: XCTestCase {
    private func liveRig(level: Int = 4, rear: Bool = false, stable: Bool = true) throws -> Battle {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.flamer, in:.armL, level:level))
        XCTAssertTrue(loadout.equip(.flamer, in:.armR, level:level))
        let game = Battle(seed:733, configuration:.init(bossTimeScale:1000, waveIntervalScale:1000, patrols:stable),
                          startingLoadout:loadout, sandbox:true)
        game.units = (0..<2).map { i in
            Unit(id:8100+i, kind:.brute, boss:nil, maxHealth:60_000, speed:0, radius:11, damage:0,
                 position:BattlePoint(x: i == 0 ? 21 : -21, y:rear ? 113 : -113), health:60_000, shotCooldown:60)
        }
        return game
    }

    func testReversalSeatsDirectGunsBeforeTheirFirstRound() throws {
        for weapon:WeaponID in [.blaster,.volt,.beltgun] {
            for slot:MountSlot in [.shL,.shR,.armL,.armR] {
                var kit=RobotLoadout()
                XCTAssertTrue(kit.equip(weapon,in:slot,level:7))
                let game=Battle(seed:12,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                                startingLoadout:kit,sandbox:true)
                game.units = try liveRig(rear:true).units
                var last=game.snapshot.playerOrientation.torsoHeading
                var first:Int?
                for n in 1...19 {
                    game.step(seconds:1.0/60,movement:.zero)
                    let frame=game.snapshot
                    let now=frame.playerOrientation.torsoHeading
                    XCTAssertLessThanOrEqual(abs(atan2(sin(now-last),cos(now-last))),0.3501)
                    last=now
                    if let round=frame.weaponEffects.last(where: { $0.kind == .shot }) {
                        first=n
                        XCTAssertGreaterThan(cos(now-round.heading),0.77)
                        XCTAssertGreaterThan(sin(round.heading),0.86)
                        break
                    }
                }
                let tick=try XCTUnwrap(first)
                XCTAssertGreaterThan(tick,5)
                XCTAssertLessThanOrEqual(tick,13)
            }
        }
    }

    func testAimingDoesNotStarveAnOpposingGunOrCancelVolley() throws {
        var kit=RobotLoadout()
        XCTAssertTrue(kit.equip(.cryo,in:.shL,level:5))
        XCTAssertTrue(kit.equip(.beltgun,in:.armR,level:7))
        XCTAssertTrue(kit.equip(.volt,in:.armL,level:7))
        let game=Battle(seed:822,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                        startingLoadout:kit,sandbox:true)
        game.units=try liveRig().units
        var live=Set<WeaponID>(), shots=Set<Int>()
        var hits=0
        for n in 0..<290 {
            for i in game.units.indices {
                let x = i == 0 ? 57.0 : -62.0
                game.units[i].position=BattlePoint(x:x,y:(n/54).isMultiple(of:2) ? 96 : -96)
            }
            game.step(seconds:1.0/60,movement:.init(x:0.11,y:0))
            let frame=game.snapshot
            for event in frame.weaponEffects where shots.insert(event.id).inserted {
                if event.kind == .impact { hits+=1 }
                guard event.kind == .shot || event.kind == .beam else {continue}
                live.insert(event.weapon)
                if event.kind == .shot { XCTAssertGreaterThan(cos(event.heading-frame.playerOrientation.torsoHeading),0.68) }
            }
        }
        XCTAssertEqual(live,[.volt,.beltgun,.cryo])
        XCTAssertGreaterThan(hits,3)
    }

    func testLegacyStarterStillFiresOnFirstTick() throws {
        var kit=RobotLoadout()
        XCTAssertTrue(kit.equip(.blaster,in:.armR))
        let game=Battle(seed:9,configuration:.init(),startingLoadout:kit,sandbox:true)
        game.units=try liveRig(rear:true).units
        game.step(seconds:1.0/60,movement:.zero)
        XCTAssertTrue(game.snapshot.weaponEffects.contains { $0.kind == .shot })
    }

    func testHandsWarmUpAndHitWhenTheFirstEnemyIsBehindThePilot() throws {
        for rear in [false,true] {
            let game = try liveRig(rear:rear)
            var seen = Set<MountSlot>()
            var first: Double?
            for _ in 0..<32 {
                game.step(seconds:1.0/60, movement:.zero)
                let snapshot = game.snapshot
                for effect in snapshot.weaponEffects where effect.flameEmission != nil {
                    if first == nil { first = snapshot.visualTime }
                    seen.insert(effect.slot)
                    let aim = BattlePoint(x:effect.target.x-effect.position.x, y:effect.target.y-effect.position.y)
                    XCTAssertGreaterThan(aim.y * (rear ? 1 : -1), 100)
                }
            }
            XCTAssertEqual(seen,[.armL,.armR])
            XCTAssertLessThan(try XCTUnwrap(first),0.18)
            XCTAssertTrue(game.units.allSatisfy { $0.health < 60_000 })
        }
    }

    func testRayHoldsOneEnemyAndTheFarLensUsesARealPort() throws {
        for evolution: EvolutionID? in [nil, .zero, .cryofork] {
            let mount = try XCTUnwrap(EquippedWeapon(weapon: .cryo, slot: .armR,
                level: evolution == nil ? 7 : Armory.campaignLevelLimit, evolution: evolution))
            let kit = try XCTUnwrap(RobotLoadout(weapons: [mount]))
            let game = Battle(seed:733, configuration:.init(bossTimeScale:1000, waveIntervalScale:1000, patrols:true),
                              startingLoadout:kit, sandbox:true)
            game.units = try liveRig().units
            var auxiliary = false
            var primary = false
            var marks = 0
            var distinct = Set<Int>()
            for n in 0..<120 {
                let d = n.isMultiple(of:2) ? 1.0 : -1.0
                game.units[0].position.y = -113 + d
                game.units[1].position.y = -113 - d
                game.step(seconds:1.0/60, movement:.zero)
                let snapshot = game.snapshot
                for e in snapshot.weaponEffects where e.weapon == .cryo && e.kind == .beam && distinct.insert(e.id).inserted {
                    let forward = cos(e.heading-snapshot.playerOrientation.torsoHeading)
                    XCTAssertGreaterThan(forward,0.44)
                    if e.usesMountedOrigin {
                        primary = true
                        if let contact = e.frostContact {
                            XCTAssertLessThan(contact.x,0)
                            marks += 1
                        }
                    } else {
                        auxiliary = true
                        let port = e.mountPort?.sourceAnchor(in:e.slot)
                        XCTAssertEqual(port,evolution == .cryofork ? "armRCryoFork1" : "armRCryoAux")
                    }
                }
            }
            XCTAssertTrue(primary)
            XCTAssertGreaterThanOrEqual(marks,10)
            XCTAssertEqual(auxiliary,evolution != nil)
        }
    }

    func testWholeIceForkFollowsTheWristWhenReversingBetweenDamageTicks() throws {
        for slot:MountSlot in [.armL, .armR, .shL, .shR] {
            let mount = try XCTUnwrap(EquippedWeapon(weapon:.cryo,slot:slot,level:Armory.campaignLevelLimit,
                                                       evolution:.cryofork))
            let kit = try XCTUnwrap(RobotLoadout(weapons:[mount]))
            let game = Battle(seed:733,configuration:.init(bossTimeScale:1000,waveIntervalScale:1000,patrols:true),
                              startingLoadout:kit,sandbox:true)
            game.units = [try liveRig().units[0]]
            var old = [Int:Double]()
            var shifted = 0
            let left = slot == .armL || slot == .shL
            for n in 0..<90 {
                game.units[0].position = BattlePoint(x:8,y:(n / 25).isMultiple(of:2) ? -98 : 98)
                game.step(seconds:1.0/60,movement:.init(x:0.36,y:0))
                let frame = game.snapshot
                let effects = frame.weaponEffects.filter { $0.kind == .beam && $0.slot == slot }
                guard let main = effects.last(where:{ $0.usesMountedOrigin }) else { continue }
                let aux = try XCTUnwrap(effects.first { $0.time == main.time && !$0.usesMountedOrigin })
                let change = main.heading - frame.playerOrientation.torsoHeading
                let local = (left ? 1.0 : -1.0) * atan2(sin(change),cos(change))
                XCTAssertGreaterThanOrEqual(local,-0.191)
                XCTAssertLessThanOrEqual(local,slot == .armL || slot == .armR ? 0.451 : 0.311)
                let yaw = aux.heading - main.heading
                if let before=old[main.id], let other=old[aux.id] {
                    XCTAssertEqual(cos(yaw),cos(other-before),accuracy:1e-6)
                    if abs(sin(main.heading-before)) > 0.03 { shifted += 1 }
                }
                old[main.id]=main.heading
                old[aux.id]=aux.heading
            }
            XCTAssertGreaterThan(shifted,3)
        }
    }

    func testLegacyBeamsDoNotAcquirePatrolMountAssist() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.cryo,in:.shL,level:7))
        let game = Battle(seed:23,configuration:.init(),startingLoadout:kit,sandbox:true)
        game.units = try liveRig().units
        game.step(seconds:1.0/60,movement:.zero)
        let effect = try XCTUnwrap(game.snapshot.weaponEffects.first { $0.kind == .beam })
        XCTAssertNil(effect.mountPort)
        XCTAssertNil(effect.frostContact)
        XCTAssertTrue(effect.usesMountedOrigin)
    }

    func testChangingNearestThreatCannotMakeTheFireCrossThePilot() throws {
        let game = try liveRig()
        var ids = Set<Int>()
        var emissions = 0
        for n in 0..<96 {
            let flip = n.isMultiple(of:2) ? 1.0 : -1.0
            let angle = n < 36 ? -Double.pi/2 : Double.pi/2
            game.units[0].position = BattlePoint(angle:angle) * (92+flip)
            game.units[1].position = BattlePoint(angle:-angle) * (92-flip)
            if n == 36 { game.units[1].position = game.units[0].position }
            if n >= 36 { game.units[1].position = BattlePoint(x:-24,y:97) }
            game.step(seconds:1.0/60, movement:.zero)
            let snapshot = game.snapshot
            for effect in snapshot.weaponEffects where effect.flameEmission != nil && ids.insert(effect.id).inserted {
                let angle = effect.heading - snapshot.playerOrientation.torsoHeading
                let turn = atan2(sin(angle),cos(angle)) * (effect.slot == .armL ? 1 : -1)
                XCTAssertGreaterThanOrEqual(turn,-0.191)
                XCTAssertLessThanOrEqual(turn,0.451)
                if n < 36 { XCTAssertLessThan(sin(effect.heading),-0.8) }
                if n > 65 { XCTAssertGreaterThan(sin(effect.heading),0.8) }
                emissions += 1
            }
        }
        XCTAssertGreaterThan(emissions,12)
    }

    func testFrameChargeCreatesAForwardFanWithoutDoublingTheCenterHit() throws {
        let fan = try liveRig()
        let single = try liveRig()
        var chassis = try XCTUnwrap(fan.chassisBuild)
        chassis.fit(try XCTUnwrap(ChassisModule(part:.core,rank:5,branch:.c)))
        fan.applyChassis(chassis)
        for battle in [fan,single] {
            battle.units = [battle.units[0]]
            battle.step(seconds:1.0/60, movement:.zero)
        }
        let jets = fan.snapshot.weaponEffects.filter { $0.flameEmission != nil }
        XCTAssertEqual(jets.count,2)
        XCTAssertTrue(jets.allSatisfy { $0.target.y < $0.position.y && $0.mountPort == .flame(rear:false) })
        XCTAssertNotEqual(jets.first?.heading,jets.last?.heading)
        XCTAssertLessThan(fan.units[0].health,60_000)
        // The frame also adds might. Compare raw damage per unit of power.
        let paid = (60_000-fan.units[0].health)/fan.weaponPower
        let control = (60_000-single.units[0].health)/single.weaponPower
        XCTAssertEqual(paid,control,accuracy:0.01)
    }

    func testBackwardNozzleAndPreviousRecordingsKeepTheirOwnRule() throws {
        let game = try liveRig(level:8)
        let previous = try liveRig(rear:true, stable:false)
        XCTAssertFalse(previous.usesMountTracking)
        previous.step(seconds:1.0/60, movement:.zero)
        XCTAssertTrue(previous.snapshot.weaponEffects.contains { $0.flameEmission != nil })
        for _ in 0..<30 { game.step(seconds:1.0/60, movement:.zero) }
        let streams = game.snapshot.weaponEffects.filter { $0.slot == .armL && $0.flameEmission != nil }
        let front = try XCTUnwrap(streams.first(where: { $0.usesMountedOrigin }))
        let returnJet = try XCTUnwrap(streams.first(where: { !$0.usesMountedOrigin && $0.time == front.time }))
        XCTAssertEqual(cos(front.heading-returnJet.heading),-1,accuracy:1e-8)
        XCTAssertEqual(returnJet.mountPort?.sourceAnchor(in:.armL),"armLRear")
    }
}
