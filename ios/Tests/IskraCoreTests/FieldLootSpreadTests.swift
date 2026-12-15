import XCTest
@testable import IskraCore

final class FieldLootSpreadTests: XCTestCase {
    private func item(_ id: Int, _ kind: PickupKind, x: Double = 200, y: Double = 0, large: Bool = false) -> PickupState {
        PickupState(id: id, kind: kind, position: Vector2(x: x, y: y), isLargeTrophy: large)
    }

    func testNestDropsHaveSeparateSlotsRegardlessOfInputOrder() throws {
        let pile = [item(10, .scrap), item(11, .experience), item(12, .supply)]
        let offsets = FieldLootSpread.offsets(for: pile, player: .zero)
        XCTAssertEqual(offsets, FieldLootSpread.offsets(for: pile.reversed(), player: .zero))
        let coin = try XCTUnwrap(offsets[10])
        let gem = try XCTUnwrap(offsets[11])
        let box = try XCTUnwrap(offsets[12])
        XCTAssertGreaterThan(box.y, coin.y)
        XCTAssertGreaterThan(coin.x, gem.x)
        for a in offsets.values {
            XCTAssertLessThanOrEqual(hypot(a.x, a.y), 10)
            for b in offsets.values where a != b {
                XCTAssertGreaterThan(hypot(a.x - b.x, a.y - b.y), 16)
            }
        }
    }

    func testAttractorLeavesCoinAndCaseInPlaceWhenOnlyExperienceMoves() {
        for reward in [PickupKind.supply, .trophy] {
            let pair = [item(10, .scrap), item(12, reward)]
            let before = FieldLootSpread.offsets(for: pair + [item(11, .experience)], player: .zero)
            let after = FieldLootSpread.offsets(for: pair + [item(11, .experience, x: 194)], player: .zero)
            XCTAssertEqual(before[10], after[10])
            XCTAssertEqual(before[12], after[12])
        }
    }

    func testOrdinaryKillsRespectExistingDirectionAndKeepSeparateRewardsStill() throws {
        for sign: Double in [-1, 1] {
            let pair = [item(4, .experience), item(5, sign < 0 ? .repair : .scrap, x: 200 + 7 * sign, y: -3)]
            let offsets = FieldLootSpread.offsets(for: pair, player: .zero)
            let gem = try XCTUnwrap(offsets[4])
            let other = try XCTUnwrap(offsets[5])
            XCTAssertGreaterThan(other.x * sign, 0)
            XCTAssertLessThan(gem.x * sign, 0)
            XCTAssertEqual(hypot(other.x - gem.x + 7 * sign, other.y - gem.y - 3 * 0.74), 16, accuracy: 1e-8)
        }
        let scattered = [item(8, .experience), item(9, .scrap, x: 220), item(12, .repair, x: 201)]
        XCTAssertTrue(FieldLootSpread.offsets(for: scattered, player: .zero).isEmpty)
    }

    func testSpreadClosesOnActualMagnetTrajectoryWithoutChangingRewards() throws {
        let battle = Battle(seed: 40, armoryEnabled: true)
        battle.drop(.experience, at: BattlePoint(x: 90, y: 0), value: 1)
        battle.drop(.scrap, at: BattlePoint(x: 90, y: 0), value: 3)
        for index in battle.loot.indices { battle.loot[index].pulled = true }
        let before = battle.snapshot.hud.scrap
        var width = 9.0
        for _ in 0..<20 {
            let snapshot = battle.snapshot
            if snapshot.pickups.isEmpty { break }
            let gem = try XCTUnwrap(snapshot.pickups.first)
            let coin = try XCTUnwrap(snapshot.pickups.last)
            let offsets = FieldLootSpread.offsets(for: snapshot.pickups, player: snapshot.playerPosition)
            let nextWidth = offsets[coin.id]?.x ?? 0
            XCTAssertEqual(gem.position, coin.position)
            XCTAssertEqual(offsets[gem.id]?.x ?? 0, -nextWidth)
            XCTAssertLessThanOrEqual(nextWidth, width)
            XCTAssertLessThan(width - nextWidth, 1.5)
            XCTAssertEqual(snapshot.pickups, battle.snapshot.pickups)
            width = nextWidth
            battle.gatherLoot(1.0 / 60)
        }
        XCTAssertEqual(width, 0)
        XCTAssertTrue(battle.snapshot.pickups.isEmpty)
        XCTAssertEqual(battle.snapshot.hud.scrap, before + 3)
    }

    func testAFullFieldOfGemsCannotDisplaceOtherKindsOrEnlargeThePile() throws {
        let gems = (0..<250).map { item($0, .experience) }
        XCTAssertTrue(FieldLootSpread.offsets(for: gems, player: .zero).isEmpty)
        let mixed = Array(gems.dropLast(2)) + [item(248, .trophy), item(249, .trophy, large: true)]
        let offsets = FieldLootSpread.offsets(for: mixed, player: .zero)
        XCTAssertEqual(offsets.count, 250)
        XCTAssertEqual(offsets[0], offsets[247])
        XCTAssertNotEqual(offsets[248], offsets[249])
        XCTAssertTrue(offsets.values.allSatisfy { hypot($0.x, $0.y) <= 10 })
    }
}
