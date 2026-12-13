import XCTest
@testable import IskraCore

final class OrbitReaperWhirlTests: XCTestCase {
    private struct Volley {
        let tick: Int
        let origin: BattlePoint
        let bossPosition: BattlePoint
        let shells: [ProjectileState]
    }

    private let frame = 1.0 / 60

    func testWhirlResetsTheVolleyTimerButKeepsItsBearingBetweenAttacks() throws {
        let phases = [(stride: 13, count: 11), (stride: 10, count: 14), (stride: 8, count: 17)]
        for (index, phase) in phases.enumerated() {
            let battle = encounter(healthFraction: [1, 0.5, 0.2][index])
            let volleys = captureWhirl(in: battle)
            let first = try XCTUnwrap(volleys.first)
            XCTAssertEqual(volleys.map { $0.tick - first.tick }, (0..<phase.count).map { $0 * phase.stride })
            for (index, volley) in volleys.enumerated() {
                assertVolley(volley, heading: -0.7 * Double(index + 1))
            }
            if index == 1 {
                let next = captureWhirl(in: battle)
                let start = try XCTUnwrap(next.first)
                XCTAssertEqual(next.map { $0.tick - start.tick }, (0..<phase.count).map { $0 * phase.stride })
                assertVolley(start, heading: -0.7 * Double(phase.count + 1))
            }
        }
    }

    func testMovingWhirlFiresFromItsCurrentPositionBeforeTakingTheSourceStride() throws {
        let speed = MapID.orbit.bossDefinition(.reaper).moveSpeed
        let battle = encounter(healthFraction: 1, speed: speed)
        let first = try XCTUnwrap(captureWhirl(in: battle).first)
        let expectedStride = (battle.position - first.origin).normalized() * (92 * 1.14 * 0.45 * frame)
        XCTAssertEqual((first.bossPosition - first.origin - expectedStride).length, 0, accuracy: 1e-8)
        for shell in first.shells {
            let position = BattlePoint(x: shell.position.x, y: shell.position.y)
            let muzzle = position - BattlePoint(angle: shell.heading) * (170 * frame)
            XCTAssertEqual((muzzle - first.origin).length, 0, accuracy: 1e-8)
            XCTAssertEqual(shell.radius, 6, accuracy: 1e-8)
        }
    }

    private func assertVolley(_ volley: Volley, heading: Double) {
        XCTAssertEqual(volley.shells.count, 3)
        for (arm, shell) in volley.shells.enumerated() {
            let ray = BattlePoint(angle: heading - Double(arm) * 2 * .pi / 3)
            XCTAssertEqual((BattlePoint(angle: shell.heading) - ray).length, 0, accuracy: 1e-8)
        }
    }

    private func captureWhirl(in battle: Battle) -> [Volley] {
        var known = Set(battle.snapshot.projectiles.map(\.id))
        var volleys = [Volley]()
        for tick in 0..<1_200 {
            let origin = battle.units[0].position
            battle.step(seconds: frame, movement: .zero)
            let snapshot = battle.snapshot
            let shells = snapshot.projectiles.filter { $0.hostileVisual == .reaperWhirlShell && !known.contains($0.id) }
            if !shells.isEmpty {
                known.formUnion(shells.map(\.id))
                volleys.append(Volley(tick: tick, origin: origin, bossPosition: battle.units[0].position, shells: shells))
            }
            if !volleys.isEmpty, snapshot.hud.bossCue?.stage == .recover { break }
        }
        return volleys
    }

    private func encounter(healthFraction: Double, speed: Double = 0) -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let boss = MapID.orbit.bossDefinition(.reaper)
        battle.position = BattlePoint(x: 700, y: 0)
        battle.maxHealth = 10_000
        battle.health = battle.maxHealth
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .reaper, maxHealth: 10_000, speed: speed, radius: boss.radius,
                                      damage: boss.contactDamage, position: BattlePoint(x: -170, y: 0), health: 10_000 * healthFraction,
                                      shotCooldown: 0)]
        return battle
    }
}
