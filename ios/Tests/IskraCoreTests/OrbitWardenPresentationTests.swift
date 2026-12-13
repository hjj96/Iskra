import XCTest
@testable import IskraCore

final class OrbitWardenPresentationTests: XCTestCase {
    private let frame = 1.0 / 60

    func testFanLocksTheTracksAndFiresEachBeamFromItsScaledPort() throws {
        let battle = encounter(healthFraction: 0.30)
        let signature = advance(battle) { $0.hud.bossCue?.stage == .wind }
        XCTAssertNil(signature.orbitWardenPulse)
        XCTAssertNil(signature.orbitWardenBeam)
        XCTAssertFalse(signature.hud.bossCue?.usesWardenPulseSound == true)
        XCTAssertFalse(signature.visualEvents.contains { $0.kind == .wardenPulseCharge })

        var warning = advance(battle) { $0.orbitWardenPulse?.stage == .wind }
        let setup = try XCTUnwrap(warning.orbitWardenPulse)
        let bodyAtStart = try wardenPosition(in: warning)
        let aimAtStart = (battle.position - bodyAtStart).direction
        var previousFireID = -1
        for beat in 1...3 {
            let pose = try XCTUnwrap(warning.orbitWardenPulse)
            XCTAssertEqual(pose.chassisHeading, setup.chassisHeading)
            XCTAssertEqual(pose.turretHeading, aimAtStart + Double(2 - beat) * 0.48, accuracy: 1e-8)
            XCTAssertEqual(pose.lensCharge, pose.progress)
            XCTAssertEqual(pose.opening, 0)
            XCTAssertEqual(warning.hud.bossCue?.beat, beat)
            XCTAssertTrue(warning.hud.bossCue?.usesWardenPulseSound == true)
            let marked = try markedLane(in: warning)
            let origin = marked.origin
            let vector = marked.end - origin
            XCTAssertEqual(vector.length, 360, accuracy: 1e-8)
            XCTAssertEqual(marked.width, 48)
            XCTAssertEqual((origin - (try wardenPosition(in: warning))).length, 36.4, accuracy: 1e-8)
            XCTAssertEqual(pose.portGround, origin.vector)
            XCTAssertEqual(pose.portHeight, 33.6, accuracy: 1e-8)
            let charge = try pulseEvent(.wardenPulseCharge, after: previousFireID, in: warning)
            XCTAssertEqual(charge.position, origin.vector)
            XCTAssertEqual(charge.heading, pose.turretHeading, accuracy: 1e-8)

            let direction = vector.normalized()
            switch beat {
            case 1:
                // The old one-unit offset is inside the Warden's solid hull.
                // Check the precise port cutoff, then stand behind the chassis.
                let lane = AttackShape.lane(start: origin, end: marked.end, width: marked.width)
                XCTAssertFalse(lane.contains(origin - direction))
                XCTAssertTrue(lane.contains(origin + direction))
                battle.position = bodyAtStart - direction * 60
            case 2: battle.position = origin + direction * 80
            default: battle.position = origin + direction * 80 + direction.perpendicular * 25
            }
            battle.immunity = 0
            let health = battle.health
            let active = advance(battle, frames: 60) { $0.orbitWardenPulse?.stage == .active }
            let fire = try pulseEvent(.wardenPulseFire, after: charge.id, in: active)
            XCTAssertEqual(fire.position, charge.position)
            XCTAssertEqual(fire.heading, charge.heading)
            XCTAssertEqual(fire.time - charge.time, 0.80, accuracy: frame + 1e-8)
            XCTAssertEqual(battle.health, health - (beat == 2 ? 12 : 0), accuracy: 1e-8)
            XCTAssertEqual(active.orbitWardenPulse?.lensCharge, 1)
            XCTAssertEqual(active.orbitWardenPulse?.chassisHeading, setup.chassisHeading)
            XCTAssertFalse(active.telegraphs.contains { $0.id == marked.id })
            let beam = try XCTUnwrap(active.orbitWardenBeam)
            XCTAssertEqual(beam.id, marked.id)
            XCTAssertEqual(beam.actorID, pose.actorID)
            XCTAssertEqual(beam.origin, marked.origin.vector)
            XCTAssertEqual(beam.end, marked.end.vector)
            XCTAssertEqual(beam.portHeight, pose.portHeight)
            XCTAssertEqual(beam.heading, pose.turretHeading)
            XCTAssertEqual(beam.width, 17.76, accuracy: 1e-8)
            XCTAssertEqual(beam.progress, 0)
            previousFireID = fire.id
            warning = advance(battle, frames: 20) {
                beat < 3 ? $0.hud.bossCue?.beat == beat + 1 : $0.orbitWardenPulse?.stage == .recover
            }
            XCTAssertEqual(warning.visualTime - fire.time, 0.22, accuracy: frame + 1e-8)
        }

        let opening = advance(battle, frames: 35) { $0.orbitWardenPulse?.opening == 1 }
        XCTAssertEqual(opening.orbitWardenPulse?.stage, .recover)
        XCTAssertEqual(opening.orbitWardenPulse?.lensCharge, 0)
        XCTAssertEqual(opening.orbitWardenPulse?.opening, 1)
        XCTAssertEqual(opening.orbitWardenPulse?.chassisHeading, setup.chassisHeading)
        XCTAssertTrue(opening.hud.bossVulnerable)
        XCTAssertEqual(opening.hud.bossCue?.hint, "Атакуйте · +30% урона")
    }

