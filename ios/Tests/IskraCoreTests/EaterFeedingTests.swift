import XCTest
@testable import IskraCore

final class EaterFeedingTests: XCTestCase {
    func testEaterKeepsItsCrystalAsTheLootArrayShiftsAndRescansAtHalfASecond() {
        var feeding = EaterFeeding()
        var loot = [
            Loot(id: 5, kind: .experience, value: 2, position: BattlePoint(x: 60, y: 0)),
            Loot(id: 6, kind: .experience, value: 2, position: BattlePoint(x: 24, y: 0)),
        ]
        XCTAssertEqual(feeding.crystalIndex(at: 0, near: .zero, in: loot), 1)
        loot.removeFirst()
        loot.append(Loot(id: 7, kind: .experience, value: 4, position: BattlePoint(x: 10, y: 0)))
        XCTAssertEqual(feeding.crystalIndex(at: 0.2, near: .zero, in: loot), 0)
        loot[0].pulled = true
        XCTAssertNil(feeding.crystalIndex(at: 0.3, near: .zero, in: loot))
        XCTAssertNil(feeding.crystalIndex(at: 0.49, near: .zero, in: loot))
        XCTAssertEqual(feeding.crystalIndex(at: 0.5, near: .zero, in: loot), 1)
    }

    func testEaterConsumesAtMostOneCrystalPerScanAndReturnsBonusOnDeath() throws {
        let battle = Battle(map: .hive, seed: 33, armoryEnabled: true)
        let origin = BattlePoint(x: 200, y: 0)
        battle.deployEnemy(.eater, at: origin)
        let eater = try XCTUnwrap(battle.units.firstIndex { $0.kind == .eater })
        let spot = battle.units[eater].position
        let radius = battle.units[eater].radius
        let baseline = battle.units[eater].maxHealth
        for _ in 0..<4 { battle.drop(.experience, at: spot, value: 10) }
        battle.units[eater].health = baseline * 0.50
        for frame in 0...29 {
            battle.time = Double(frame) / 60
            battle.moveUnits(1 / 60)
        }
        XCTAssertEqual(battle.units[eater].eatenExperience, 10)
        XCTAssertEqual(battle.units[eater].radius, radius + 0.35, accuracy: 1e-8)
        XCTAssertEqual(battle.units[eater].health, baseline * 0.55, accuracy: 1e-8)
        battle.time = 0.5
        battle.units[eater].position = spot
        battle.moveUnits(1 / 60)
        XCTAssertEqual(battle.units[eater].eatenExperience, 20)
        battle.loot.removeAll()
        battle.units[eater].health = 0
        battle.reapDestroyedUnits()
        XCTAssertGreaterThan(battle.loot.filter { $0.kind == .experience }.reduce(0) { $0 + $1.value }, 30)
    }

    func testOperationUsesOriginalUnscaledLevelCost() {
        let neutralXP = 510 / RobotID.iskra.data.experienceMultiplier
        let operation = Battle(seed: 77, startingOperation: .beacon)
        operation.drop(.experience, at: .zero, value: neutralXP / OperationID.experienceMultiplier)
        operation.gatherLoot(0)
        XCTAssertEqual(operation.snapshot.hud.level, 11)

        let campaign = Battle(seed: 77, armoryEnabled: true)
        campaign.drop(.experience, at: .zero, value: neutralXP)
        campaign.gatherLoot(0)
        XCTAssertEqual(campaign.snapshot.hud.level, 10)
    }
}
