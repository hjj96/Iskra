import XCTest
@testable import IskraCore

final class HiveTunnelEaterLungeTests: XCTestCase {
    private let frame = 1.0 / 60

    func testOrdinaryLungeKeepsItsLockedHeadingAndSourceAcidCadenceAcrossPhases() throws {
        let freshTrail = Array(stride(from: 1, through: 66, by: 5))
        let continuedTrail = Array(stride(from: 5, through: 65, by: 5))
        for (health, expectedPasses) in [(1.0, [[]]), (0.50, [freshTrail]), (0.30, [freshTrail, continuedTrail])] {
            let battle = encounter(healthFraction: health)
            var previousLaunch = -1
            var knownTrail = Set<Int>()
            for (pass, expectedTrail) in expectedPasses.enumerated() {
                let brace = advance(battle) {
                    $0.bossPose?.variant == .tunnelEaterLunge && $0.bossPose?.stage == .wind && ($0.bossPose?.progress ?? 0) >= 0.8
                }
                let warning = try XCTUnwrap(brace.telegraphs.first { $0.kind == .attack })
                guard case .lane(let start, let end, let width) = warning.shape else {
                    return XCTFail("Expected a locked lunge lane")
                }
                let ray = BattlePoint(x: end.x - start.x, y: end.y - start.y).normalized()
                XCTAssertEqual(width, 48)
                XCTAssertTrue(brace.hud.bossCue?.usesTunnelEaterLungeSound == true)
                let lastLaunch = previousLaunch
                let launched = advance(battle, frames: 40) { snapshot in
                    snapshot.visualEvents.contains { $0.kind == .tunnelEaterLunge && $0.id > lastLaunch }
                }
                let launch = try XCTUnwrap(launched.visualEvents.first { $0.kind == .tunnelEaterLunge && $0.id > lastLaunch })
                previousLaunch = launch.id
                let windDuration = pass == 0 ? 0.80 : 0.55
                let braceProgress = try XCTUnwrap(brace.bossPose?.progress)
                XCTAssertEqual(launched.hud.elapsed - brace.hud.elapsed + braceProgress * windDuration, windDuration, accuracy: 1e-8)
                XCTAssertEqual((BattlePoint(angle: launch.heading) - ray).length, 0, accuracy: 1e-8)
                XCTAssertEqual(launch.radius, 24)
                XCTAssertEqual(launched.bossPose?.stage, .active)
                XCTAssertFalse(launched.telegraphs.contains { $0.id == warning.id })
                XCTAssertFalse(launched.telegraphs.contains { $0.kind == .tunnelEaterAcid && !knownTrail.contains($0.id) })

                // Stand beside the course so trail deposits survive long enough to inspect.
                battle.position = (battle.units[0].position + ray * 100 + ray.perpendicular * 230)
                    .contained(in: Battle.halfArena - Battle.playerRadius)
                var deposited = [Int]()
                for tick in 1...66 {
                    let oldPosition = battle.units[0].position
                    battle.step(seconds: frame, movement: .zero)
                    let fresh = battle.snapshot.telegraphs.filter { $0.kind == .tunnelEaterAcid && !knownTrail.contains($0.id) }
                    for mark in fresh {
                        knownTrail.insert(mark.id)
                        XCTAssertEqual(mark.shape, .circle(center: oldPosition.vector, radius: 14))
                        XCTAssertTrue(mark.isActive)
                        deposited.append(tick)
                    }
                }
                XCTAssertEqual(deposited, expectedTrail)
                if pass + 1 < expectedPasses.count {
                    XCTAssertEqual(battle.snapshot.bossPose?.stage, .wind)
                    XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
                }
            }
            XCTAssertEqual(battle.snapshot.bossPose?.stage, .recover)
            XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        }
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 785, y: -490)
        battle.maxHealth = 10_000
        battle.health = battle.maxHealth
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .serpent, maxHealth: 100_000, speed: 0, radius: 24,
                                      damage: 20, position: BattlePoint(x: 440, y: -490),
                                      health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }

    private func advance(_ battle: Battle, frames: Int = 400, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