    func testFreezePausesChargeAndImpactWithoutProlongingTheVisibleBeam() throws {
        let battle = encounter(healthFraction: 1)
        let warning = advance(battle) { $0.orbitWardenPulse?.stage == .wind }
        let charge = try pulseEvent(.wardenPulseCharge, after: -1, in: warning)
        let lane = try markedLane(in: warning)
        freeze(battle, duration: 0.42)
        battle.step(seconds: 0.25, movement: .zero)
        XCTAssertEqual(battle.snapshot.orbitWardenPulse, warning.orbitWardenPulse)
        XCTAssertEqual(try markedLane(in: battle.snapshot).id, lane.id)
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .wardenPulseFire })
        XCTAssertNil(battle.snapshot.orbitWardenBeam)

        battle.position = lane.origin - (lane.end - lane.origin).normalized()
        let release = advance(battle, frames: 80) { $0.orbitWardenBeam != nil }
        let fire = try pulseEvent(.wardenPulseFire, after: charge.id, in: release)
        XCTAssertEqual(fire.position, charge.position)
        XCTAssertEqual(fire.heading, charge.heading)
        XCTAssertGreaterThan(fire.time - charge.time, 1.32)
        freeze(battle, duration: 0.44)
        battle.step(seconds: 0.12, movement: .zero)
        XCTAssertEqual(battle.snapshot.orbitWardenPulse, release.orbitWardenPulse)
        XCTAssertEqual(try XCTUnwrap(battle.snapshot.orbitWardenBeam).progress, 0.12 / 0.22, accuracy: 1e-8)
        battle.step(seconds: 0.13, movement: .zero)
        XCTAssertNil(battle.snapshot.orbitWardenBeam)
        XCTAssertEqual(battle.snapshot.orbitWardenPulse?.stage, .active)
        XCTAssertEqual(battle.snapshot.orbitWardenPulse?.lensCharge, 1)
        let recovery = advance(battle, frames: 40) { $0.orbitWardenPulse?.stage == .recover }
        XCTAssertEqual(recovery.orbitWardenPulse?.stage, .recover)
        XCTAssertFalse(recovery.visualEvents.contains { $0.kind == .wardenPulseFire })
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 695, y: -490)
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .warden, maxHealth: 100_000, speed: 0, radius: 36,
                                       damage: 10, position: BattlePoint(x: 575, y: -510),
                                       health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }

    private func wardenPosition(in snapshot: BattleSnapshot) throws -> BattlePoint {
        let warden = try XCTUnwrap(snapshot.enemies.first { $0.boss == .warden })
        return BattlePoint(x: warden.position.x, y: warden.position.y)
    }

    private func pulseEvent(_ kind: BattleVisualEventKind, after id: Int, in snapshot: BattleSnapshot) throws -> BattleVisualEvent {
        try XCTUnwrap(snapshot.visualEvents.first { $0.kind == kind && $0.id > id })
    }

    private func markedLane(in snapshot: BattleSnapshot) throws -> (id: Int, origin: BattlePoint, end: BattlePoint, width: Double) {
        let mark = try XCTUnwrap(snapshot.telegraphs.first { $0.kind == .attack })
        guard case .lane(let origin, let end, let width) = mark.shape else { throw TestFailure.missingLane }
        return (mark.id, BattlePoint(x: origin.x, y: origin.y), BattlePoint(x: end.x, y: end.y), width)
    }

    private enum TestFailure: Error { case missingLane }

    private func freeze(_ battle: Battle, duration: Double) {
        battle.drop(.freeze, at: battle.position, value: duration)
        battle.gatherLoot(frame)
    }

    private func advance(_ battle: Battle, frames: Int = 1_500, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
