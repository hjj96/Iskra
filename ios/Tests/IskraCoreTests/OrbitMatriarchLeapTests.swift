import XCTest
@testable import IskraCore

final class OrbitMatriarchLeapTests: XCTestCase {
    private let frame = 1.0 / 60

    func testMatriarchMarksTheLandingThroughFlightAndResumesFromFreeze() throws {
        try verifyMarkedFlight(on: .orbit, variant: .matriarchLeap)
    }

    func testColonySpiderMarksTheLandingThroughFlightAndResumesFromFreeze() throws {
        try verifyMarkedFlight(on: .hive, variant: .colonySpiderLeap)
    }

    private func verifyMarkedFlight(on map: MapID, variant: BossPoseVariant) throws {
        let battle = encounter(on: map, healthFraction: 1)
        let brace = advance(battle) { $0.bossPose?.variant == variant }
        XCTAssertEqual(brace.bossPose?.stage, .wind)
        XCTAssertTrue(brace.hud.bossCue?.usesMatriarchLeapSound == true)
        let marker = try landingMarker(in: brace)
        let origin = try boss(in: brace).position
        let aim = atan2(marker.center.y - origin.y, marker.center.x - origin.x)
        XCTAssertEqual(try boss(in: brace).heading, aim, accuracy: 1e-8)
        XCTAssertEqual(marker.radius, 84)

        // Wait beyond the landing circle on the side opposite the earlier brood.
        battle.position = BattlePoint(x: marker.center.x + 120, y: marker.center.y)
        let liftOff = advance(battle, frames: 40) { snapshot in
            snapshot.visualEvents.contains { $0.kind == .matriarchTakeoff }
        }
        let launch = try XCTUnwrap(liftOff.visualEvents.first { $0.kind == .matriarchTakeoff })
        XCTAssertEqual(launch.position, origin)
        XCTAssertEqual(launch.heading, aim, accuracy: 1e-8)
        let crouchElapsed = marker.progress * 1.25
        XCTAssertEqual(liftOff.hud.elapsed - brace.hud.elapsed + crouchElapsed, 0.55, accuracy: 1e-8)
        XCTAssertEqual(liftOff.bossPose?.stage, .active)

        for _ in 0..<21 { step(battle) }
        let apex = battle.snapshot
        let peak = 95 * 1.3 * cos(0.42)
        XCTAssertEqual(try XCTUnwrap(apex.bossPose?.lift), peak, accuracy: 1e-8)
        let body = try boss(in: apex)
        XCTAssertEqual(body.position.x, (origin.x + marker.center.x) / 2, accuracy: 1e-8)
        XCTAssertEqual(body.position.y, (origin.y + marker.center.y) / 2, accuracy: 1e-8)
        let held = try landingMarker(in: apex)
        XCTAssertEqual(held.id, marker.id)
        XCTAssertEqual(held.center, marker.center)
        XCTAssertFalse(held.isActive)
        XCTAssertEqual(held.progress, 0.90 / 1.25, accuracy: 1e-8)

        let actor = try XCTUnwrap(battle.units.firstIndex { $0.boss == .arachna })
        battle.units[actor].freezeUntil = apex.hud.elapsed + 0.5
        for _ in 0..<20 { step(battle) }
        XCTAssertEqual(try boss(in: battle.snapshot).position, body.position)
        XCTAssertEqual(battle.snapshot.bossPose, apex.bossPose)
        XCTAssertEqual(try landingMarker(in: battle.snapshot).progress, held.progress)
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .matriarchLand })

        battle.units[actor].freezeUntil = 0
        battle.position = BattlePoint(x: marker.center.x + 88, y: marker.center.y)
        XCTAssertEqual(battle.immunity, 0)
        let resumed = battle.snapshot
        let landed = advance(battle, frames: 25) { snapshot in
            snapshot.visualEvents.contains { $0.kind == .matriarchLand }
        }
        let impact = try XCTUnwrap(landed.visualEvents.first { $0.kind == .matriarchLand })
        XCTAssertEqual(landed.hud.elapsed - resumed.hud.elapsed, 0.35, accuracy: 1e-8)
        XCTAssertEqual(impact.position, marker.center)
        XCTAssertEqual(try boss(in: landed).position, marker.center)
        XCTAssertFalse(landed.telegraphs.contains { $0.id == marker.id })
        XCTAssertEqual(landed.hud.health, resumed.hud.health - 14, accuracy: 1e-8)
        XCTAssertEqual(landed.bossPose?.stage, .recover)
        XCTAssertTrue(landed.hud.bossCue?.usesMatriarchLeapSound == true)
        XCTAssertFalse(landed.projectiles.contains { $0.hostileVisual == .matriarchShell })
    }

    func testThirdPhaseReaimsEveryLeapAndReleasesTenShellsAtEachTouchdown() throws {
        try verifyThirdPhaseLeaps(on: .orbit, variant: .matriarchLeap)
    }

    func testColonySpiderThirdPhaseReaimsEveryLeapAndReleasesTenShellsAtEachTouchdown() throws {
        try verifyThirdPhaseLeaps(on: .hive, variant: .colonySpiderLeap)
    }

    func testColonySpiderSecondPhaseFiresTenShellsFromOneTouchdown() throws {
        let battle = encounter(on: .hive, healthFraction: 0.50)
        let airborne = advance(battle) { $0.bossPose?.variant == .colonySpiderLeap && $0.bossPose?.stage == .active }
        let marker = try landingMarker(in: airborne)
        battle.position = BattlePoint(x: marker.center.x - 160, y: marker.center.y)
        let landed = advance(battle, frames: 50) { state in
            state.visualEvents.contains { $0.kind == .matriarchLand }
        }
        let impact = try XCTUnwrap(landed.visualEvents.first { $0.kind == .matriarchLand })
        XCTAssertEqual(impact.position, marker.center)
        XCTAssertEqual(landed.projectiles.filter { $0.hostileVisual == .matriarchShell }.count, 10)
        XCTAssertEqual(landed.bossPose?.stage, .recover)
    }

    private func verifyThirdPhaseLeaps(on map: MapID, variant: BossPoseVariant) throws {
        let battle = encounter(on: map, healthFraction: 0.30)
        var snapshot = advance(battle) { $0.bossPose?.variant == variant }
        var previousImpactID = -1
        var previousCircleID = -1
        for beat in 1...3 {
            let brace = snapshot
            let marker = try landingMarker(in: brace)
            XCTAssertEqual(brace.hud.bossCue?.beat, beat)
            XCTAssertNotEqual(marker.id, previousCircleID)
            XCTAssertEqual(marker.radius, 84)
            let origin = try boss(in: brace).position
            let aimed = atan2(marker.center.y - origin.y, marker.center.x - origin.x)
            XCTAssertEqual(try boss(in: brace).heading, aimed, accuracy: 1e-8)

            let newPosition = BattlePoint(x: marker.center.x - 145, y: marker.center.y + 110)
            battle.position = newPosition
            let airborne = advance(battle, frames: 40) { $0.bossPose?.stage == .active }
            let crouchDuration = beat == 1 ? 0.55 : 0.42
            let crouchElapsed = marker.progress * (crouchDuration + 0.70)
            let lead = airborne.hud.elapsed - brace.hud.elapsed + crouchElapsed
            XCTAssertGreaterThanOrEqual(lead + 1e-8, crouchDuration)
            XCTAssertLessThan(lead, crouchDuration + frame + 1e-8)
            XCTAssertEqual(try landingMarker(in: airborne).id, marker.id)
            let existing = Set(airborne.projectiles.map(\.id))
            let floor = previousImpactID
            snapshot = advance(battle, frames: 50) { state in
                state.visualEvents.contains { $0.kind == .matriarchLand && $0.id > floor }
            }
            let impact = try XCTUnwrap(snapshot.visualEvents.first { $0.kind == .matriarchLand && $0.id > floor })
            let shells = snapshot.projectiles.filter { $0.hostileVisual == .matriarchShell && !existing.contains($0.id) }
            XCTAssertEqual(shells.count, 10)
            XCTAssertTrue(shells.allSatisfy { $0.radius == 6 })
            for (a, b) in zip(shells, shells.dropFirst()) {
                XCTAssertEqual(cos(b.heading - a.heading), cos(2 * .pi / 10), accuracy: 1e-8)
            }
            XCTAssertEqual(impact.position, marker.center)
            XCTAssertEqual(try boss(in: snapshot).position, marker.center)
            if beat < 3 {
                XCTAssertEqual(try landingMarker(in: snapshot).center, newPosition.vector)
            }
            previousImpactID = impact.id
            previousCircleID = marker.id
        }
        XCTAssertEqual(snapshot.bossPose?.stage, .recover)
        XCTAssertTrue(snapshot.hud.bossVulnerable)
    }

    private func encounter(on map: MapID, healthFraction: Double) -> Battle {
        let battle = Battle(map: map, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 785, y: -490)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .arachna, maxHealth: 100_000, speed: 0, radius: 40,
                                       damage: 10, position: BattlePoint(x: 585, y: -510),
                                       health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }

    private func boss(in snapshot: BattleSnapshot) throws -> EnemyState {
        try XCTUnwrap(snapshot.enemies.first { $0.boss == .arachna })
    }

    private func landingMarker(in snapshot: BattleSnapshot) throws ->
        (id: Int, center: Vector2, radius: Double, progress: Double, isActive: Bool) {
        let marker = try XCTUnwrap(snapshot.telegraphs.first { $0.kind == .attack })
        guard case .circle(let center, let radius) = marker.shape else { throw TestFailure.missingLandingCircle }
        return (marker.id, center, radius, marker.progress, marker.isActive)
    }

    private enum TestFailure: Error { case missingLandingCircle }

    private func step(_ battle: Battle) {
        battle.step(seconds: frame, movement: .zero)
    }

    private func advance(_ battle: Battle, frames: Int = 1_500, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            step(battle)
        }
        return battle.snapshot
    }
}
