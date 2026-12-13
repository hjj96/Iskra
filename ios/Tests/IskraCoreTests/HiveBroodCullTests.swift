import XCTest
@testable import IskraCore

final class HiveBroodCullTests: XCTestCase {
    private let frame = 1.0 / 60

    func testCullReportsOnlyTheFirstTenDamageableAlliesAndRetainsDefeatedPositions() throws {
        let battle = encounter(healthFraction: 1)
        let warning = try XCTUnwrap(advance(battle) { $0.hud.bossCue?.stage == .wind }.telegraphs.first { $0.kind == .attack })
        guard case .circle(let center, let radius) = warning.shape else { return XCTFail("Expected a culling circle") }
        let point = BattlePoint(x: center.x, y: center.y)
        battle.position = BattlePoint(x: 785, y: 330)

        var phased = enemy(id: 700, at: point)
        phased.phaseUntil = battle.time + 5
        var elite = enemy(id: 701, at: point)
        elite.fieldElite = CampaignEliteRuntime(affix: .armored)
        var lieutenant = enemy(id: 702, at: point)
        lieutenant.fieldElite = CampaignEliteRuntime(affix: nil, isLieutenant: true)
        var cache = enemy(id: 703, at: point)
        cache.isFieldCache = true
        var segment = enemy(id: 704, at: point)
        segment.serpentJoint = SerpentJoint(parent: 999, previous: 999, index: 0)
        let protected = [phased, elite, lieutenant, cache, segment,
                         enemy(id: 705, kind: .nest, at: point)]
        battle.units.append(contentsOf: protected)

        var victims = (0..<12).map { offset in
            enemy(id: 800 + offset, at: point + BattlePoint(x: Double(offset) * 2, y: 0), radius: 8 + Double(offset) * 0.25)
        }
        victims[0].health = 20
        battle.units.append(contentsOf: victims)

        let released = advance(battle) { $0.hiveBroodCullPulse != nil }
        let pulse = try XCTUnwrap(released.hiveBroodCullPulse)
        XCTAssertEqual(pulse.id, warning.id)
        XCTAssertEqual(pulse.center, center)
        XCTAssertEqual(pulse.radius, radius)
        XCTAssertEqual(pulse.startedAt, released.visualTime)
        XCTAssertEqual(pulse.impacts.map(\.id), victims.prefix(10).map(\.id))
        XCTAssertEqual(pulse.impacts.map(\.position), victims.prefix(10).map { $0.position.vector })
        XCTAssertEqual(pulse.impacts.map(\.radius), victims.prefix(10).map(\.radius))

        XCTAssertFalse(battle.units.contains { $0.id == victims[0].id })
        for victim in victims.dropFirst().prefix(9) {
            let survivor = try XCTUnwrap(battle.units.first { $0.id == victim.id })
            XCTAssertEqual(survivor.health, 18, accuracy: 1e-8)
        }
        for unaffected in protected + Array(victims.suffix(2)) {
            XCTAssertEqual(battle.units.first { $0.id == unaffected.id }?.health, unaffected.health)
        }
    }

    func testEmptyFirstBeatLeavesNoPulseAndSecondBeatUsesItsOwnCircle() throws {
        let battle = encounter(healthFraction: 0.50)
        let first = advance(battle) { $0.hud.bossCue?.stage == .wind && $0.hud.bossCue?.beat == 1 }
        let firstWarning = try XCTUnwrap(first.telegraphs.first { $0.kind == .attack })
        guard case .circle(let center, _) = firstWarning.shape else { return XCTFail("Expected the first culling circle") }
        let victim = enemy(id: 800, at: BattlePoint(x: center.x - 130, y: center.y))
        battle.units.append(victim)
        battle.position = BattlePoint(x: 785, y: 330)

        let emptyBeat = advance(battle) { $0.hud.bossCue?.stage == .active && $0.hud.bossCue?.beat == 1 }
        XCTAssertNil(emptyBeat.hiveBroodCullPulse)
        XCTAssertEqual(battle.units.first { $0.id == victim.id }?.health, 100)
        let second = advance(battle) { $0.hud.bossCue?.stage == .wind && $0.hud.bossCue?.beat == 2 }
        let secondWarning = try XCTUnwrap(second.telegraphs.first { $0.kind == .attack })
        guard case .circle(let alternate, let radius) = secondWarning.shape else { return XCTFail("Expected the second culling circle") }
        XCTAssertNotEqual(alternate, center)

        let struck = advance(battle) { $0.hiveBroodCullPulse != nil }
        let pulse = try XCTUnwrap(struck.hiveBroodCullPulse)
        XCTAssertEqual(pulse.id, secondWarning.id)
        XCTAssertEqual(pulse.center, alternate)
        XCTAssertEqual(pulse.radius, radius)
        XCTAssertEqual(pulse.impacts.map(\.id), [victim.id])
        battle.step(seconds: pulse.textDuration + frame, movement: .zero)
        XCTAssertNil(battle.snapshot.hiveBroodCullPulse)
    }

    private func enemy(id: Int, kind: EnemyKind = .skitter, at position: BattlePoint, radius: Double = 9) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 100, speed: 0, radius: radius, damage: 0,
                       position: position, health: 100, shotCooldown: 99)
    }

    private func encounter(healthFraction: Double) -> Battle {
        let battle = Battle(map: .hive, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.position = BattlePoint(x: 785, y: -490)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: .hive, maxHealth: 100_000, speed: 0, radius: 42, damage: 16,
                                      position: BattlePoint(x: 600, y: -490), health: 100_000 * healthFraction, shotCooldown: 0)]
        return battle
    }

    private func advance(_ battle: Battle, frames: Int = 180, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
