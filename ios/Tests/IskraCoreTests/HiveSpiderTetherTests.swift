import XCTest
@testable import IskraCore

final class HiveSpiderTetherTests: XCTestCase {
    private let frame = 1.0 / 60

    func testTetherKeepsItsAnchorAndPullRateUntilPassiveOpening() throws {
        let battle = encounter()
        let warning = advance(battle) { $0.hud.bossCue?.title == "Ловчая нить" }
        let mark = try XCTUnwrap(warning.telegraphs.first { $0.kind == .attack })
        guard case .circle(let anchor, let radius) = mark.shape else { return XCTFail("Expected the latch circle") }
        XCTAssertEqual(radius, 45)
        XCTAssertNil(warning.hiveSpiderTether)

        let acquired = advance(battle) { $0.hiveSpiderTether != nil }
        let tether = try XCTUnwrap(acquired.hiveSpiderTether)
        XCTAssertEqual(tether.id, mark.id)
        XCTAssertEqual(tether.ownerID, acquired.enemies.first { $0.boss == .arachna }?.id)
        XCTAssertEqual(tether.anchor, anchor)
        XCTAssertEqual(tether.slackRadius, 53)
        XCTAssertEqual(acquired.hud.bossCue?.title, "Робот на нити")
        let attached = try XCTUnwrap(acquired.visualEvents.first { $0.kind == .hiveSpiderTetherAttached })
        XCTAssertEqual(attached.position, anchor)
        XCTAssertEqual(attached.time, tether.attachedAt)
        XCTAssertEqual(attached.radius, 17)

        battle.position = BattlePoint(x: anchor.x + 82, y: anchor.y)
        battle.step(seconds: 0.1, movement: .zero)
        XCTAssertEqual(battle.position.x, anchor.x + 82 - 9.3, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.hiveSpiderTether, tether)
        battle.position = BattlePoint(x: anchor.x + 50, y: anchor.y)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.position.x, anchor.x + 50, accuracy: 1e-8)

        battle.position = BattlePoint(x: anchor.x + 130, y: anchor.y)
        battle.drop(.freeze, at: battle.position, value: 0.24)
        battle.gatherLoot(frame)
        battle.step(seconds: 0.15, movement: .zero)
        XCTAssertEqual(battle.position.x, anchor.x + 130, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.hiveSpiderTether, tether)

        let secondBeat = advance(battle) { $0.hud.bossCue?.beat == 2 }
        XCTAssertEqual(secondBeat.hiveSpiderTether, tether)
        let opened = advance(battle) { $0.hud.bossVulnerable }
        XCTAssertNil(opened.hiveSpiderTether)
        XCTAssertFalse(opened.visualEvents.contains { $0.kind == .hiveSpiderTetherBroken })
    }

    func testDashAndPhaseBlinkBreakOnceAtThePlayerPosition() throws {
        let blink = try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .b))
        let blinkChassis = try XCTUnwrap(ChassisBuild(modules: [blink]))
        for chassis in [nil, blinkChassis] {
            let battle = encounter(chassis: chassis)
            let acquired = advance(battle) { $0.hiveSpiderTether != nil }
            let latch = try XCTUnwrap(acquired.visualEvents.first { $0.kind == .hiveSpiderTetherAttached })
            battle.step(seconds: frame, movement: Vector2(x: 1), dash: true)
            let cleared = battle.snapshot
            XCTAssertNil(cleared.hiveSpiderTether)
            let breaks = cleared.visualEvents.filter { $0.kind == .hiveSpiderTetherBroken }
            let snap = try XCTUnwrap(breaks.first)
            XCTAssertEqual(breaks.count, 1)
            XCTAssertGreaterThan(snap.id, latch.id)
            XCTAssertEqual(snap.position, cleared.playerPosition)
            XCTAssertEqual(cleared.isDashing, chassis == nil)
            battle.step(seconds: 0.13, movement: .zero)
            XCTAssertEqual(battle.snapshot.visualEvents.filter { $0.kind == .hiveSpiderTetherBroken }.map(\.id), [snap.id])
        }
    }

    func testOverdriveBreaksWhenControlResumesAndProtectedBuildsNeverLatch() throws {
        let battle = encounter()
        battle.applyRelayPlayerReward(.overdrive)
        battle.applyRelayPlayerReward(.overdrive)
        let acquired = advance(battle) { $0.hiveSpiderTether != nil }
        let tether = try XCTUnwrap(acquired.hiveSpiderTether)
        XCTAssertEqual(acquired.hud.overdriveProgress, 1)
        battle.step(seconds: 0.75, movement: .zero, overdrive: true)
        XCTAssertEqual(battle.snapshot.hiveSpiderTether, tether)
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .hiveSpiderTetherBroken })
        let resumed = advance(battle, frames: 14) { $0.hiveSpiderTether == nil }
        XCTAssertTrue(resumed.isOverdriven)
        XCTAssertEqual(resumed.visualEvents.filter { $0.kind == .hiveSpiderTetherBroken }.count, 1)

        for part in [ChassisPart.legs, .back] {
            let module = try XCTUnwrap(ChassisModule(part: part, rank: 4, branch: .c))
            let chassis = try XCTUnwrap(ChassisBuild(modules: [module]))
            let protected = encounter(chassis: chassis)
            let warning = advance(protected) { $0.hud.bossCue?.title == "Ловчая нить" }
            let hit = advance(protected, frames: 95) { $0.hud.health < warning.hud.health }
            XCTAssertLessThan(hit.hud.health, warning.hud.health)
            XCTAssertNil(hit.hiveSpiderTether)
            XCTAssertFalse(hit.visualEvents.contains { $0.kind == .hiveSpiderTetherAttached })
        }
    }

    private func encounter(chassis: ChassisBuild? = nil) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingChassis: chassis)
        battle.position = BattlePoint(x: 695, y: -490)
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .arachna, maxHealth: 100_000, speed: 0, radius: 40,
                                       damage: 10, position: BattlePoint(x: 575, y: -510),
                                       health: 100_000, shotCooldown: 0)]
        return battle
    }

    private func advance(_ battle: Battle, frames: Int = 150, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
