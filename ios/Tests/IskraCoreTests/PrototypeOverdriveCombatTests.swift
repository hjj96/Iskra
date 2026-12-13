import XCTest
@testable import IskraCore

final class PrototypeOverdriveCombatTests: XCTestCase {
    func testStormStartsFromSkyThenJumpsTwiceWithStaggeredVisuals() {
        let battle = fixture()
        addTarget(1, at: BattlePoint(x: -20, y: 0), to: battle)
        addTarget(2, at: BattlePoint(x: 0, y: 0), to: battle)
        addTarget(3, at: BattlePoint(x: 20, y: 0), to: battle)
        addTarget(4, at: BattlePoint(x: 180, y: 0), to: battle)
        var state = PrototypeOverdriveCombat()
        state.viewport = .init(center: .zero, halfExtent: Vector2(x: 95, y: 80))
        battle.beginPrototypeOverdrive(&state, effect: RobotID.razryad.prototype.overdrive.effect)

        advance(battle, frameCount: 1, state: &state)
        XCTAssertTrue(battle.units.prefix(3).allSatisfy { $0.health < 400 })
        XCTAssertEqual(battle.units[3].health, 400)
        let first = state.visuals(at: battle.visualTime).filter { $0.kind == .lightning }
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.position.y, 360)
        let afterDelay = state.visuals(at: battle.visualTime + 0.06).filter { $0.kind == .lightning }
        XCTAssertEqual(afterDelay.count, 3)
        XCTAssertGreaterThan(afterDelay[1].time, afterDelay[0].time)
        XCTAssertGreaterThan(afterDelay[2].time, afterDelay[1].time)
    }

    func testQuakeFrontExpandsAndDoesNotHitSameUnitTwicePerRing() {
        let battle = fixture()
        addTarget(1, at: BattlePoint(x: 47, y: 0), to: battle)
        addTarget(2, at: BattlePoint(x: 126, y: 0), to: battle)
        addTarget(3, at: BattlePoint(x: 230, y: 0), to: battle)
        var state = PrototypeOverdriveCombat()
        battle.beginPrototypeOverdrive(&state, effect: RobotID.goliath.prototype.overdrive.effect)

        advance(battle, frameCount: 3, state: &state)
        let nearHit = battle.units[0].health
        XCTAssertLessThan(nearHit, 400)
        XCTAssertEqual(battle.units[1].health, 400)
        XCTAssertEqual(state.visuals(at: battle.visualTime).first { $0.kind == .wave }?.radius, 150 * battle.armoryArea)

        advance(battle, frameCount: 28, state: &state)
        XCTAssertEqual(battle.units[0].health, nearHit)
        XCTAssertLessThan(battle.units[1].health, 400)
        XCTAssertEqual(battle.units[2].health, 400)
        XCTAssertGreaterThan(battle.units[0].stun, 0)
    }

    func testFirestormLeavesThreeOrbitingPatchesAndTheirFireOutlastsActivation() {
        let battle = fixture()
        let angle = 4.2 / 60
        let first = BattlePoint(angle: angle) * 95
        addTarget(1, at: first, to: battle)
        var state = PrototypeOverdriveCombat()
        battle.beginPrototypeOverdrive(&state, effect: RobotID.pepel.prototype.overdrive.effect)

        advance(battle, frameCount: 1, state: &state, advanceStatuses: true)
        let fire = state.visuals(at: battle.visualTime).filter { $0.kind == .fire }
        XCTAssertEqual(fire.count, 3)
        XCTAssertTrue(fire.allSatisfy { abs(hypot($0.position.x, $0.position.y) - 95) < 1e-8 })
        XCTAssertTrue(fire.allSatisfy { abs($0.duration - 1.3) < 1e-8 })
        let initialHit = battle.units[0].health
        XCTAssertLessThan(initialHit, 400)
        XCTAssertTrue(battle.snapshot.enemies[0].activeStatuses.contains(.burn))

        battle.overdriveRemaining = 0
        advance(battle, frameCount: 30, state: &state, advanceStatuses: true)
        let burned = battle.units[0].health
        XCTAssertLessThan(burned, initialHit)
        XCTAssertEqual(state.visuals(at: battle.visualTime).filter { $0.kind == .fire }.count, 3)
        advance(battle, frameCount: 60, state: &state, advanceStatuses: true)
        XCTAssertTrue(state.visuals(at: battle.visualTime).isEmpty)
        let afterPatchesExpired = battle.units[0].health
        advance(battle, frameCount: 34, state: &state, advanceStatuses: true)
        XCTAssertLessThan(battle.units[0].health, afterPatchesExpired)
    }

    func testAvatarDialFollowsPlayerAndEndsWithEffect() throws {
        let battle = fixture()
        var state = PrototypeOverdriveCombat()
        battle.beginPrototypeOverdrive(&state, effect: RobotID.omega.prototype.overdrive.effect)
        let first = try XCTUnwrap(state.visuals(at: battle.visualTime).first)
        XCTAssertEqual(first.kind, .timeDial)
        XCTAssertEqual(first.radius, 210)

        battle.position = BattlePoint(x: 60, y: 12)
        advance(battle, frameCount: 12, state: &state)
        let moved = try XCTUnwrap(state.visuals(at: battle.visualTime).first)
        XCTAssertEqual(moved.id, first.id)
        XCTAssertEqual(moved.position, Vector2(x: 60, y: 12))
        XCTAssertEqual(moved.secondaryColorHex, "#ffd6ea")

        battle.overdriveRemaining = 0
        advance(battle, frameCount: 1, state: &state)
        XCTAssertTrue(state.visuals(at: battle.visualTime).isEmpty)
    }

    private func fixture() -> Battle {
        let battle = Battle(seed: 412, startingLoadout: RobotLoadout())
        battle.overdriveRemaining = 8
        return battle
    }

    private func addTarget(_ id: Int, at point: BattlePoint, to battle: Battle) {
        battle.units.append(IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 400, speed: 0,
                                          radius: 8, damage: 0, position: point, health: 400, shotCooldown: 60))
    }

    private func advance(_ battle: Battle, frameCount: Int, state: inout PrototypeOverdriveCombat, advanceStatuses: Bool = false) {
        let dt = 1.0 / 60
        for _ in 0..<frameCount {
            battle.time += dt
            battle.visualTime += dt
            battle.advancePrototypeOverdrive(dt, state: &state)
            if advanceStatuses {
                for index in battle.units.indices where battle.units[index].health > 0 {
                    battle.advanceWeaponStatuses(at: index, dt: dt)
                }
            }
        }
    }
}
