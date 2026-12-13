import XCTest
@testable import IskraCore

final class HiveSerpentDrainTests: XCTestCase {
    private let frame = 1.0 / 60
    private let start = BattlePoint(x: 695, y: -490)

    func testRealSiphonRecordsThreeOriginalGemPositionsAndExpiresWhileFrozen() throws {
        let battle = encounter(health: 64_000)
        let anchor = start + BattlePoint(x: 72, y: 0)
        battle.drop(.experience, at: start + BattlePoint(x: 64, y: -12), value: 1)
        battle.drop(.experience, at: anchor, value: 2)
        _ = advance(battle) { $0.hud.bossCue?.title == "Подземный ход" }
        battle.position = anchor + BattlePoint(x: 0, y: -210)
        battle.loot.removeAll()

        let warningFrame = advance(battle) { $0.hiveSerpentOutlet != nil }
        let warning = try XCTUnwrap(warningFrame.hiveSerpentOutlet)
        XCTAssertEqual(warning.center, anchor.vector)
        XCTAssertEqual(warning.radius, 49)
        XCTAssertFalse(warning.isActive)
        XCTAssertTrue(warningFrame.telegraphs.contains { $0.id == warning.id && $0.kind == .attack })
        XCTAssertNil(warningFrame.hiveSerpentDrainPulse)

        let values = [8.0, 3.0, 2.0, 4.0]
        for (index, value) in values.enumerated() {
            battle.drop(.experience, at: anchor + BattlePoint(x: Double(index - 2) * 7, y: 11), value: value)
        }
        let targets = battle.loot
        battle.drop(.experience, at: anchor + BattlePoint(x: warning.radius, y: 0), value: 19)
        let edge = try XCTUnwrap(battle.loot.last)
        battle.drop(.scrap, at: anchor, value: 30)

        freeze(battle, duration: 0.42)
        battle.step(seconds: 0.25, movement: .zero)
        XCTAssertEqual(battle.snapshot.hiveSerpentOutlet, warning)
        XCTAssertNil(battle.snapshot.hiveSerpentDrainPulse)
        XCTAssertEqual(battle.loot.first?.id, targets.first?.id)
        _ = advance(battle) { ($0.hiveSerpentOutlet?.progress ?? 0) >= 0.97 }
        battle.drop(.experience, at: anchor, value: 17)
        let pulledIndex = try XCTUnwrap(battle.loot.indices.last)
        let pulledID = battle.loot[pulledIndex].id
        battle.loot[pulledIndex].pulled = true

        let release = advance(battle, frames: 10) { $0.hiveSerpentDrainPulse != nil }
        let pulse = try XCTUnwrap(release.hiveSerpentDrainPulse)
        XCTAssertEqual(release.hiveSerpentOutlet?.isActive, true)
        XCTAssertEqual(release.hiveSerpentOutlet?.id, warning.id)
        XCTAssertEqual(pulse.id, warning.id)
        XCTAssertEqual(pulse.ownerID, warning.ownerID)
        XCTAssertEqual(pulse.anchor, anchor.vector)
        XCTAssertEqual(pulse.radius, 49)
        XCTAssertEqual(pulse.bossPosition, release.enemies.first { $0.id == pulse.ownerID }?.position)
        XCTAssertEqual(pulse.bossRadius, 24)
        XCTAssertEqual(pulse.trails.map(\.id), targets.suffix(3).reversed().map(\.id))
        XCTAssertEqual(pulse.trails.map(\.origin), targets.suffix(3).reversed().map { $0.position.vector })
        XCTAssertEqual(pulse.trails.map(\.drainedExperience), [4, 2, 3])
        XCTAssertEqual(pulse.drainedExperience, 12)
        XCTAssertEqual(pulse.healed, 750, accuracy: 1e-8)
        XCTAssertEqual(pulse.startedAt, release.visualTime)
        XCTAssertEqual(pulse.trailDuration, 0.18)
        XCTAssertEqual(pulse.ringDuration, 0.35)
        XCTAssertEqual(battle.loot.first?.value, 5)
        for removed in targets.dropFirst() { XCTAssertFalse(battle.loot.contains { $0.id == removed.id }) }
        XCTAssertEqual(battle.loot.first { $0.id == edge.id }?.value, 19)
        XCTAssertEqual(battle.loot.first { $0.id == pulledID }?.value, 17)
        XCTAssertEqual(battle.loot.first { $0.kind == .scrap }?.value, 30)

        freeze(battle, duration: 0.6)
        battle.step(seconds: 0.20, movement: .zero)
        XCTAssertEqual(battle.snapshot.hiveSerpentDrainPulse, pulse)
        XCTAssertEqual(battle.snapshot.hiveSerpentOutlet, release.hiveSerpentOutlet)
        battle.step(seconds: 0.16, movement: .zero)
        XCTAssertNil(battle.snapshot.hiveSerpentDrainPulse)
        XCTAssertEqual(battle.snapshot.hiveSerpentOutlet, release.hiveSerpentOutlet)
    }

    func testSiphonStillShowsRemovedExperienceWhenTheBossCannotHeal() throws {
        let battle = encounter()
        let warning = advance(battle) { $0.hiveSerpentOutlet != nil }
        let outlet = try XCTUnwrap(warning.hiveSerpentOutlet)
        let anchor = BattlePoint(x: outlet.center.x, y: outlet.center.y)
        battle.position = anchor + BattlePoint(x: 0, y: -210)
        battle.drop(.experience, at: anchor, value: 4)
        let release = advance(battle) { $0.hiveSerpentOutlet?.isActive == true }
        let pulse = try XCTUnwrap(release.hiveSerpentDrainPulse)
        XCTAssertEqual(pulse.drainedExperience, 4)
        XCTAssertEqual(pulse.healed, 0)
        XCTAssertEqual(pulse.trails.count, 1)
        XCTAssertTrue(battle.loot.isEmpty)
    }

    func testEmptyAndLethalOutletsNeverPublishADrainPulse() throws {
        let empty = encounter()
        let noGem = advance(empty) { $0.hiveSerpentOutlet?.isActive == true }
        XCTAssertNotNil(noGem.hiveSerpentOutlet)
        XCTAssertLessThan(noGem.hud.health, 1_000)
        XCTAssertNil(noGem.hiveSerpentDrainPulse)

        let lethal = encounter()
        let queued = advance(lethal) { ($0.hiveSerpentOutlet?.progress ?? 0) >= 0.98 }
        let outlet = try XCTUnwrap(queued.hiveSerpentOutlet)
        let anchor = BattlePoint(x: outlet.center.x, y: outlet.center.y)
        lethal.position = anchor
        lethal.health = 1
        lethal.immunity = 0
        lethal.drop(.experience, at: anchor + BattlePoint(x: 27, y: 0), value: 7)
        let result = advance(lethal, frames: 5) { $0.phase == .defeated }
        XCTAssertEqual(result.phase, .defeated)
        XCTAssertNil(result.hiveSerpentDrainPulse)
        XCTAssertEqual(lethal.loot.first?.value, 7)
    }

    private func encounter(health: Double = 100_000) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: RobotLoadout())
        battle.position = start
        battle.maxHealth = 1_000
        battle.health = 1_000
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .serpent, maxHealth: 100_000, speed: 0, radius: 24,
                                       damage: 10, position: BattlePoint(x: 575, y: -510), health: health, shotCooldown: 0)]
        return battle
    }

    private func freeze(_ battle: Battle, duration: Double) {
        battle.drop(.freeze, at: battle.position, value: duration)
        battle.gatherLoot(frame)
    }

    private func advance(_ battle: Battle, frames: Int = 240, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
