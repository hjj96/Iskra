import XCTest
@testable import IskraCore

final class OrbitDockkeeperTests: XCTestCase {
    private let frame = 1.0 / 60

    func testOrdinarySeriesKeepsTwoLockedShuttersAndTheirOpenNeighbor() throws {
        let battle = encounter(healthFraction: 0.30)
        let signature = advance(battle) { $0.bossPose?.variant == .dockkeeperSignature }
        XCTAssertEqual(signature.bossPose?.dockkeeperShutterSide, .left)
        XCTAssertEqual(signature.bossPose?.dockkeeperBody?.side, .left)
        XCTAssertNil(signature.dockkeeperShutters)
        XCTAssertEqual(signature.telegraphs.filter { $0.kind == .shutter }.count, 2)
        XCTAssertFalse(signature.hud.bossCue?.usesDockkeeperShutterSound == true)
        let signatureSwitch = advance(battle, frames: 180) { $0.bossPose?.dockkeeperShutterSide == .right }
        XCTAssertEqual(signatureSwitch.bossPose?.variant, .dockkeeperSignature)
        XCTAssertEqual(signatureSwitch.bossPose?.dockkeeperBody?.side, .right)

        var warning = advance(battle) { $0.dockkeeperShutters != nil }
        let initial = try XCTUnwrap(warning.dockkeeperShutters)
        XCTAssertEqual(initial.activeSide, .left)
        XCTAssertEqual(initial.lanes.map(\.id), [.left, .right])
        XCTAssertEqual(initial.lanes[1].center.x - initial.lanes[0].center.x, 128, accuracy: 1e-8)
        XCTAssertEqual(initial.lanes[1].center.y, initial.lanes[0].center.y)
        XCTAssertEqual(initial.lanes[0].center, warning.playerPosition)
        XCTAssertEqual(initial.lanes.map(\.halfWidth), [52, 52])
        XCTAssertEqual(initial.lanes.map(\.halfDepth), [78, 78])
        let lockedCenters = initial.lanes.map(\.center)
        var lastSoundID = -1

        for beat in 1...3 {
            let pair = try XCTUnwrap(warning.dockkeeperShutters)
            let warnedSide: DockkeeperShutterSide = beat == 2 ? .right : .left
            XCTAssertEqual(pair.activeSide, warnedSide)
            XCTAssertEqual(pair.lanes.map(\.center), lockedCenters)
            XCTAssertEqual(warning.hud.bossCue?.beat, beat)
            XCTAssertTrue(warning.hud.bossCue?.usesDockkeeperShutterSound == true)
            XCTAssertEqual(warning.bossPose?.variant, .dockkeeperShutters)
            XCTAssertEqual(warning.bossPose?.dockkeeperShutterSide, warnedSide)
            let warnedHoist = try XCTUnwrap(warning.bossPose?.dockkeeperBody)
            XCTAssertEqual(warnedHoist.side, warnedSide)
            XCTAssertFalse(warnedHoist.isClosed)
            XCTAssertEqual(warnedHoist.pressure, 0.22 * pow(pair.poseProgress, 3), accuracy: 1e-8)
            XCTAssertFalse(warning.telegraphs.contains { $0.kind == .shutter })

            let danger = try XCTUnwrap(pair.lanes.first { $0.state == .warning })
            let safe = try XCTUnwrap(pair.lanes.first { $0.state == .open })
            XCTAssertEqual(safe.progress, 0)
            let charge = try XCTUnwrap(warning.visualEvents.last { $0.kind == .dockkeeperShutterCharge && $0.id > lastSoundID })
            XCTAssertEqual(charge.position, danger.center)

            let placed = beat == 2 ? danger.center : safe.center
            battle.position = BattlePoint(x: placed.x, y: placed.y)
            battle.immunity = 0
            let health = battle.health
            let closed = advance(battle, frames: 75) { $0.bossPose?.stage == .active }
            let impact = try XCTUnwrap(closed.visualEvents.first { $0.kind == .dockkeeperShutterClose && $0.id > charge.id })
            XCTAssertEqual(impact.position, danger.center)
            XCTAssertEqual(try XCTUnwrap(closed.dockkeeperShutters).lanes.map(\.center), lockedCenters)
            XCTAssertEqual(closed.dockkeeperShutters?.lanes.first { $0.side == warnedSide }?.state, .closed)
            XCTAssertEqual(closed.dockkeeperShutters?.lanes.first { $0.side == safe.side }?.state, .open)
            XCTAssertEqual(closed.dockkeeperShutters?.poseProgress, 0)
            XCTAssertEqual(closed.bossPose?.dockkeeperBody?.side, warnedSide)
            XCTAssertEqual(closed.bossPose?.dockkeeperBody?.isClosed, true)
            XCTAssertEqual(closed.bossPose?.dockkeeperBody?.pressure, 1)
            XCTAssertEqual(battle.health, health - (beat == 2 ? 11 : 0), accuracy: 1e-8)
            if beat == 2 { XCTAssertGreaterThan(abs(battle.position.x - danger.center.x), 52) }
            else { XCTAssertEqual(closed.playerPosition, safe.center) }

            let release = advance(battle, frames: 34) { ($0.dockkeeperShutters?.poseProgress ?? 0) > 0 }
            XCTAssertEqual(release.dockkeeperShutters?.lanes.first { $0.side == warnedSide }?.state, .closed)
            XCTAssertGreaterThan(try XCTUnwrap(release.dockkeeperShutters?.poseProgress), 0)
            XCTAssertLessThan(try XCTUnwrap(release.bossPose?.dockkeeperBody?.pressure), 1)
            lastSoundID = impact.id
            warning = advance(battle, frames: 20) {
                beat < 3 ? $0.hud.bossCue?.beat == beat + 1 : $0.bossPose?.stage == .recover
            }
            let heldFor = warning.visualTime - impact.time
            XCTAssertEqual(heldFor, 0.62, accuracy: frame)
        }
        XCTAssertNil(warning.dockkeeperShutters)
        XCTAssertEqual(warning.bossPose?.variant, .dockkeeperShutters)
        XCTAssertNil(warning.bossPose?.dockkeeperBody?.side)
        XCTAssertTrue(warning.hud.bossVulnerable)
        XCTAssertEqual(warning.hud.bossCue?.hint, "Атакуйте · +30% урона")
    }

