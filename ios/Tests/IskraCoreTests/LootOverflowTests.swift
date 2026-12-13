import XCTest
@testable import IskraCore

final class LootOverflowTests: XCTestCase {
    func testOverflowMovesFarthestUnpulledExperienceToTheNewDrop() throws {
        let battle = Battle(seed: 1)
        battle.position = BattlePoint(x: 100, y: 0)
        let near = Loot(id: 1, kind: .experience, value: 7, position: BattlePoint(x: 110, y: 0))
        let far = Loot(id: 2, kind: .experience, value: 13, position: BattlePoint(x: -200, y: 0))
        let pulled = Loot(id: 3, kind: .experience, value: 17, position: BattlePoint(x: -800, y: 0), pulled: true)
        let last = Loot(id: 4, kind: .experience, value: 19, position: BattlePoint(x: 150, y: 0))
        battle.loot = [near, far, pulled] + filler(count: 216, kind: .scrap) + [last]
        let kill = BattlePoint(x: 150, y: -70)

        battle.drop(.experience, at: kill, value: 11)

        XCTAssertEqual(battle.loot.count, 220)
        XCTAssertEqual(Set(battle.loot.filter { $0.kind == .experience }.map(\.id)).intersection([1, 2, 3, 4]), [1, 3, 4])
        let drop = try XCTUnwrap(battle.loot.last)
        XCTAssertEqual(drop.kind, .experience)
        XCTAssertEqual(drop.position, kill)
        XCTAssertEqual(drop.value, 24)
        XCTAssertFalse(drop.pulled)
        XCTAssertTrue(battle.loot.contains { $0.id == pulled.id && $0.pulled })
    }

    func testFirstExperienceCanSpawnAtSoftCapAndOverflowCanFallBackToPulledExperience() throws {
        let battle = Battle(seed: 2)
        battle.loot = filler(count: 220, kind: .scrap)
        battle.drop(.experience, at: .zero, value: 12)
        let original = try XCTUnwrap(battle.loot.last)
        XCTAssertEqual(original.kind, .experience)
        XCTAssertEqual(original.value, 12)
        XCTAssertEqual(battle.loot.count, 221)
        battle.loot[battle.loot.count - 1].pulled = true
        let kill = BattlePoint(x: -100, y: 20)

        battle.drop(.experience, at: kill, value: 9)

        XCTAssertEqual(battle.loot.count, 221)
        XCTAssertFalse(battle.loot.contains { $0.id == original.id })
        XCTAssertEqual(battle.loot.last?.position, kill)
        XCTAssertEqual(battle.loot.last?.value, 21)
    }

    func testProtectedPickupsPreferDisposableLootThenConsolidateExperienceAtHardCap() {
        let battle = Battle(seed: 3)
        let first = Loot(id: 1, kind: .experience, value: 11, position: .zero)
        let second = Loot(id: 2, kind: .experience, value: 29, position: BattlePoint(x: 10, y: 0))
        let expendable = Loot(id: 3, kind: .scrap, value: 5, position: .zero)
        battle.loot = [first, second, expendable] + filler(count: 247, kind: .supply)

        battle.drop(.trophy, at: .zero, value: 1)
        XCTAssertEqual(battle.loot.count, 250)
        XCTAssertFalse(battle.loot.contains { $0.id == expendable.id })
        XCTAssertEqual(battle.loot.filter { $0.kind == .experience }.count, 2)

        battle.drop(.supply, at: .zero, value: 0, supply: .repair)
        XCTAssertEqual(battle.loot.count, 250)
        XCTAssertEqual(battle.loot.filter { $0.kind == .trophy }.count, 1)
        XCTAssertEqual(battle.loot.filter { $0.kind == .supply }.count, 248)
        XCTAssertEqual(battle.loot.filter { $0.kind == .experience }.map(\.value), [40])
    }

    private func filler(count: Int, kind: PickupKind) -> [Loot] {
        (0..<count).map {
            Loot(id: 1_000 + $0, kind: kind, value: 1, position: .zero, supply: kind == .supply ? .experience : nil)
        }
    }
}
