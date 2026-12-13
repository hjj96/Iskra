import XCTest
@testable import IskraCore

final class OrbitReaperPresentationTests: XCTestCase {
    private let frame = 1.0 / 60

    func testHandsStayEmptyUntilHostedScythesFinishBothLoops() throws {
        let battle = encounter(healthFraction: 0.50)
        let throwFrame = advance(battle) { $0.orbitReaperPose?.scythesAway == true }
        let throwPose = try XCTUnwrap(throwFrame.orbitReaperPose)
        let release = try XCTUnwrap(throwFrame.visualEvents.first { $0.kind == .reaperSwing })
        XCTAssertEqual(throwPose.kind, .throwScythes)
        XCTAssertEqual(throwPose.actorID, try reaper(in: throwFrame).id)
        XCTAssertTrue(throwFrame.hud.bossCue?.usesReaperRoutineSound == true)
        let thrown = scythes(in: throwFrame)
        XCTAssertEqual(thrown.count, 2)
        let bladeIDs = thrown.map(\.id)

        battle.drop(.freeze, at: battle.position, value: 0.26)
        battle.gatherLoot(frame)
        for _ in 0..<12 { step(battle) }
        let fieldFreeze = battle.snapshot
        XCTAssertEqual(fieldFreeze.orbitReaperPose?.progress, throwPose.progress)
        XCTAssertTrue(fieldFreeze.orbitReaperPose?.scythesAway == true)
        XCTAssertEqual(scythes(in: fieldFreeze).map(\.id), bladeIDs)
        XCTAssertNotEqual(scythes(in: fieldFreeze).map(\.position), thrown.map(\.position))

        let secondLoop = advance(battle, frames: 110) { snapshot in
            self.scythes(in: snapshot).first.map { $0.age > 1.5 } == true
        }
        XCTAssertEqual(scythes(in: secondLoop).map(\.id), bladeIDs)
        XCTAssertTrue(secondLoop.orbitReaperPose?.scythesAway == true)
        let returned = advance(battle, frames: 100) { self.scythes(in: $0).isEmpty }
        XCTAssertEqual(returned.visualTime - release.time, 2.8, accuracy: 2 * frame)
        XCTAssertFalse(try XCTUnwrap(returned.orbitReaperPose).scythesAway)
    }

    func testWhirlUsesGameClockAndBrakingParksTheActualSpinBeforeOpeningEnds() throws {
        let battle = encounter(healthFraction: 1)
        let whirl = advance(battle) { $0.orbitReaperPose?.kind == .whirl }
        let moving = try XCTUnwrap(whirl.orbitReaperPose)
        XCTAssertEqual(moving.spin, whirl.hud.elapsed * 14, accuracy: 1e-8)
        XCTAssertEqual(moving.heading, try aim(atPlayerIn: whirl), accuracy: 1e-8)
        XCTAssertTrue(whirl.visualEvents.contains { $0.kind == .reaperSwing })
        XCTAssertTrue(whirl.hud.bossCue?.usesReaperRoutineSound == true)

        let opened = advance(battle, frames: 140) { $0.orbitReaperPose?.kind == .brake }
        let brake = try XCTUnwrap(opened.orbitReaperPose)
        let turnAtImpact = (opened.hud.elapsed * 14).truncatingRemainder(dividingBy: 2 * .pi)
        XCTAssertEqual(brake.spin, turnAtImpact, accuracy: 1e-8)
        XCTAssertTrue(opened.hud.bossVulnerable)
        let parked = advance(battle, frames: 45) { ($0.orbitReaperPose?.progress ?? 0) >= 0.39 }
        XCTAssertEqual(parked.orbitReaperPose?.kind, .brake)
        XCTAssertEqual(try XCTUnwrap(parked.orbitReaperPose?.spin), 2 * .pi, accuracy: 1e-8)
        XCTAssertTrue(parked.hud.bossVulnerable)
    }

