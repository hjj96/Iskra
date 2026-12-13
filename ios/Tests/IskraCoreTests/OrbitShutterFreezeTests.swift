import XCTest
@testable import IskraCore

final class OrbitShutterFreezeTests: XCTestCase {
    private let frame = 1.0 / 60
    private let safeEdge = 68 - 17 - Battle.playerRadius * 0.7

    func testFrozenSignaturePanelsStaySolidAndKeepTheirRemainingLifetime() throws {
        let battle = encounter()
        let panels = waitForOuterPanels(in: battle)
        let remaining = try XCTUnwrap(panels.first?.activeTimeRemaining)
        let health = battle.snapshot.hud.health

        battle.drop(.freeze, at: battle.position, value: 1.15)
        battle.gatherLoot(frame)
        battle.position = BattlePoint(x: 0, y: safeEdge - 2)
        battle.step(seconds: 0.10, movement: Vector2(y: 1))
        XCTAssertEqual(battle.position.y, safeEdge, accuracy: 1e-8)

        battle.step(seconds: 0.70, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertEqual(signaturePanels(in: battle), panels)
        XCTAssertEqual(battle.snapshot.hud.health, health)

        battle.step(seconds: 0.47, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.fieldFreezeRemaining, 0)
        let resumed = signaturePanels(in: battle)
        XCTAssertEqual(resumed.map(\.id), panels.map(\.id))
        let remainingAfterThaw = try XCTUnwrap(resumed.first?.activeTimeRemaining)
        XCTAssertLessThan(remainingAfterThaw, remaining)
        battle.step(seconds: remainingAfterThaw + frame, movement: .zero)
        XCTAssertTrue(signaturePanels(in: battle).isEmpty)
    }

    func testDashAndOverdriveDoNotBypassSolidSignaturePanels() throws {
        let battle = encounter()
        let panels = waitForOuterPanels(in: battle)
        let remaining = try XCTUnwrap(panels.first?.activeTimeRemaining)
        battle.position = BattlePoint(x: 0, y: safeEdge - 2)
        battle.step(seconds: frame, movement: Vector2(y: 1), dash: true)
        XCTAssertTrue(battle.snapshot.isDashing)
        XCTAssertEqual(battle.position.y, safeEdge, accuracy: 1e-8)

        battle.dashRemaining = 0
        battle.overdriveRemaining = 1
        battle.step(seconds: frame, movement: Vector2(y: 1))
        XCTAssertTrue(battle.snapshot.isOverdriven)
        XCTAssertEqual(battle.position.y, safeEdge, accuracy: 1e-8)
        let active = try XCTUnwrap(signaturePanels(in: battle).first?.activeTimeRemaining)
        XCTAssertEqual(active, remaining - 2 * frame, accuracy: 1e-8)
    }

    private func signaturePanels(in battle: Battle) -> [TelegraphState] {
        battle.snapshot.telegraphs.filter { $0.kind == .shutter && $0.isActive && $0.activeTimeRemaining != nil }
    }

    private func waitForOuterPanels(in battle: Battle) -> [TelegraphState] {
        for _ in 0..<150 {
            let panels = signaturePanels(in: battle)
            if panels.count == 2 { return panels }
            battle.step(seconds: frame, movement: .zero)
        }
        let panels = signaturePanels(in: battle)
        XCTAssertEqual(panels.count, 2)
        return panels
    }

    private func encounter() -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let boss = MapID.orbit.bossDefinition(.dockkeeper)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .dockkeeper, maxHealth: 10_000, speed: 0, radius: boss.radius,
                                      damage: boss.contactDamage, position: BattlePoint(x: -170, y: 0), health: 10_000, shotCooldown: 0)]
        return battle
    }
}
