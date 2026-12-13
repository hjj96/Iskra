import XCTest
@testable import IskraCore

final class HiveReaperRoutineTests: XCTestCase {
    private let frame = 1.0 / 60

    func testCoreBladeKeepsTheWeaponsDetachedThroughTheSecondFlight() throws {
        let battle = encounter(healthFraction: 0.50)
        let thrown = advance(battle) { $0.hiveReaperPose?.scythesAway == true }
        let release = try XCTUnwrap(thrown.visualEvents.first { $0.kind == .reaperSwing })
        XCTAssertEqual(thrown.hiveReaperPose?.kind, .throwScythes)
        XCTAssertTrue(thrown.hud.bossCue?.usesReaperRoutineSound == true)
        XCTAssertNil(thrown.orbitReaperPose)
        XCTAssertTrue(thrown.hiveReaperDashGhosts.isEmpty)
        let blades = scythes(in: thrown)
        XCTAssertEqual(blades.count, 2)

        battle.drop(.freeze, at: battle.position, value: 0.26)
        battle.gatherLoot(frame)
        battle.step(seconds: 0.2, movement: .zero)
        XCTAssertEqual(battle.snapshot.hiveReaperPose?.progress, thrown.hiveReaperPose?.progress)
        XCTAssertTrue(battle.snapshot.hiveReaperPose?.scythesAway == true)
        XCTAssertNotEqual(scythes(in: battle.snapshot).map(\.position), blades.map(\.position))

        let secondLoop = advance(battle, frames: 110) { self.scythes(in: $0).first.map { $0.age > 1.5 } == true }
        XCTAssertEqual(scythes(in: secondLoop).map(\.id), blades.map(\.id))
        XCTAssertTrue(secondLoop.hiveReaperPose?.scythesAway == true)
        let returned = advance(battle, frames: 100) { self.scythes(in: $0).isEmpty }
        XCTAssertEqual(returned.visualTime - release.time, 2.8, accuracy: 2 * frame)
        XCTAssertFalse(try XCTUnwrap(returned.hiveReaperPose).scythesAway)
    }

    func testCoreBladeWhirlUsesSourceVelocityCadenceAndBrake() throws {
        let speed = MapID.hive.bossDefinition(.reaper).moveSpeed
        let battle = encounter(speed: speed)
        var known = Set<Int>()
        var volleys = [Int]()
        for tick in 0..<1_200 {
            let origin = battle.units[0].position
            step(battle)
            let snapshot = battle.snapshot
            let shells = snapshot.projectiles.filter { $0.hostileVisual == .reaperWhirlShell && !known.contains($0.id) }
            if !shells.isEmpty {
                if volleys.isEmpty {
                    let pose = try XCTUnwrap(snapshot.hiveReaperPose)
                    XCTAssertEqual(pose.kind, .whirl)
                    XCTAssertEqual(pose.spin, snapshot.hud.elapsed * 14, accuracy: 1e-8)
                    XCTAssertTrue(snapshot.visualEvents.contains { $0.kind == .reaperSwing })
                    let stride = (battle.position - origin).normalized() * (92 * 1.12 * 1.05 * 0.45 * frame)
                    XCTAssertEqual((battle.units[0].position - origin - stride).length, 0, accuracy: 1e-8)
                    for (arm, shell) in shells.enumerated() {
                        let heading = BattlePoint(angle: -0.7 - Double(arm) * 2 * .pi / 3)
                        let position = BattlePoint(x: shell.position.x, y: shell.position.y)
                        XCTAssertEqual((position - heading * (170 * frame) - origin).length, 0, accuracy: 1e-8)
                        XCTAssertEqual(shell.radius, 6)
                    }
                }
                XCTAssertEqual(shells.count, 3)
                known.formUnion(shells.map(\.id))
                volleys.append(tick)
            }
            if snapshot.hiveReaperPose?.kind == .brake { break }
        }
        let first = try XCTUnwrap(volleys.first)
        XCTAssertEqual(volleys.map { $0 - first }, (0..<11).map { $0 * 13 })
        let brake = try XCTUnwrap(battle.snapshot.hiveReaperPose)
        XCTAssertEqual(brake.kind, .brake)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(brake.spin, (battle.snapshot.hud.elapsed * 14).truncatingRemainder(dividingBy: 2 * .pi), accuracy: 1e-8)
        let parked = advance(battle, frames: 35) { ($0.hiveReaperPose?.progress ?? 0) >= 0.39 }
        XCTAssertEqual(parked.hiveReaperPose?.kind, .brake)
        XCTAssertEqual(try XCTUnwrap(parked.hiveReaperPose?.spin), 2 * .pi, accuracy: 1e-8)
    }

