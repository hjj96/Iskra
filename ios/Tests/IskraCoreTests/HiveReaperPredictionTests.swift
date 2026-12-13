import XCTest
@testable import IskraCore

final class HiveReaperPredictionTests: XCTestCase {
    private let frame = 1.0 / 60

    func testSightHoldsThroughFreezeAndUsesOnlyCurrentVelocityAtThaw() throws {
        let battle = encounter(healthFraction: 1)
        let initial = advance(battle) { $0.telegraphs.contains { $0.kind == .hiveReaperSight } }
        let original = try sight(in: initial)
        XCTAssertFalse(original.mark.isActive)

        battle.drop(.freeze, at: battle.position, value: 0.60)
        battle.gatherLoot(frame)
        battle.step(seconds: 0.30, movement: Vector2(y: 1))
        let moved = battle.snapshot
        XCTAssertGreaterThan(moved.hud.fieldFreezeRemaining, 0)
        XCTAssertGreaterThan(moved.playerPosition.y - initial.playerPosition.y, 20)
        XCTAssertEqual(try sight(in: moved).mark, original.mark)

        let thaw = advance(battle, frames: 40) { $0.hud.fieldFreezeRemaining == 0 }
        let stationary = try sight(in: thaw)
        XCTAssertEqual(stationary.mark.id, original.mark.id)
        XCTAssertEqual(stationary.center, thaw.playerPosition)
        XCTAssertGreaterThan(stationary.mark.progress, original.mark.progress)

        battle.step(seconds: frame, movement: Vector2(y: 1))
        let walking = battle.snapshot
        let velocity = (point(walking.playerPosition) - point(thaw.playerPosition)) * (1 / frame)
        let lead = min(0.82, 88 / max(1, velocity.length))
        XCTAssertGreaterThan(velocity.length, 15)
        let predicted = point(walking.playerPosition) + velocity * lead
        XCTAssertEqual((point(try sight(in: walking).center) - predicted).length, 0, accuracy: 1e-8)
    }

    func testThirdPhaseLocksBothCutsOnOnePointAndDamagesTheOverlapOnce() throws {
        let battle = encounter(healthFraction: 0.30)
        let initial = advance(battle) { $0.telegraphs.contains { $0.kind == .hiveReaperSight } }
        let tracking = try sight(in: initial)
        let walk = Vector2(y: 1)
        let locked = advance(battle, movement: walk) { $0.hud.bossCue?.stage == .active && $0.hud.bossCue?.beat == 1 }
        let held = try sight(in: locked)
        XCTAssertEqual(held.mark.id, tracking.mark.id)
        XCTAssertTrue(held.mark.isActive)
        XCTAssertEqual(locked.hud.health, initial.hud.health, accuracy: 1e-8)
        XCTAssertGreaterThan(held.center.y, locked.playerPosition.y)

        battle.step(seconds: 0.10, movement: Vector2(x: -1))
        XCTAssertEqual(try sight(in: battle.snapshot).center, held.center)
        let warned = advance(battle, frames: 40, movement: Vector2(x: -1)) { $0.hud.bossCue?.beat == 2 }
        XCTAssertFalse(warned.telegraphs.contains { $0.id == tracking.mark.id })
        let lanes = warned.telegraphs.filter { mark in
            guard case .lane = mark.shape else { return false }
            return mark.kind == .attack && !mark.isActive
        }
        XCTAssertEqual(lanes.count, 2)
        let expected = [(216.0, 49.0, Double.pi / 2 - 0.25), (191.0, 39.0, .pi / 2 + 0.75)]
        for (lane, dimensions) in zip(lanes, expected) {
            guard case .lane(let start, let finish, let width) = lane.shape else { return XCTFail("Expected a cut") }
            let first = point(start), last = point(finish)
            XCTAssertEqual(((first + last) * 0.5 - point(held.center)).length, 0, accuracy: 1e-8)
            XCTAssertEqual((last - first).length, dimensions.0, accuracy: 1e-8)
            XCTAssertEqual(width, dimensions.1, accuracy: 1e-8)
            XCTAssertEqual(((last - first).normalized() - BattlePoint(angle: dimensions.2)).length, 0, accuracy: 1e-8)
        }

        battle.position = point(held.center)
        battle.immunity = 0
        let health = battle.snapshot.hud.health
        let release = advance(battle) { $0.hud.bossCue?.stage == .active && $0.hud.bossCue?.beat == 2 }
        XCTAssertEqual(release.hud.health, health - 9.2, accuracy: 1e-8)
    }

    private func sight(in snapshot: BattleSnapshot) throws -> (mark: TelegraphState, center: Vector2) {
        let mark = try XCTUnwrap(snapshot.telegraphs.first { $0.kind == .hiveReaperSight })
        guard case .circle(let center, let radius) = mark.shape else { throw TestFailure.missingSightCircle }
        XCTAssertEqual(radius, 25)
        return (mark, center)
    }

    private func point(_ vector: Vector2) -> BattlePoint { BattlePoint(x: vector.x, y: vector.y) }

    private enum TestFailure: Error { case missingSightCircle }

    private func advance(_ battle: Battle, frames: Int = 180, movement: Vector2 = .zero,
                         until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: movement)
        }
        return battle.snapshot
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 785, y: -490)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .reaper, maxHealth: 100_000, speed: 0, radius: 28, damage: 10,
                                      position: BattlePoint(x: 600, y: -490), health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }
}
