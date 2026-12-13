import XCTest
@testable import IskraCore

final class HiveBroodRoutineTests: XCTestCase {
    private let frame = 1.0 / 60

    func testBroodSpiralRotatesCoastsAndUsesItsOwnSignature() throws {
        let speed = MapID.hive.bossDefinition(.hive).moveSpeed
        let battle = encounter(speed: speed)
        let cull = advance(battle) { $0.hud.bossCue?.title == "Выбраковка выводка" }
        XCTAssertEqual(cull.hud.bossCue?.stage, .wind)
        XCTAssertNil(cull.orbitHiveRotation)
        XCTAssertEqual(cull.hiveBroodRotation, 0)
        XCTAssertFalse(cull.hud.bossCue?.usesHiveBaySound == true)
        XCTAssertFalse(cull.telegraphs.contains { $0.kind == .hiveHatch })
        XCTAssertNil(battle.orbitRaid)

        let wind = advance(battle) { $0.bossPose?.variant == .hiveSpiral }
        let first = try XCTUnwrap(wind.telegraphs.first { $0.kind == .hiveFire })
        let ray = try rayDirection(from: first)
        XCTAssertEqual(ray.direction, -0.45, accuracy: 1e-8)
        let active = advance(battle, frames: 60) { $0.bossPose?.stage == .active }
        XCTAssertFalse(active.telegraphs.contains { $0.kind == .hiveFire })
        let rotor = try XCTUnwrap(active.hiveBroodRotation)
        let origin = battle.units[0].position
        battle.position = origin + BattlePoint(x: 360, y: 0)
        step(battle)
        XCTAssertEqual(try XCTUnwrap(battle.snapshot.hiveBroodRotation) - rotor, 2.2 * frame, accuracy: 1e-8)
        XCTAssertEqual(battle.units[0].position.x - origin.x, speed * frame, accuracy: 1e-8)
        let firstShell = try XCTUnwrap(battle.snapshot.projectiles.first { $0.hostileVisual == .hiveShell })
        XCTAssertEqual(firstShell.heading, ray.direction, accuracy: 1e-8)

        let approached = battle.units[0].position
        battle.position = approached + BattlePoint(x: 150, y: 0)
        step(battle)
        XCTAssertEqual(battle.units[0].position.x - approached.x, speed * 0.95 * frame, accuracy: 1e-8)
        let coasted = battle.units[0].position
        battle.position = coasted + BattlePoint(x: 85, y: 0)
        step(battle)
        XCTAssertEqual(battle.units[0].position.x - coasted.x, -speed * 0.5 * frame, accuracy: 1e-8)
    }

