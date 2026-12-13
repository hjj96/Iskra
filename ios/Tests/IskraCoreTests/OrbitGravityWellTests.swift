import XCTest
@testable import IskraCore

final class OrbitGravityWellTests: XCTestCase {
    func testSupplyFreezePausesGravityWellPullAndLifetimeUntilThaw() throws {
        let frame = 1.0 / 60
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let boss = MapID.orbit.bossDefinition(.arachna)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .arachna, maxHealth: 10_000, speed: 0,
                                      radius: boss.radius, damage: boss.contactDamage, position: BattlePoint(x: -170, y: 0),
                                      health: 10_000, shotCooldown: 0)]

        var warning: TelegraphState?
        for _ in 0..<150 {
            if let well = battle.snapshot.telegraphs.first(where: { $0.kind == .gravityWell && $0.isActive }) {
                warning = well
                break
            }
            battle.step(seconds: frame, movement: .zero)
        }
        let well = try XCTUnwrap(warning)
        guard case .circle(let center, _) = well.shape else { return XCTFail("Expected a circular gravity well") }
        battle.position = BattlePoint(x: center.x + 75, y: center.y)

        // A personal freeze on the boss and the global field freeze use separate clocks.
        battle.units[0].freezeUntil = battle.time + 0.3
        let xBeforePull = battle.position.x
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.position.x, xBeforePull - 43 * frame, accuracy: 1e-8)

        battle.drop(.freeze, at: battle.position, value: 1.65)
        battle.gatherLoot(frame)
        let held = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == well.id })
        let heldTime = try XCTUnwrap(held.activeTimeRemaining)
        let heldPosition = battle.position
        XCTAssertLessThan(heldTime, 1.26)
        battle.step(seconds: 0.7, movement: .zero)
        battle.step(seconds: 0.7, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertEqual(battle.snapshot.telegraphs.first { $0.id == well.id }, held)
        XCTAssertEqual(battle.position, heldPosition)

        battle.step(seconds: 0.4, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.fieldFreezeRemaining, 0)
        let resumedTime = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == well.id }?.activeTimeRemaining)
        XCTAssertLessThan(resumedTime, heldTime)
        XCTAssertLessThan(battle.position.x, heldPosition.x)
        let halfIntervalBeforeExpiry = (resumedTime - frame) / 2
        battle.step(seconds: halfIntervalBeforeExpiry, movement: .zero)
        battle.step(seconds: halfIntervalBeforeExpiry, movement: .zero)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.id == well.id })
        battle.step(seconds: frame * 2, movement: .zero)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == well.id })
    }
}