    func testFrozenOrdinaryShutterKeepsItsBlockWithoutRepeatingDamageAndNextSeriesFlips() throws {
        let battle = encounter(healthFraction: 1)
        let lead = advance(battle) { $0.dockkeeperShutters != nil }
        let first = try XCTUnwrap(lead.dockkeeperShutters)
        XCTAssertEqual(first.activeSide, .left)
        let center = first.lanes[0].center
        let closed = advance(battle, frames: 80) { $0.bossPose?.stage == .active }
        let held = try XCTUnwrap(closed.dockkeeperShutters)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .dockkeeper })
        battle.units[boss].freezeUntil = closed.hud.elapsed + 0.8
        let health = battle.health
        for _ in 0..<32 {
            battle.position = BattlePoint(x: center.x, y: center.y)
            step(battle)
            XCTAssertGreaterThan(abs(battle.position.x - center.x), 52)
        }
        XCTAssertEqual(battle.health, health, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.dockkeeperShutters, held)
        XCTAssertEqual(battle.snapshot.bossPose?.dockkeeperBody, closed.bossPose?.dockkeeperBody)
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .dockkeeperShutterClose })

        battle.units[boss].freezeUntil = 0
        let opened = advance(battle, frames: 50) { $0.bossPose?.stage == .recover }
        XCTAssertNil(opened.dockkeeperShutters)
        let next = advance(battle) { $0.dockkeeperShutters != nil }
        XCTAssertEqual(next.dockkeeperShutters?.activeSide, .right)
        XCTAssertEqual(next.dockkeeperShutters?.lanes.first { $0.side == .right }?.center, next.playerPosition)
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 695, y: -490)
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .dockkeeper, maxHealth: 100_000, speed: 0, radius: 38,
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