    func testThirdPhaseBroodHatchesFreezeThenLaunchFromTheSixRealMouths() throws {
        let battle = encounter(healthFraction: 0.30)
        let wind = advance(battle) { $0.bossPose?.variant == .hiveHatches }
        let angle = try XCTUnwrap(wind.hiveBroodRotation)
        let carrier = try XCTUnwrap(wind.hiveCarrierPose)
        XCTAssertEqual(carrier.rotation, angle)
        XCTAssertTrue(carrier.baysLocked)
        XCTAssertFalse(carrier.isLaunching)
        let bossPosition = battle.units[0].position
        let bearings = [0, 3, 1, 4, 2, 5].map { BattlePoint(angle: .pi + angle + Double($0) * .pi / 3) }
        let radius = 31 * 1.45
        let marked = wind.telegraphs.filter { $0.kind == .hiveHatch }
        XCTAssertEqual(marked.count, 6)
        for (warning, bearing) in zip(marked, bearings) {
            guard case .lane(let start, _, _) = warning.shape else { return XCTFail("Expected a real hatch mouth") }
            let mouth = bossPosition + bearing * radius
            XCTAssertEqual(hypot(start.x - mouth.x, start.y - mouth.y), 0, accuracy: 1e-8)
        }
        XCTAssertEqual(wind.bossPose?.stage, .wind)
        XCTAssertTrue(wind.hud.bossCue?.usesHiveBaySound == true)

        battle.drop(.freeze, at: battle.position, value: 0.37)
        battle.gatherLoot(frame)
        battle.step(seconds: 0.30, movement: .zero)
        XCTAssertEqual(battle.snapshot.hiveBroodRotation, angle)
        XCTAssertEqual(battle.snapshot.bossPose, wind.bossPose)
        XCTAssertEqual(battle.snapshot.hiveCarrierPose, carrier)
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .hiveBayOpened })

        let open = advance(battle, frames: 50) { $0.visualEvents.contains { $0.kind == .hiveBayOpened } }
        let opened = try XCTUnwrap(open.visualEvents.first { $0.kind == .hiveBayOpened })
        XCTAssertEqual(open.hiveBroodRotation, angle)
        XCTAssertEqual(opened.position, bossPosition.vector)
        XCTAssertEqual(opened.heading, angle)
        XCTAssertFalse(open.telegraphs.contains { $0.kind == .hiveHatch })
        XCTAssertTrue(open.hud.bossVulnerable)
        XCTAssertEqual(open.hiveCarrierPose?.opening, 1)
        XCTAssertEqual(open.hiveCarrierPose?.isLaunching, true)
        var priorEventID = opened.id
        for (slot, bearing) in bearings.enumerated() {
            let floor = priorEventID
            let release = advance(battle, frames: 16) { snapshot in
                snapshot.visualEvents.contains { $0.kind == .hiveBayLaunch && $0.id > floor }
            }
            let launch = try XCTUnwrap(release.visualEvents.first { $0.kind == .hiveBayLaunch && $0.id > floor })
            let mouth = bossPosition + bearing * radius
            let bob = (6.8 + sin(release.hud.elapsed * 1.4) * 2) * 1.45
            let altitude = bob * cos(0.42) + radius * bearing.y * (sin(0.42) - 0.74)
            XCTAssertEqual(hypot(launch.position.x - mouth.x, launch.position.y - mouth.y), 0, accuracy: 1e-8)
            XCTAssertEqual(launch.heading, bearing.direction, accuracy: 1e-8)
            XCTAssertEqual(launch.altitude, altitude, accuracy: 1e-8)
            XCTAssertEqual(launch.time - opened.time, 0.14 + 0.18 * Double(slot), accuracy: frame + 1e-8)
            XCTAssertTrue(release.enemies.contains { $0.kind == .wingdrone && $0.position == launch.position })
            XCTAssertEqual(release.hiveBroodRotation, angle)
            priorEventID = launch.id
        }
        let seal = advance(battle, frames: 50) { $0.bossPose?.stage == .recover }
        XCTAssertEqual(seal.bossPose?.variant, .hiveHatches)
        XCTAssertEqual(seal.hiveBroodRotation, angle)
        XCTAssertEqual(seal.hiveCarrierPose?.baysLocked, true)
        XCTAssertEqual(seal.hiveCarrierPose?.isLaunching, false)
        XCTAssertFalse(seal.hud.bossVulnerable)
        XCTAssertNil(battle.orbitRaid)
    }

    func testBroodDoubleVolleyAnnouncesBothActualShellPatterns() throws {
        let battle = encounter()
        battle.position = BattlePoint(x: 695, y: -430)
        var warning = advance(battle) { $0.bossPose?.variant == .hiveVolley }
        var firstBearing: BattlePoint?
        for beat in 1...2 {
            XCTAssertEqual(warning.hud.bossCue?.beat, beat)
            let marks = warning.telegraphs.filter { $0.kind == .hiveFire }
            let directions = try marks.map { try rayDirection(from: $0, length: 9, width: 1.45) }
            XCTAssertEqual(directions.count, 18)
            if let firstBearing {
                XCTAssertFalse(directions.contains { ($0 - firstBearing).length < 1e-8 })
            } else {
                firstBearing = try XCTUnwrap(directions.first)
            }
            let existing = Set(warning.projectiles.map(\.id))
            let release = advance(battle, frames: 40) { snapshot in
                snapshot.projectiles.filter { $0.hostileVisual == .hiveShell && !existing.contains($0.id) }.count == 18
            }
            let shots = release.projectiles.filter { $0.hostileVisual == .hiveShell && !existing.contains($0.id) }
            XCTAssertEqual(shots.count, directions.count)
            for (shot, direction) in zip(shots, directions) {
                XCTAssertEqual((BattlePoint(angle: shot.heading) - direction).length, 0, accuracy: 1e-8)
            }
            if beat == 1 { warning = advance(battle, frames: 5) { $0.hud.bossCue?.beat == 2 } }
        }
    }

    private func rayDirection(from wave: TelegraphState, length: Double? = nil, width: Double? = nil) throws -> BattlePoint {
        guard case .lane(let start, let end, let span) = wave.shape else { throw TestFailure.missingRay }
        let delta = BattlePoint(x: end.x - start.x, y: end.y - start.y)
        if let length { XCTAssertEqual(delta.length, length, accuracy: 1e-8) }
        if let width { XCTAssertEqual(span, width, accuracy: 1e-8) }
        return delta.normalized()
    }

    private enum TestFailure: Error { case missingRay }

    private func encounter(speed: Double = 0, healthFraction: Double = 1) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: RobotLoadout())
        battle.position = BattlePoint(x: 260, y: -430)
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .hive, maxHealth: 100_000, speed: speed, radius: 42,
                                       damage: 10, position: BattlePoint(x: 40, y: -430),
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
