@testable import IskraCore
import XCTest

final class CryoBaselineCombatTests: XCTestCase {
    func testEveryCryobaseBossInterleavesItsBaselineAttackInBattle() {
        let encounters: [(BossID, CryoBaselineMove)] = [
            (.serpent, .serpentLunge), (.hammer, .hammerCharge), (.warden, .wardenVolley),
            (.sluice, .sluiceFlow), (.arachna, .arachnaSpit),
        ]
        for (id, move) in encounters {
            let spec = MapID.cryo.bossDefinition(id)
            let battle = Battle(map: .cryo, seed: 39, configuration: BattleConfiguration(waveIntervalScale: 1_000))
            battle.maxHealth = 100_000
            battle.health = battle.maxHealth
            battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: id, maxHealth: 100_000, speed: 0,
                                          radius: spec.radius, damage: spec.contactDamage, position: BattlePoint(x: -160, y: 0),
                                          health: 30_000, shotCooldown: 0)]
            var sawSignature = false
            var sawBaseline = false
            for _ in 0..<1_200 {
                battle.step(seconds: 1.0 / 60, movement: .zero)
                let cue = battle.snapshot.hud.bossCue
                if cue?.title == spec.tactic { sawSignature = true }
                if cue?.title == move.title { sawBaseline = true; break }
            }
            XCTAssertTrue(sawSignature, id.rawValue)
            XCTAssertTrue(sawBaseline, id.rawValue)
        }
    }

    func testSignatureAndBaselineClocksInterleaveWithoutDoubleCounting() {
        var cycle = CryoBaselineCycle(boss: .hammer, phase: 1)
        XCTAssertNil(cycle.advance(0.75, phase: 1, active: nil, distance: 180, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.advance(0.25, phase: 1, active: nil, distance: 180, enraged: false, startAllowed: true), .signature)
        XCTAssertNil(cycle.advance(4, phase: 1, active: .signature, distance: 180, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.signatureRemaining, 13.4)
        XCTAssertEqual(cycle.baselineRemaining, 1.75)
        XCTAssertEqual(cycle.advance(1.75, phase: 1, active: nil, distance: 180, enraged: false, startAllowed: true),
                       .move(.hammerCharge, turn: 1))
        XCTAssertNil(cycle.advance(0.96, phase: 1, active: .baseline, distance: 180, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.baselineRemaining, 2.64, accuracy: 1e-8)
        XCTAssertNil(cycle.advance(0.62, phase: 1, active: .baselinePaused, distance: 180, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.baselineRemaining, 2.64, accuracy: 1e-8)
        XCTAssertEqual(cycle.advance(2.64, phase: 1, active: nil, distance: 180, enraged: false, startAllowed: true),
                       .move(.hammerBays, turn: 2))
        XCTAssertEqual(cycle.advance(1.4, phase: 2, active: nil, distance: 180, enraged: false, startAllowed: true),
                       .move(.hammerFissures, turn: 3))

        var serpent = CryoBaselineCycle(boss: .serpent, phase: 1)
        XCTAssertNil(serpent.advance(6, phase: 1, active: nil, distance: 400, enraged: false, startAllowed: true))
        XCTAssertEqual(serpent.advance(0, phase: 1, active: nil, distance: 340, enraged: false, startAllowed: true),
                       .move(.serpentLunge, turn: 1))
        XCTAssertEqual(serpent.advance(0, phase: 1, active: nil, distance: 319, enraged: false, startAllowed: true), .signature)
    }

    func testWardenEmitsFromScaledTurretPortAndHammerUsesColdSupport() throws {
        let axis = BattlePoint(x: 1, y: 0)
        let target = BattlePoint(x: 200, y: 0)
        for phase in 1...3 {
            let plan = CryoBaselineCombat.wardenPlan(from: .zero, toward: target, phase: phase, turn: 1, bossRadius: 36)
            XCTAssertEqual(plan.program.beats.count, phase)
            XCTAssertEqual(plan.warning, [0.98, 0.89, 0.80][phase - 1])
            XCTAssertEqual(plan.program.impactDuration, 0.22)
            XCTAssertEqual(plan.openingDamage, 1.30)
            XCTAssertEqual(plan.recovery, 1.35)
            for beat in plan.program.beats {
                guard case .lane(let start, let end, let width) = beat[0].shape else { return XCTFail("Expected discharge lane") }
                XCTAssertEqual(start.length, 36.4, accuracy: 1e-8)
                XCTAssertEqual((end - start).length, 360, accuracy: 1e-8)
                XCTAssertEqual(width, 48)
            }
        }
        XCTAssertNil(CryoBaselineCombat.hammerBaySupport(phase: 1))
        XCTAssertEqual(CryoBaselineCombat.hammerBaySupport(phase: 2), .charger)
        let fissure = CryoBaselineCombat.hammerFissureOrigin(from: .zero, along: axis, bossRadius: 34)
        XCTAssertEqual(fissure.x, 14.06 * 1.75, accuracy: 1e-8)
        XCTAssertEqual(fissure.y, -21 * 1.75 - 42, accuracy: 1e-8)
    }

    func testSerpentRetargetsTheSecondLungeAndLeavesSourceAcidPatches() throws {
        let target = BattlePoint(x: 170, y: 0)
        var attack = make(.serpentLunge, phase: 3, radius: 24, target: target)
        guard case .lane(let start, let end, let width) = attack.presentation.marks[0].shape else { return XCTFail("Expected lunge lane") }
        XCTAssertEqual(start.x, 0)
        XCTAssertEqual(end.x, 330 * 1.3 + 24, accuracy: 1e-8)
        XCTAssertEqual(width, 48)
        _ = step(&attack, 0.80, player: target)
        XCTAssertEqual(attack.presentation.stage, .active)
        let effects = step(&attack, 1.10, player: target)
        let acid = effects.compactMap { effect -> CryoBaselineResidue? in
            if case .residue(let residue) = effect { return residue }
            return nil
        }
        XCTAssertEqual(acid.count, 16)
        XCTAssertTrue(acid.allSatisfy { $0.kind == .acid && $0.duration == 3 && $0.damageScale == 0.35 })
        XCTAssertEqual(attack.position.x, 24 + 300 * 1.3 * 1.1, accuracy: 1e-8)
        XCTAssertEqual(attack.presentation.beat, 2)
        XCTAssertEqual(attack.presentation.stage, .wind)
        guard case .lane(let secondStart, let secondEnd, _) = attack.presentation.marks[0].shape else {
            return XCTFail("Expected second lunge lane")
        }
        XCTAssertLessThan(secondEnd.x, secondStart.x)
        _ = step(&attack, 0.55, player: target)
        XCTAssertEqual(attack.presentation.stage, .active)
        _ = step(&attack, 1.1, player: target)
        XCTAssertTrue(attack.isVulnerable)
        XCTAssertEqual(attack.recoveryDamage, 1.3)
        _ = step(&attack, 1.1, player: target)
        XCTAssertTrue(attack.isComplete)
    }

    func testSluicePulseFootprintsAndPhaseThreeRepeat() {
        let target = BattlePoint(x: 200, y: 0)
        var attack = make(.sluiceFlow, phase: 3, radius: 38, target: target)
        let first = attack.presentation.marks.map(\.shape)
        guard case .lane(let start, let end, let width) = first[0],
              case .lane(let other, _, _) = first[1] else { return XCTFail("Expected twin bands") }
        XCTAssertEqual((end - start).length, 300, accuracy: 1e-8)
        XCTAssertEqual(width, 42.4, accuracy: 1e-8)
        XCTAssertEqual((start - other).length - width, 36, accuracy: 1e-8)
        XCTAssertEqual(attack.sluicePressure, 0)
        XCTAssertEqual(attack.sluiceFlowPulse, 0)
        let middle = (start + other) * 0.5 + (end - start) * 0.5
        XCTAssertTrue(first.allSatisfy { !$0.contains(middle) })
        let player = (start + end) * 0.5
        for (index, advance) in [0.95, 0.52, 0.52].enumerated() {
            let hit = step(&attack, advance, player: player)
            guard case .hit(let factor, let push) = hit.first else { return XCTFail("Expected a flow pulse") }
            XCTAssertEqual(hit.count, 1)
            XCTAssertEqual(factor, 0.72)
            XCTAssertEqual(push.length, 18, accuracy: 1e-8)
            XCTAssertEqual(attack.sluicePressure, index == 0 ? 23.0 / 27.0 : 1, accuracy: 1e-8)
            XCTAssertGreaterThan(attack.sluiceFlowPulse ?? 0, 0.999)
        }
        XCTAssertTrue(step(&attack, 0.22, player: player).isEmpty)
        XCTAssertEqual(attack.presentation.beat, 2)
        XCTAssertEqual(attack.presentation.stage, .wind)
        XCTAssertEqual(attack.heading, 0.4, accuracy: 1e-8)
        XCTAssertEqual(attack.sluicePressure, 0)
        XCTAssertEqual(attack.sluiceFlowPulse, 0)
        _ = step(&attack, 0.95, player: middle)
        _ = step(&attack, 1.26, player: middle)
        XCTAssertTrue(attack.isVulnerable)
        XCTAssertEqual(attack.sluicePressure, 0)
        XCTAssertNil(attack.sluiceFlowPulse)
        _ = step(&attack, 1.55, player: middle)
        XCTAssertTrue(attack.isComplete)
    }

    func testMatriarchSpitAndEggsSurviveTheirOwnersInitialPause() {
        var spit = make(.arachnaSpit, phase: 3, radius: 40)
        let startup = step(&spit, 0.01, player: .zero)
        XCTAssertEqual(startup.count, 5)
        var deposits = CryoBaselineResidues()
        for (index, effect) in startup.enumerated() {
            guard case .residue(let residue) = effect else { return XCTFail("Expected a web spit landing") }
            XCTAssertEqual(residue.delay, 0.9)
            XCTAssertEqual(residue.duration, 7)
            deposits.add(residue, at: 0, damage: 0, id: index)
        }
        let webTarget = BattlePoint(x: 170, y: 0)
        let launch = deposits.webGlobFlights(at: 0)
        XCTAssertEqual(launch.count, 5)
        XCTAssertTrue(launch.allSatisfy { $0.position == .zero && $0.altitude == 0 })
        let midflight = deposits.webGlobFlights(at: 0.45)
        XCTAssertEqual(midflight.map(\.id), [0, 1, 2, 3, 4])
        XCTAssertTrue(midflight.allSatisfy { $0.position == Vector2(x: 85, y: 0) && $0.altitude == 50 })
        XCTAssertEqual(midflight.map(\.progress), deposits.telegraphs(at: 0.45).map(\.progress))
        XCTAssertTrue(deposits.telegraphs(at: 0.8).allSatisfy { !$0.isActive })
        XCTAssertFalse(deposits.slows(webTarget, at: 0.8))
        _ = step(&spit, 0.79, player: .zero)
        XCTAssertTrue(spit.isComplete)
        XCTAssertTrue(deposits.webGlobFlights(at: 0.9).isEmpty)
        XCTAssertEqual(deposits.telegraphs(at: 0.9).map(\.id), midflight.map(\.id))
        XCTAssertTrue(deposits.slows(webTarget, at: 0.9))
        XCTAssertFalse(deposits.slows(webTarget, at: 7.9))
        for phase in 1...2 {
            var eggs = make(.arachnaEggs, phase: phase, radius: 40)
            let effect = step(&eggs, 0.01, player: .zero)
            XCTAssertEqual(effect.count, phase == 1 ? 4 : 6)
            for spot in effect {
                guard case .egg(let center, let delay) = spot else { return XCTFail("Expected an egg") }
                XCTAssertEqual(center.length, 84, accuracy: 1e-8)
                XCTAssertEqual(delay, phase == 1 ? 2.4 : 1.6)
            }
        }
    }

    func testColdTrailIsConsumedOnContactAndCarriesChill() {
        let trail = CryoBaselineResidue(shape: .circle(center: .zero, radius: 12), kind: .cryoField, delay: 0,
                                        duration: 1.7, damageScale: 0.35, chill: 0.7)
        var deposits = CryoBaselineResidues()
        deposits.add(trail, at: 5, damage: 6.3, id: 8)
        XCTAssertTrue(deposits.advance(to: 5.1, player: BattlePoint(x: 30, y: 0), playerRadius: 14).isEmpty)
        XCTAssertTrue(deposits.advance(to: 5.15, player: .zero, playerRadius: 14, avoidsGroundTrails: true).isEmpty)
        XCTAssertEqual(deposits.telegraphs(at: 5.15).count, 1)
        let contacts = deposits.advance(to: 5.2, player: BattlePoint(x: 10, y: 0), playerRadius: 14)
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts.first?.damage, 6.3)
        XCTAssertEqual(contacts.first?.chill, 0.7)
        XCTAssertTrue(deposits.advance(to: 5.3, player: .zero, playerRadius: 14).isEmpty)
    }

    func testMatriarchThirdPhaseLeapsRetargetAndExposeOnlyAfterThirdLanding() {
        var attack = make(.arachnaLeap, phase: 3, radius: 40, targetVelocity: BattlePoint(x: 100, y: 0))
        guard case .circle(let first, let radius) = attack.presentation.marks[0].shape else { return XCTFail("Expected first leap circle") }
        XCTAssertEqual(first, BattlePoint(x: 210, y: 0))
        XCTAssertEqual(radius, 91)
        _ = step(&attack, 0.55, player: first)
        _ = step(&attack, 0.35, player: first)
        XCTAssertEqual(attack.lift, 95, accuracy: 1e-8)
        let reroute = BattlePoint(x: -100, y: 100)
        let landing = attack.advance(0.35, player: reroute, playerVelocity: BattlePoint(x: 0, y: 100), bossAge: 0)
        XCTAssertEqual(landing.count, 1)
        XCTAssertFalse(attack.isVulnerable)
        XCTAssertEqual(attack.presentation.beat, 2)
        guard case .circle(let second, _) = attack.presentation.marks[0].shape else { return XCTFail("Expected second leap circle") }
        XCTAssertEqual(second, BattlePoint(x: -100, y: 140))
        _ = step(&attack, 0.42, player: second)
        let next = step(&attack, 0.70, player: second)
        XCTAssertEqual(next.count, 2)
        XCTAssertEqual(attack.presentation.beat, 3)
        XCTAssertFalse(attack.isVulnerable)
        _ = step(&attack, 0.42, player: second)
        _ = step(&attack, 0.70, player: second)
        XCTAssertTrue(attack.isVulnerable)
        XCTAssertEqual(attack.recoveryDamage, 1.35)
        _ = step(&attack, 1.25, player: second)
        XCTAssertTrue(attack.isComplete)
    }

    private func make(_ move: CryoBaselineMove, phase: Int, radius: Double,
                      target: BattlePoint = BattlePoint(x: 170, y: 0), targetVelocity: BattlePoint = .zero) -> CryoBaselineAttack {
        CryoBaselineAttack(move: move, phase: phase, turn: 1, source: .zero, target: target, targetVelocity: targetVelocity,
                           enraged: false, bossRadius: radius, random: { 0.5 })
    }

    private func step(_ attack: inout CryoBaselineAttack, _ dt: Double, player: BattlePoint) -> [CryoBaselineEffect] {
        attack.advance(dt, player: player, playerVelocity: .zero, bossAge: 0)
    }
}
