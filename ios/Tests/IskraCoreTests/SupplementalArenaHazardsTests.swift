import XCTest
@testable import IskraCore

final class SupplementalArenaHazardsTests: XCTestCase {
    func testFoundryStartsWithAuthoredOffsetAndAlternatesTheWarnedHalf() throws {
        var hazards = SupplementalArenaHazards(sector: .foundry)
        let initial = try plate(in: hazards.snapshot)
        XCTAssertEqual(initial.center, Vector2(x: 0, y: 184))
        XCTAssertEqual(initial.radius, 74)
        XCTAssertEqual(initial.seamHeading, 0)
        XCTAssertEqual(initial.phase, .idle)
        XCTAssertEqual(initial.unsafeNormal, Vector2(x: 0, y: -1))

        let warning = hazards.advance(to: 0.6)
        XCTAssertFalse(warning.startsImpact)
        XCTAssertEqual(try plate(in: warning.snapshot).phase, .warning)
        XCTAssertEqual(try plate(in: hazards.advance(to: 1.15).snapshot).progress, 0.5, accuracy: 1e-8)

        let first = hazards.advance(to: 1.7)
        XCTAssertTrue(first.startsImpact)
        XCTAssertEqual(try plate(in: first.snapshot).phase, .active)
        XCTAssertEqual(try plate(in: first.snapshot).unsafeNormal, initial.unsafeNormal)
        XCTAssertFalse(hazards.advance(to: 2.4).startsImpact)

        let secondCycle = try plate(in: hazards.advance(to: 2.5).snapshot)
        XCTAssertEqual(secondCycle.phase, .idle)
        XCTAssertEqual(secondCycle.unsafeNormal, Vector2(x: 0, y: 1))
        XCTAssertEqual(try plate(in: hazards.advance(to: 8.1).snapshot).phase, .warning)
        let second = hazards.advance(to: 9.2)
        XCTAssertTrue(second.startsImpact)
        XCTAssertEqual(try plate(in: second.snapshot).unsafeNormal, secondCycle.unsafeNormal)
    }

    func testFoundryImpulseChecksTheCenterOnceAndUsesSourceEnemyFractions() throws {
        var hazards = SupplementalArenaHazards(sector: .foundry)
        let unsafe = Vector2(x: 0, y: 154)
        let pulse = hazards.advance(to: 1.7)
        let plate = try plate(in: pulse.snapshot)
        XCTAssertTrue(plate.marksUnsafeHalf(at: Vector2(x: 0, y: 110)))
        XCTAssertFalse(plate.marksUnsafeHalf(at: Vector2(x: 0, y: 109.9)))
        XCTAssertFalse(plate.marksUnsafeHalf(at: Vector2(x: 70, y: 184)))
        XCTAssertFalse(plate.marksUnsafeHalf(at: Vector2(x: 0, y: 185)))
        XCTAssertEqual(pulse.resolvePlayer(at: unsafe, radius: 20).damage, 12.017, accuracy: 1e-9)
        XCTAssertEqual(pulse.enemyDamage(at: unsafe, maximumHealth: 100), 68.25, accuracy: 1e-9)
        XCTAssertEqual(pulse.enemyDamage(at: unsafe, maximumHealth: 100, rank: .elite), 13, accuracy: 1e-9)
        XCTAssertEqual(pulse.enemyDamage(at: unsafe, maximumHealth: 100, rank: .lieutenant), 6.5, accuracy: 1e-9)
        XCTAssertEqual(pulse.enemyDamage(at: unsafe, maximumHealth: 100, rank: .boss), 3.25, accuracy: 1e-9)
        XCTAssertEqual(pulse.enemyDamage(at: unsafe, maximumHealth: 100, isAirborne: true), 0)

        let repeated = hazards.advance(to: 1.7)
        XCTAssertEqual(repeated.resolvePlayer(at: unsafe, radius: 20).damage, 0)
        XCTAssertEqual(hazards.advance(to: 2).enemyDamage(at: unsafe, maximumHealth: 100), 0)
    }

    func testFoundryWarningLetsThePlayerCrossTheSeamBeforeTheImpulse() {
        var hazards = SupplementalArenaHazards(sector: .foundry)
        let south = Vector2(x: 0, y: 160)
        let north = Vector2(x: 0, y: 208)
        XCTAssertEqual(hazards.advance(to: 0.9).resolvePlayer(at: south, radius: 20).damage, 0)
        XCTAssertEqual(hazards.advance(to: 1.7).resolvePlayer(at: north, radius: 20).damage, 0)
        XCTAssertEqual(hazards.advance(to: 1.9).resolvePlayer(at: south, radius: 20).damage, 0)
        XCTAssertEqual(hazards.advance(to: 9.2).resolvePlayer(at: south, radius: 20).damage, 0)
    }

    func testDockGivesTheActuatorAReversibleClockWithoutChangingTheHitWindow() throws {
        var running = SupplementalArenaHazards(sector: .dock)
        XCTAssertGreaterThan(try shutters(in:running.snapshot)[1].secondsOpen,1)
        let transition = try shutters(in:running.advance(to:3.2).snapshot)
        XCTAssertEqual(transition[0].phase,.open)
        XCTAssertEqual(transition[0].secondsOpen,0,accuracy:0.00001)
        let after = try shutters(in:running.advance(to:3.29).snapshot)
        XCTAssertEqual(after[0].secondsOpen,0.09,accuracy:0.00001)
        XCTAssertEqual(after[0].progress,0)
        XCTAssertEqual(after[1].secondsOpen,0)
        var jump = SupplementalArenaHazards(sector:.dock)
        XCTAssertEqual(try shutters(in:jump.advance(to:3.29).snapshot),after)
    }

