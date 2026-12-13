import XCTest
@testable import IskraCore

final class HiveOrdinaryBossTests: XCTestCase {
    private let frame = 1.0 / 60

    func testFourHiveBossesKeepTheirSignaturesAndUseOrdinaryAttacks() {
        let encounters: [(BossID, String, BattleTelegraphKind)] = [
            (.arachna, "Выброс паутины", .web),
            (.serpent, "Бросок Пожирателя", .attack),
            (.hive, "Спираль", .hiveFire),
            (.reaper, "Косы-бумеранги", .attack),
        ]
        for (boss, ordinaryTitle, kind) in encounters {
            let battle = encounter(boss)
            if boss == .serpent { battle.appendSerpentBody(to: battle.units[0]) }
            var sawSignatureOpening = false
            advance(battle) { snapshot in
                if snapshot.hud.bossCue?.title == ordinaryTitle { return true }
                sawSignatureOpening = sawSignatureOpening || snapshot.hud.bossVulnerable
                return false
            }
            XCTAssertTrue(sawSignatureOpening, boss.rawValue)
            XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == kind }, boss.rawValue)
            switch boss {
            case .arachna:
                XCTAssertEqual(battle.snapshot.webGlobFlights.count, 3)
            case .serpent:
                XCTAssertEqual(battle.snapshot.enemies.filter { $0.serpentBody != nil }.count, 16)
            case .reaper:
                advance(battle) { $0.projectiles.filter { $0.hostileVisual == .reaperScythe }.count == 2 }
            default:
                break
            }
        }
    }

    func testMatronSacrificesEnemiesOnlyDuringItsSignature() throws {
        let ordinary = encounter(.hive)
        ordinary.position = BattlePoint(x: 240, y: 0)
        advance(ordinary) { $0.hud.bossCue?.title == "Спираль" }
        let starts = ordinary.snapshot.telegraphs.compactMap { mark -> Vector2? in
            guard mark.kind == .hiveFire, case .lane(let start, let end, _) = mark.shape else { return nil }
            return Vector2(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        }
        let spot = try XCTUnwrap(starts.min { $0.x < $1.x })
        ordinary.units.append(enemy(at: BattlePoint(x: spot.x, y: spot.y)))
        advance(ordinary) { $0.hud.bossCue?.stage == .active }
        XCTAssertEqual(ordinary.units.first { $0.id == 2 }?.health, 500)

        let signature = encounter(.hive)
        signature.step(seconds: 1, movement: .zero)
        signature.step(seconds: 0.38, movement: .zero)
        signature.units.append(enemy(at: BattlePoint(x: 0, y: 25)))
        advance(signature) { $0.hud.bossCue?.stage == .active }
        XCTAssertEqual(signature.units.first { $0.id == 2 }?.health, 90)
    }

    func testBackRepulsorsTakeTheSignatureDamageWithoutAttachingTheTether() throws {
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .c)))
        let battle = encounter(.arachna, chassis: chassis)
        advance(battle) { $0.hud.bossCue?.stage == .active }
        XCTAssertLessThan(battle.snapshot.hud.health, battle.snapshot.hud.maxHealth)
        XCTAssertNotEqual(battle.snapshot.hud.bossCue?.title, "Робот на нити")
        battle.position = BattlePoint(x: 86, y: 0)
        battle.step(seconds: 0.20, movement: .zero)
        XCTAssertEqual(battle.snapshot.playerPosition.x, 86, accuracy: 1e-8)
    }

    func testPhaseBlinkSeversAnExistingTether() throws {
        var chassis = ChassisBuild()
        chassis.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .b)))
        let battle = encounter(.arachna, chassis: chassis)
        advance(battle) { $0.hud.bossCue?.title == "Робот на нити" }
        battle.step(seconds: frame, movement: Vector2(x: 1), dash: true)
        let landing = battle.snapshot.playerPosition.x
        XCTAssertGreaterThan(landing, 150)
        XCTAssertNotEqual(battle.snapshot.hud.bossCue?.title, "Робот на нити")
        battle.step(seconds: 0.20, movement: .zero)
        XCTAssertEqual(battle.snapshot.playerPosition.x, landing, accuracy: 1e-8)
    }

    private func encounter(_ boss: BossID, chassis: ChassisBuild? = nil) -> Battle {
        let battle = Battle(map: .hive, seed: 39, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingChassis: chassis)
        let spec = MapID.hive.bossDefinition(boss)
        battle.units = [IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 10_000, speed: 0,
                                      radius: spec.radius, damage: spec.contactDamage, position: BattlePoint(x: -160, y: 0),
                                      health: 10_000, shotCooldown: 0)]
        battle.maxHealth = 10_000
        battle.health = battle.maxHealth
        return battle
    }

    private func enemy(at position: BattlePoint) -> IskraCore.Unit {
        IskraCore.Unit(id: 2, kind: .skitter, boss: nil, maxHealth: 500, speed: 0, radius: 8, damage: 0,
                        position: position, health: 500, shotCooldown: 100)
    }

    private func advance(_ battle: Battle, until condition: (BattleSnapshot) -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<900 {
            if condition(battle.snapshot) { return }
            battle.step(seconds: frame, movement: .zero)
        }
        XCTFail("Hive boss did not reach the expected behavior", file: file, line: line)
    }
}
