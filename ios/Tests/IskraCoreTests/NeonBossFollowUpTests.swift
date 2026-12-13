import XCTest
@testable import IskraCore

final class NeonBossFollowUpTests: XCTestCase {
    func testSignaturePausesTheBaseClockAndAReadySignatureWaitsForAWalkingBoss() {
        var cycle = CampaignBossCycle(actorID: 8, boss: .reaper, phase: 1, map: .neon)
        XCTAssertNil(cycle.advance(0.65, phase: 1, active: nil, distance: 160, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.advance(0.35, phase: 1, active: nil, distance: 160, enraged: false, startAllowed: true), .signature)
        XCTAssertNil(cycle.advance(4, phase: 1, active: .signature, distance: 160, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.signatureTime, 12.9)
        XCTAssertEqual(cycle.baseTime, 1.85, accuracy: 1e-8)
        XCTAssertEqual(cycle.advance(1.85, phase: 1, active: nil, distance: 160, enraged: false, startAllowed: true),
                       .followUp(.scythes, turn: 1))
        XCTAssertNil(cycle.advance(12, phase: 1, active: .followUp, distance: 160, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.signatureTime, 0)
        XCTAssertEqual(cycle.advance(0, phase: 1, active: nil, distance: 160, enraged: false, startAllowed: true), .signature)
        XCTAssertEqual(cycle.advance(1.4, phase: 2, active: nil, distance: 160, enraged: false, startAllowed: true),
                       .followUp(.whirl, turn: 2))
    }

    func testBaselineRangeGatesAndOrdinaryCooldownCarryOver() {
        var dock = CampaignBossCycle(actorID: 1, boss: .dockkeeper, phase: 3, map: .neon, initialSignatureDelay: 20)
        XCTAssertNil(dock.advance(2.5, phase: 3, active: nil, distance: 245, enraged: false, startAllowed: true))
        XCTAssertEqual(dock.advance(0, phase: 3, active: nil, distance: 244.99, enraged: false, startAllowed: true),
                       .followUp(.shutters, turn: 1))
        XCTAssertEqual(dock.baseTime, 2.65 * 0.72, accuracy: 1e-8)

        var warden = CampaignBossCycle(actorID: 2, boss: .warden, phase: 2, map: .neon, initialSignatureDelay: 20)
        XCTAssertNil(warden.advance(2.5, phase: 2, active: nil, distance: 360 * 0.81, enraged: true, startAllowed: true))
        XCTAssertEqual(warden.advance(0, phase: 2, active: nil, distance: 291, enraged: true, startAllowed: true),
                       .followUp(.pulseVolley, turn: 1))
        XCTAssertEqual(warden.baseTime, 2.7 * 0.86 * 0.6, accuracy: 1e-8)
        XCTAssertEqual(CampaignBossFollowUps.idleCooldown(for: .leap, phase: 3, distance: 130, enraged: false), 0)
        XCTAssertEqual(CampaignBossFollowUps.idleCooldown(for: .scythes, phase: 2, distance: 130, enraged: false), 1.736, accuracy: 1e-8)
    }

    func testShuttersAndPulseVolleyKeepTheirAuthoredPassCountsAndRecovery() {
        for phase in 1...3 {
            let shutters = plan(.shutters, phase: phase)
            XCTAssertEqual(shutters.program.campaignFollowUp, .shutters)
            XCTAssertEqual(shutters.program.rustMove, .shutters)
            XCTAssertEqual(shutters.program.beats.count, phase)
            XCTAssertEqual(shutters.warning, [1.15, 1.10, 1.05][phase - 1])
            XCTAssertEqual(shutters.program.impactDuration, 0.62)
            XCTAssertEqual(shutters.openingDamage, 1.30)

            let volley = plan(.pulseVolley, phase: phase)
            XCTAssertEqual(volley.program.campaignFollowUp, .pulseVolley)
            XCTAssertEqual(volley.program.rustMove, .pulseVolley)
            XCTAssertEqual(volley.program.beats.count, phase)
            XCTAssertEqual(volley.warning, [0.98, 0.89, 0.80][phase - 1])
            XCTAssertEqual(volley.program.impactDuration, 0.22)
            XCTAssertEqual(volley.program.damageScale, 1.20)
        }
        let third = plan(.shutters, phase: 3).program.beats
        let centers = third.compactMap { RustBossCombat.shutterCenter($0[0].shape) }
        XCTAssertEqual(centers, [BattlePoint(x: 160, y: 0), BattlePoint(x: 288, y: 0), BattlePoint(x: 160, y: 0)])
    }

    func testConductorTracksUntilLastQuarterAndDoublesTheThirdPhaseLunge() {
        let lunge = plan(.lunge, phase: 3)
        XCTAssertEqual(lunge.warning, 0.8)
        XCTAssertEqual(lunge.program.interval, 0.55)
        XCTAssertEqual(lunge.program.impactDuration, 1.10)
        XCTAssertEqual(lunge.program.beats.count, 2)
        XCTAssertEqual(lunge.recovery, 1.10)
        if case let .lane(start, end, width) = lunge.program.beats[0][0].shape {
            XCTAssertEqual(start, .zero)
            XCTAssertEqual(end.x, 330 * 1.3 + 24, accuracy: 1e-9)
            XCTAssertEqual(width, 48)
        } else {
            XCTFail("Conductor should announce a lane")
        }
        let target = BattlePoint(x: 0, y: 100)
        XCTAssertEqual(CampaignBossFollowUps.lungeWindHeading(from: .zero, heading: 0, toward: target, age: 0,
                                                        remaining: 0.5, dt: 0.1), 0.3, accuracy: 1e-8)
        XCTAssertEqual(CampaignBossFollowUps.lungeWindHeading(from: .zero, heading: 0.7, toward: target, age: 0,
                                                        remaining: 0.26, dt: 0.1), 0.7)
    }

    func testArachnaWebBroodAndLeapUseDistinctLivePatterns() {
        let web = plan(.webGlobs, phase: 2)
        XCTAssertEqual(web.warning + web.program.impactDuration, 0.80, accuracy: 1e-8)
        XCTAssertEqual(CampaignBossFollowUps.webFlight, 0.90)
        XCTAssertEqual(web.program.beats[0].count, 5)
        for mark in web.program.beats[0] {
            XCTAssertFalse(mark.hits)
            XCTAssertEqual(mark.field?.kind, .web)
            XCTAssertEqual(mark.field?.duration, 7)
            if case let .circle(center, radius) = mark.shape {
                XCTAssertEqual(center, BattlePoint(x: 160, y: 0))
                XCTAssertEqual(radius, 48)
            } else {
                XCTFail("Web should mark the landing area")
            }
        }
        let openingBrood = plan(.eggClutch, phase: 1, elapsed: 540)
        XCTAssertEqual(openingBrood.program.beats[0].count, 4)
        XCTAssertEqual(openingBrood.program.beats[0].first?.egg?.delay, 2.4)
        XCTAssertEqual(openingBrood.program.beats[0].first?.egg?.hatchling, .skitter)
        let laterBrood = plan(.eggClutch, phase: 2, elapsed: 541)
        XCTAssertEqual(laterBrood.program.beats[0].count, 6)
        XCTAssertEqual(laterBrood.program.beats[0].first?.egg?.delay, 1.6)
        XCTAssertEqual(laterBrood.program.beats[0].first?.egg?.hatchling, .mini)
        XCTAssertEqual(laterBrood.program.beats[0].first?.egg?.count, 3)

        let leap = plan(.leap, phase: 3)
        XCTAssertEqual(leap.program.beats.count, 3)
        XCTAssertEqual(leap.program.interval, 0.42)
        XCTAssertEqual(leap.program.impactDuration, 0.70)
        XCTAssertEqual(leap.openingDamage, 1.35)
        if case let .circle(center, radius) = leap.program.beats[0][0].shape {
            XCTAssertEqual(center, BattlePoint(x: 160, y: 20))
            XCTAssertEqual(radius, 91)
            XCTAssertEqual(CampaignBossFollowUps.leapPosition(from: .zero, to: center, elapsed: 0.35),
                           BattlePoint(x: 80, y: 10))
        } else {
            XCTFail("Arachna should mark the aimed landing circle")
        }
        let edge = CampaignBossFollowUps.leapMark(toward: BattlePoint(x: 900, y: 20), velocity: BattlePoint(x: 130, y: 0))
        if case let .circle(center, _) = edge.shape {
            XCTAssertEqual(center, BattlePoint(x: 920, y: 20))
        } else {
            XCTFail("Arachna should mark the bounded landing circle")
        }
    }

    func testReaperOrdinaryCycleCarriesScythesWhirlAndWideGhostLanes() {
        let scythes = plan(.scythes, phase: 2)
        XCTAssertEqual(scythes.program.supplementalMove, .scythes)
        XCTAssertEqual(scythes.warning + scythes.program.impactDuration, 0.50, accuracy: 1e-8)
        XCTAssertEqual(scythes.program.beats[0].count, 2)
        let whirl = plan(.whirl, phase: 1)
        XCTAssertEqual(whirl.program.supplementalMove, .whirl)
        XCTAssertEqual(whirl.warning + whirl.program.impactDuration, 2.20, accuracy: 1e-8)
        XCTAssertEqual(whirl.recovery, 1.10)
        let dash = plan(.dash, phase: 3)
        XCTAssertEqual(dash.program.supplementalMove, .reaperDash)
        XCTAssertEqual(dash.program.beats[0].count, 3)
        XCTAssertEqual(dash.program.slide, 350)
        XCTAssertEqual(dash.program.impactDuration, 350.0 / 760, accuracy: 1e-8)
        let starts = dash.program.beats[0].compactMap { mark -> Double? in
            if case .lane(let start, _, _) = mark.shape { return start.y }
            return nil
        }
        XCTAssertEqual(starts.sorted(), [-95, 0, 95])
    }

    func testEveryNeonBossRunsAnOrdinaryAttackBetweenLiveSignatures() {
        let firstMoves: [(BossID, CampaignBossFollowUp, BattleTelegraphKind, Int)] = [
            (.dockkeeper, .shutters, .shutter, 1),
            (.serpent, .lunge, .attack, 1),
            (.arachna, .webGlobs, .web, 3),
            (.warden, .pulseVolley, .attack, 1),
            (.reaper, .scythes, .attack, 2),
        ]
        for (boss, move, kind, count) in firstMoves {
            let battle = encounter(boss)
            var sawSignatureOpening = false
            for _ in 0..<900 {
                battle.step(seconds: 1.0 / 60, movement: .zero)
                let snapshot = battle.snapshot
                if snapshot.hud.bossCue?.title == move.title {
                    XCTAssertTrue(sawSignatureOpening, "\(boss) used its ordinary move before the signature")
                    XCTAssertGreaterThanOrEqual(snapshot.telegraphs.filter { $0.kind == kind }.count, count)
                    break
                }
                sawSignatureOpening = sawSignatureOpening || snapshot.hud.bossVulnerable
            }
            XCTAssertEqual(battle.snapshot.hud.bossCue?.title, move.title)
            XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == kind }.count, count)
        }
    }

    func testReaperExposesItsDriveOnlyAfterBothScythesReturn() throws {
        let battle = encounter(.reaper, fraction: 0.5)
        let frame = 1.0 / 60
        advance(battle) { snap in snap.reaperPose?.kind == .whirl && (snap.reaperPose?.spin ?? 0) > 0 }
        XCTAssertEqual(battle.snapshot.reaperPose?.sector, .neon)
        advance(battle) { snap in
            snap.hud.bossCue?.title == CampaignBossFollowUp.scythes.title &&
                snap.projectiles.filter { $0.hostileVisual == .reaperScythe }.count == 2
        }
        let thrown = battle.snapshot
        let launch = thrown.hud.elapsed
        XCTAssertFalse(thrown.hud.bossVulnerable)
        let pose = try XCTUnwrap(thrown.reaperPose)
        let blades = thrown.projectiles.compactMap(\.reaperScythe)
        XCTAssertEqual(pose.kind, .throwScythes)
        XCTAssertEqual(pose.awayScythes, Set(ReaperScytheSide.allCases))
        XCTAssertEqual(Set(blades.map(\.side)), pose.awayScythes)
        XCTAssertTrue(blades.allSatisfy { $0.ownerID == pose.actorID && $0.progress < 0.02 && $0.duration == 2.8 })
        battle.step(seconds: frame, movement: .zero)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .attack })