    func testThirdPhaseOrdinaryDashPublishesItsActualGhostCollisionCenters() throws {
        let battle = encounter(healthFraction: 0.30)
        let signature = advance(battle) { $0.orbitReaperPose?.kind == .dash }
        XCTAssertTrue(signature.orbitReaperDashGhosts.isEmpty)
        XCTAssertFalse(signature.visualEvents.contains { $0.kind == .reaperDash })
        XCTAssertFalse(signature.hud.bossCue?.usesReaperRoutineSound == true)

        let wind = advance(battle) { $0.hud.bossCue?.title == "Рывок Перехватчика" && $0.orbitReaperPose?.kind == .wind }
        XCTAssertTrue(wind.orbitReaperDashGhosts.isEmpty)
        XCTAssertEqual(wind.telegraphs.filter { $0.kind == .attack }.count, 3)
        let origin = try reaper(in: wind).position
        let heading = try XCTUnwrap(wind.orbitReaperPose?.heading)
        let direction = BattlePoint(angle: heading)
        let start = BattlePoint(x: origin.x, y: origin.y)
        let intercept = start + direction * 105 + direction.perpendicular * 95
        battle.position = intercept
        battle.immunity = 0
        let priorHealth = battle.health

        let begun = advance(battle, frames: 45) { $0.orbitReaperDashGhosts.count == 2 }
        XCTAssertEqual(begun.orbitReaperPose?.kind, .dash)
        XCTAssertFalse(begun.telegraphs.contains { $0.kind == .attack })
        let sound = try XCTUnwrap(begun.visualEvents.first { $0.kind == .reaperDash })
        XCTAssertEqual(sound.position, origin)
        XCTAssertEqual(sound.heading, heading, accuracy: 1e-8)
        XCTAssertTrue(begun.hud.bossCue?.usesReaperRoutineSound == true)
        XCTAssertEqual(begun.orbitReaperDashGhosts.map(\.id), [-1, 1])
        try assertGhostGeometry(in: begun, heading: heading)

        let hit = advance(battle, frames: 18) { $0.hud.health < priorHealth }
        XCTAssertEqual(hit.hud.health, priorHealth - 10, accuracy: 1e-8)
        try assertGhostGeometry(in: hit, heading: heading)
        let contactGhost = try XCTUnwrap(hit.orbitReaperDashGhosts.last)
        XCTAssertLessThan(hypot(intercept.x - contactGhost.position.x, intercept.y - contactGhost.position.y), contactGhost.radius)
        battle.drop(.freeze, at: battle.position, value: 0.22)
        battle.gatherLoot(frame)
        for _ in 0..<10 { step(battle) }
        XCTAssertEqual(battle.snapshot.orbitReaperDashGhosts, hit.orbitReaperDashGhosts)

        let ended = advance(battle, frames: 80) { $0.orbitReaperDashGhosts.isEmpty }
        XCTAssertNotEqual(ended.orbitReaperPose?.kind, .dash)
        XCTAssertEqual(ended.hud.health, priorHealth - 10, accuracy: 1e-8)
    }

    private func assertGhostGeometry(in snapshot: BattleSnapshot, heading: Double) throws {
        let body = try reaper(in: snapshot).position
        let perpendicular = BattlePoint(angle: heading).perpendicular
        XCTAssertEqual(snapshot.orbitReaperDashGhosts.count, 2)
        for (ghost, direction) in zip(snapshot.orbitReaperDashGhosts, [-1.0, 1.0]) {
            let relative = perpendicular * (direction * 95)
            XCTAssertEqual(ghost.position.x, body.x + relative.x, accuracy: 1e-8)
            XCTAssertEqual(ghost.position.y, body.y + relative.y, accuracy: 1e-8)
            XCTAssertEqual(ghost.radius, 42)
            XCTAssertEqual(ghost.heading, heading, accuracy: 1e-8)
        }
    }

    private func aim(atPlayerIn snapshot: BattleSnapshot) throws -> Double {
        let body = try reaper(in: snapshot).position
        return atan2(snapshot.playerPosition.y - body.y, snapshot.playerPosition.x - body.x)
    }

    private func scythes(in snapshot: BattleSnapshot) -> [ProjectileState] {
        snapshot.projectiles.filter { $0.hostileVisual == .reaperScythe }
    }

    private func reaper(in snapshot: BattleSnapshot) throws -> EnemyState {
        try XCTUnwrap(snapshot.enemies.first { $0.boss == .reaper })
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 695, y: -490)
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .reaper, maxHealth: 100_000, speed: 0, radius: 28,
                                       damage: 10, position: BattlePoint(x: 575, y: -510),
                                       health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }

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
