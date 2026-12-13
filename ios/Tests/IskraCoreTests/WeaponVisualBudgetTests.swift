import XCTest
@testable import IskraCore

final class WeaponVisualBudgetTests: XCTestCase {
    func testBusyFrameKeepsExistingMineWarningAndInterception() throws {
        let battle = Battle(seed: 2, armoryEnabled: true)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        for kind in [WeaponEffectKind.zone, .warning, .shield] {
            battle.emitWeapon(kind, mount, from: .zero, radius: 32, duration: 2)
        }
        for _ in 0..<170 {
            battle.emitWeapon(.shot, mount, from: .zero, radius: 4, duration: 0.4)
        }
        let effects = battle.snapshot.weaponEffects
        XCTAssertEqual(effects.count, 128)
        let render = WeaponVisualBudget.active(effects, at: 0.1)
        XCTAssertEqual(render.count, WeaponVisualBudget.renderLimit)
        XCTAssertEqual(Array(render.prefix(3).map(\.kind)), [.zone, .warning, .shield])
        XCTAssertEqual(render.last?.id, effects.last?.id)
    }

    func testExpiredAndFutureEffectsDoNotConsumeDrawBudget() throws {
        let battle = Battle(seed: 3, armoryEnabled: true)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 1))
        for _ in 0..<40 {
            battle.emitWeapon(.shot, mount, from: .zero, radius: 4, duration: 2)
        }
        for _ in 0..<48 {
            battle.emitWeapon(.expirySpark, mount, from: .zero, radius: 4, duration: 0.02)
            battle.emitWeapon(.warning, mount, from: .zero, radius: 20, duration: 2, visualDelay: 1)
        }
        let active = WeaponVisualBudget.active(battle.snapshot.weaponEffects, at: 0.1)
        XCTAssertTrue(active.allSatisfy { $0.kind == .shot })
        XCTAssertFalse(active.isEmpty)
    }
}