    func testDiagonalGhostTracksEndOnTheirAnnouncedLinesAtTheHiveWall() throws {
        let origin = BattlePoint(x: 860, y: -440)
        let target = BattlePoint(x: 900, y: -365)
        let battle = encounter(healthFraction: 0.30, origin: origin, target: target)
        let signature = advance(battle) { $0.hiveReaperPose?.kind == .dash }
        XCTAssertTrue(signature.hiveReaperDashGhosts.isEmpty)
        XCTAssertFalse(signature.visualEvents.contains { $0.kind == .reaperDash })
        XCTAssertFalse(signature.hud.bossCue?.usesReaperRoutineSound == true)

        let wind = advance(battle) { $0.hiveReaperPose?.kind == .wind && $0.hud.bossCue?.usesReaperRoutineSound == true }
        let pose = try XCTUnwrap(wind.hiveReaperPose)
        let axis = BattlePoint(angle: pose.heading)
        let start = battle.units[0].position
        let reach = (Battle.halfArena - battle.units[0].radius - start.x) / axis.x
        let terminal = start + axis * reach
        let marks = wind.telegraphs.filter { $0.kind == .attack }
        XCTAssertEqual(marks.count, 3)
        for (warning, offset) in zip(marks, [0.0, -95.0, 95.0]) {
            guard case .lane(let a, let b, _) = warning.shape else { return XCTFail("Expected three straight dash warnings") }
            let shift = axis.perpendicular * offset
            XCTAssertEqual(hypot(a.x - (start.x + shift.x), a.y - (start.y + shift.y)), 0, accuracy: 1e-8)
            XCTAssertEqual(hypot(b.x - (terminal.x + shift.x), b.y - (terminal.y + shift.y)), 0, accuracy: 1e-8)
        }
        battle.drop(.freeze, at: battle.position, value: 1.6)
        battle.gatherLoot(frame)
        battle.step(seconds: 0.8, movement: .zero)
        battle.step(seconds: 0.8, movement: .zero)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.hostileVisual == .reaperWhirlShell })
        let begun = advance(battle, frames: 45) { $0.hiveReaperDashGhosts.count == 2 }
        XCTAssertEqual(begun.hiveReaperDashGhosts.map(\.id), [-1, 1])
        XCTAssertFalse(begun.telegraphs.contains { $0.kind == .attack })
        let cue = try XCTUnwrap(begun.visualEvents.first { $0.kind == .reaperDash })
        XCTAssertEqual(cue.heading, pose.heading, accuracy: 1e-8)
        let launched = battle.units[0].position
        step(battle)
        XCTAssertEqual((battle.units[0].position - launched - axis * (760 * frame)).length, 0, accuracy: 1e-8)

        let intercept = start + axis * 100 + axis.perpendicular * 95
        battle.position = intercept
        battle.immunity = 0
        let health = battle.health
        let hit = advance(battle, frames: 12) { $0.hud.health < health }
        XCTAssertEqual(hit.hud.health, health - 10, accuracy: 1e-8)
        let hittingGhost = try XCTUnwrap(hit.hiveReaperDashGhosts.last)
        XCTAssertLessThan(hypot(hittingGhost.position.x - intercept.x, hittingGhost.position.y - intercept.y), hittingGhost.radius)
        XCTAssertEqual(hittingGhost.radius, 42)

        let wall = advance(battle, frames: 25) { _ in (battle.units[0].position - terminal).length < 1e-8 }
        XCTAssertEqual(wall.hiveReaperPose?.kind, .dash)
        XCTAssertEqual((battle.units[0].position - terminal).length, 0, accuracy: 1e-8)
        for _ in 0..<3 { step(battle) }
        XCTAssertEqual(battle.snapshot.hiveReaperDashGhosts, wall.hiveReaperDashGhosts)
        XCTAssertEqual((battle.units[0].position - terminal).length, 0, accuracy: 1e-8)
        let ended = advance(battle, frames: 40) { $0.hiveReaperDashGhosts.isEmpty }
        XCTAssertNotEqual(ended.hiveReaperPose?.kind, .dash)
    }

    private func scythes(in snapshot: BattleSnapshot) -> [ProjectileState] {
        snapshot.projectiles.filter { $0.hostileVisual == .reaperScythe }
    }

    private func encounter(healthFraction: Double = 1, speed: Double = 0,
                           origin: BattlePoint = BattlePoint(x: 575, y: -510),
                           target: BattlePoint = BattlePoint(x: 695, y: -490)) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: RobotLoadout())
        battle.position = target
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .reaper, maxHealth: 100_000, speed: speed, radius: 28,
                                       damage: 10, position: origin, health: 100_000 * healthFraction, shotCooldown: 0)]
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