    func testDockAlwaysHasAnOpenLaneAndSwitchesWarningBeforeClosing() throws {
        var hazards = SupplementalArenaHazards(sector: .dock)
        let initial = try shutters(in: hazards.snapshot)
        XCTAssertEqual(initial.map(\.side), [.left, .right])
        XCTAssertEqual(initial.map(\.center), [Vector2(x: -64, y: 204), Vector2(x: 64, y: 204)])
        XCTAssertEqual(initial.map(\.phase), [.warning, .open])
        XCTAssertEqual(initial.map(\.halfWidth), [52, 52])
        XCTAssertEqual(initial.map(\.halfDepth), [16, 16])
        let warning = try shutters(in: hazards.advance(to: 0.55).snapshot)
        XCTAssertEqual(warning.map(\.progress), [0.5, 0])

        let leftClose = hazards.advance(to: 1.1)
        XCTAssertTrue(leftClose.startsImpact)
        XCTAssertEqual(try shutters(in: leftClose.snapshot).map(\.phase), [.closed, .open])
        XCTAssertFalse(hazards.advance(to: 3.19).startsImpact)
        XCTAssertEqual(try shutters(in: hazards.advance(to: 3.2).snapshot).map(\.phase), [.open, .warning])
        let rightClose = hazards.advance(to: 4.3)
        XCTAssertTrue(rightClose.startsImpact)
        XCTAssertEqual(try shutters(in: rightClose.snapshot).map(\.phase), [.open, .closed])
    }

    func testDockPushesActorsOutWhileClosedAndOnlyDamagesThePlayerOnClosing() {
        var hazards = SupplementalArenaHazards(sector: .dock)
        let left = Vector2(x: -64, y: 204)
        let right = Vector2(x: 64, y: 204)
        let bypass = Vector2(x: -194, y: 204)
        let warning = hazards.advance(to: 1.0)
        XCTAssertEqual(warning.resolvePlayer(at: left, radius: 20).position, left)

        let leftClose = hazards.advance(to: 1.1)
        let crushed = leftClose.resolvePlayer(at: left, radius: 20)
        XCTAssertEqual(crushed.position, Vector2(x: -64, y: 234))
        XCTAssertEqual(crushed.damage, 13.011, accuracy: 1e-9)
        XCTAssertEqual(leftClose.resolvePlayer(at: right, radius: 20).position, right)
        XCTAssertEqual(leftClose.resolvePlayer(at: right, radius: 20).damage, 0)
        XCTAssertEqual(leftClose.resolvePlayer(at: bypass, radius: 20).position, bypass)
        XCTAssertEqual(leftClose.resolveGroundEnemy(at: left, radius: 20), Vector2(x: -64, y: 237))
        XCTAssertEqual(leftClose.enemyDamage(at: left, maximumHealth: 100), 0)

        let closed = hazards.advance(to: 1.2)
        XCTAssertEqual(closed.resolvePlayer(at: left, radius: 20).position, crushed.position)
        XCTAssertEqual(closed.resolvePlayer(at: left, radius: 20).damage, 0)
        XCTAssertEqual(closed.resolvePlayer(at: Vector2(x: -114, y: 204), radius: 20).position, Vector2(x: -130, y: 204))
        let grazing = Vector2(x: -64, y: 234)
        XCTAssertEqual(closed.resolvePlayer(at: grazing, radius: 20).position, grazing)

        let rightClose = hazards.advance(to: 4.3)
        XCTAssertEqual(rightClose.resolvePlayer(at: left, radius: 20).position, left)
        XCTAssertEqual(rightClose.resolvePlayer(at: right, radius: 20).position, Vector2(x: 64, y: 234))
        XCTAssertEqual(rightClose.resolvePlayer(at: right, radius: 20).damage, 13.043, accuracy: 1e-9)
    }

    func testClockDoesNotReplayImpactsWhilePausedOrAfterMissingThePulse() throws {
        var hazards = SupplementalArenaHazards(sector: .foundry)
        XCTAssertFalse(hazards.advance(to: 2.5).startsImpact)
        let next = hazards.advance(to: 9.2)
        XCTAssertTrue(next.startsImpact)
        for invalidTime in [9.2, 1.8, .nan, .infinity] {
            let unchanged = hazards.advance(to: invalidTime)
            XCTAssertFalse(unchanged.startsImpact)
            XCTAssertEqual(unchanged.snapshot, next.snapshot)
        }
    }

    private func plate(in snapshot: SupplementalArenaHazardSnapshot) throws -> SupplementalInductionPlateState {
        if case .inductionPlate(let state) = snapshot { return state }
        throw UnexpectedHazard.plate
    }

    private func shutters(in snapshot: SupplementalArenaHazardSnapshot) throws -> [SupplementalDockShutterState] {
        if case .dockShutters(let states) = snapshot { return states }
        throw UnexpectedHazard.shutters
    }

    private enum UnexpectedHazard: Error { case plate, shutters }
}