        advance(battle) { snap in
            XCTAssertFalse(snap.hud.bossVulnerable && snap.projectiles.contains { $0.hostileVisual == .reaperScythe })
            return snap.hud.bossCue?.title == "Косы вернулись"
        }
        let recovery = battle.snapshot
        XCTAssertEqual(recovery.hud.elapsed - launch, 2.8, accuracy: frame + 1e-8)
        XCTAssertTrue(recovery.hud.bossVulnerable)
        XCTAssertEqual(recovery.hud.bossCue?.hint, "Атакуйте · +30% урона")
        XCTAssertFalse(recovery.projectiles.contains { $0.hostileVisual == .reaperScythe })
        XCTAssertEqual(recovery.reaperPose?.kind, .signatureRecovery)
        XCTAssertTrue(recovery.reaperPose?.awayScythes.isEmpty == true)

        battle.step(seconds: 0.92, movement: .zero)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
    }

    func testReaperKeepsOneScytheHeldWhenTheProjectileLimitRejectsTheOtherThrow() throws {
        let battle = encounter(.reaper)
        battle.armoryLoadout = RobotLoadout()
        advance(battle) { $0.reaperPose?.kind == .signatureRecovery }
        let prior = battle.snapshot
        let actorID = try XCTUnwrap(prior.reaperPose?.actorID)
        for _ in prior.projectiles.count..<239 {
            XCTAssertTrue(battle.addShot(side: .hostile, from: BattlePoint(x: -850, y: -850), direction: .zero,
                                         speed: 0, damage: 0, life: 10, radius: 1))
        }

        advance(battle) { $0.reaperPose?.scythesAway == true }
        let launch = battle.snapshot
        XCTAssertEqual(launch.projectiles.compactMap(\.reaperScythe).map(\.ownerID), [actorID])
        XCTAssertEqual(launch.reaperPose?.awayScythes, Set([.negativeX]))
        XCTAssertEqual(launch.projectiles.compactMap(\.reaperScythe).map(\.side), [.negativeX])
        advance(battle) { $0.projectiles.allSatisfy { $0.reaperScythe == nil } }
        XCTAssertTrue(battle.snapshot.reaperPose?.awayScythes.isEmpty == true)
    }

    func testConductorMovesThroughItsLungeAndLeavesAcidBeforeReaiming() throws {
        let battle = encounter(.serpent, fraction: 0.30)
        advance(battle) { snap in
            snap.hud.bossCue?.title == CampaignBossFollowUp.lunge.title && snap.hud.bossCue?.stage == .active
        }
        XCTAssertEqual(battle.snapshot.bossPose?.serpentUsesLunge, true)
        XCTAssertNil(battle.snapshot.bossPose?.variant)
        let launch = try XCTUnwrap(battle.units.first { $0.boss == .serpent }).position
        for _ in 0..<18 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        let moved = try XCTUnwrap(battle.units.first { $0.boss == .serpent }).position
        XCTAssertGreaterThan((moved - launch).length, 65)
        XCTAssertGreaterThanOrEqual(battle.snapshot.telegraphs.filter { $0.kind == .acid && $0.isActive }.count, 4)

        battle.position = BattlePoint(x: -40, y: 80)
        advance(battle) { snap in
            snap.hud.bossCue?.title == CampaignBossFollowUp.lunge.title
                && snap.hud.bossCue?.beat == 2 && snap.hud.bossCue?.stage == .wind
        }
        let mark = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .attack })
        guard case let .lane(start, end, _) = mark.shape else { return XCTFail("Expected the second lunge lane") }
        let from = BattlePoint(x: start.x, y: start.y)
        let to = BattlePoint(x: end.x, y: end.y)
        XCTAssertGreaterThan((to - from).normalized().dot((battle.position - from).normalized()), 0.8)
    }

    func testArachnaLiftsDuringItsLeapAndRefreshesTheFollowingLandingCircle() throws {
        let battle = encounter(.arachna, fraction: 0.30)
        advance(battle) { snap in
            snap.hud.bossCue?.title == CampaignBossFollowUp.leap.title && (snap.bossPose?.lift ?? 0) > 40
        }
        XCTAssertEqual(battle.snapshot.bossPose?.arachnaAction, .leap)
        XCTAssertNil(battle.snapshot.bossPose?.variant)
        XCTAssertGreaterThan(try XCTUnwrap(battle.snapshot.bossPose?.lift), 40)
        battle.position = BattlePoint(x: 0, y: 90)
        advance(battle) { snap in
            snap.hud.bossCue?.title == CampaignBossFollowUp.leap.title
                && snap.hud.bossCue?.beat == 2 && snap.hud.bossCue?.stage == .wind
        }
        XCTAssertEqual(battle.snapshot.bossPose?.arachnaAction, .leap)
        let mark = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .attack })
        guard case let .circle(center, radius) = mark.shape else { return XCTFail("Expected the second landing circle") }
        XCTAssertEqual(center, Vector2(x: 0, y: 90))
        XCTAssertEqual(radius, 91)
    }

    func testArachnaFinishesThrowingBeforeTheWarnedWebsLand() {
        let battle = encounter(.arachna)
        let throwTitle = CampaignBossFollowUp.webGlobs.title
        advance(battle) { $0.hud.bossCue?.title == throwTitle }
        let launch = battle.snapshot.webGlobFlights
        XCTAssertEqual(launch.count, 3)
        XCTAssertEqual(Set(launch.map(\.id)).count, 3)
        XCTAssertTrue(launch.allSatisfy { $0.position == Vector2(x: -160, y: 0) && $0.altitude == 0 })
        for _ in 0..<51 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        XCTAssertNotEqual(battle.snapshot.hud.bossCue?.title, throwTitle)
        let approaching = battle.snapshot.telegraphs.filter { $0.kind == .web }
        let flights = battle.snapshot.webGlobFlights
        XCTAssertEqual(approaching.count, 3)
        XCTAssertTrue(approaching.allSatisfy { !$0.isActive })
        XCTAssertEqual(flights.map(\.id), launch.map(\.id))
        XCTAssertEqual(flights.map(\.id), approaching.map(\.id))
        XCTAssertEqual(flights.map(\.progress), approaching.map(\.progress))
        XCTAssertTrue(flights.allSatisfy { $0.altitude > 0 && $0.altitude < 10 })

        for _ in 0..<6 { battle.step(seconds: 1.0 / 60, movement: .zero) }
        let landed = battle.snapshot.telegraphs.filter { $0.kind == .web }
        XCTAssertTrue(battle.snapshot.webGlobFlights.isEmpty)
        XCTAssertEqual(landed.count, 3)
        XCTAssertTrue(landed.allSatisfy(\.isActive))
        XCTAssertEqual(landed.map(\.id), approaching.map(\.id))
        XCTAssertEqual(landed.map(\.shape), approaching.map(\.shape))
    }

    func testLaunchedWebsLandDuringSupplyFreezeAfterArachnaDies() throws {
        let battle = encounter(.arachna)
        advance(battle) { !$0.webGlobFlights.isEmpty }
        let launched = battle.snapshot.webGlobFlights
        XCTAssertEqual(launched.count, 3)
        battle.drop(.freeze, at: .zero, value: 2)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)

        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .arachna })
        battle.units[boss].health = 0
        battle.reapDestroyedUnits()
        XCTAssertNil(battle.snapshot.hud.boss)
        XCTAssertEqual(battle.snapshot.webGlobFlights.map(\.id), launched.map(\.id))

        battle.step(seconds: 0.45, movement: .zero)
        XCTAssertEqual(battle.snapshot.webGlobFlights.count, 3)
        XCTAssertTrue(battle.snapshot.webGlobFlights.allSatisfy { $0.altitude > 45 })
        battle.step(seconds: 0.45, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertTrue(battle.snapshot.webGlobFlights.isEmpty)
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .web && $0.isActive }.map(\.id), launched.map(\.id))
    }

    private func encounter(_ boss: BossID, fraction: Double = 1) -> Battle {
        let battle = Battle(map: .neon, seed: 33, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let spec = MapID.neon.bossDefinition(boss)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 10_000, speed: 0,
                                      radius: spec.radius, damage: spec.contactDamage, position: BattlePoint(x: -160, y: 0),
                                      health: 10_000 * fraction, shotCooldown: 0)]
        battle.maxHealth = 10_000
        battle.health = battle.maxHealth
        return battle
    }

    private func advance(_ battle: Battle, until condition: (BattleSnapshot) -> Bool) {
        for _ in 0..<1_800 {
            if condition(battle.snapshot) { return }
            battle.step(seconds: 1.0 / 60, movement: .zero)
        }
        XCTFail("Neon boss did not reach the expected follow-up beat")
    }

    private func plan(_ move: CampaignBossFollowUp, phase: Int, elapsed: Double = 0) -> RustBossCombat.Plan {
        CampaignBossFollowUps.plan(move, from: .zero, toward: BattlePoint(x: 160, y: 0),
                              velocity: BattlePoint(x: 0, y: 50), phase: phase, turn: 1,
                              elapsed: elapsed, random: { 0.5 })
    }
}
