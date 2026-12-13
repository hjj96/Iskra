import XCTest
@testable import IskraCore

final class EnemyVariantTests: XCTestCase {
    private let frame = 1.0 / 60

    func testChanceStartsAfterNinetySecondsAndScalesAfterTheBaseCap() {
        XCTAssertEqual(EnemyVariant.chance(elapsed: 89, alert: 5), 0)
        XCTAssertEqual(EnemyVariant.chance(elapsed: 90, alert: 5), 0)
        XCTAssertEqual(EnemyVariant.chance(elapsed: 120, alert: 1), 0.0075, accuracy: 1e-10)
        XCTAssertEqual(EnemyVariant.chance(elapsed: 1_200, alert: 4), 0.385, accuracy: 1e-10)
    }

    func testMapWeightsAndDefaultSpillwayPoolFollowSourceOrder() {
        XCTAssertEqual(EnemyVariant.weights(on: .rust).map(\.0), [.volatile, .shield, .ice, .acid, .blink])
        XCTAssertEqual(EnemyVariant.weights(on: .rust).map(\.1), [3, 3, 1.5, 1, 1])
        XCTAssertEqual(EnemyVariant.weights(on: .neon).map(\.0), [.blink, .ice, .shield, .volatile, .acid])
        XCTAssertEqual(EnemyVariant.weights(on: .neon).map(\.1), [3, 3, 1.5, 1, 1])
        XCTAssertEqual(EnemyVariant.weights(on: .hive).map(\.0), [.acid, .volatile, .blink, .shield, .ice])
        XCTAssertEqual(EnemyVariant.weights(on: .hive).map(\.1), [3, 2.5, 1.5, 1, 1])
        XCTAssertEqual(EnemyVariant.weights(on: .cryo).map(\.0), [.ice, .shield, .volatile, .blink, .acid])
        XCTAssertEqual(EnemyVariant.weights(on: .cryo).map(\.1), [3.5, 2.5, 1.5, 1, 0.5])
        XCTAssertEqual(EnemyVariant.weights(on: .orbit).map(\.0), [.blink, .volatile, .shield, .ice, .acid])
        XCTAssertEqual(EnemyVariant.weights(on: .orbit).map(\.1), [3, 2.5, 2, 1, 1])
        XCTAssertEqual(EnemyVariant.weights(on: .spillway).map(\.0), EnemyVariant.weights(on: .rust).map(\.0))
        var rolls = [0.1, 0.5]
        XCTAssertEqual(EnemyVariant.roll(for: .gunner, map: .orbit, elapsed: 1_200, alert: 1, eligible: true,
                                         random: { rolls.removeFirst() }), .volatile)
    }

    func testSeededCampaignAndOperationsSpawnsUseVariantsAndRespectTheExclusions() {
        for operation in [nil, OperationID.beacon] {
            let left = Battle(seed: 55, startingOperation: operation)
            let right = Battle(seed: 55, startingOperation: operation)
            for battle in [left, right] {
                battle.time = 90
                battle.deployEnemy(.skitter, at: .zero)
                XCTAssertNil(battle.units.last?.variant)
                battle.time = 1_200
                for _ in 0..<32 { battle.deployEnemy(.skitter, at: .zero) }
                for _ in 0..<12 {
                    battle.deployEnemy(.brute, at: .zero, allowsVariant: false)
                    battle.deployEnemy(.gunner, at: .zero, elite: CampaignEliteSpawn(kind: .gunner, affix: .volatile))
                    battle.deployEnemy(.wingdrone, at: .zero)
                }
            }
            XCTAssertTrue(left.units.prefix(33).contains { $0.variant != nil })
            XCTAssertTrue(left.units.dropFirst(33).allSatisfy { $0.variant == nil })
            XCTAssertEqual(left.snapshot.enemies.map(\.variant), right.snapshot.enemies.map(\.variant))
        }

        let sandbox = Battle(seed: 55, sandbox: true)
        sandbox.time = 1_200
        for _ in 0..<32 { sandbox.deployEnemy(.gunner, at: .zero) }
        XCTAssertTrue(sandbox.units.allSatisfy { $0.variant == nil })
    }

    func testVariantEligibilityIsLimitedToSevenOriginalFamilies() {
        let eligible: [EnemyKind] = [.skitter, .brute, .mini, .charger, .gunner, .splitter, .spitter]
        let excluded: [EnemyKind] = [.swarm, .drone, .shielder, .egg, .blinker, .saucer, .eater, .nest, .coreNode, .medic, .wingdrone]
        XCTAssertTrue(eligible.allSatisfy(EnemyVariant.canAppear))
        XCTAssertTrue(excluded.allSatisfy { !EnemyVariant.canAppear(on: $0) })
    }

    func testShieldAbsorbsBeforeHullAndHalvesOnlyTheBreakingHitOverflow() throws {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, at: 180, variant: .shield)]
        battle.damageUnit(at: 0, amount: 25)
        XCTAssertEqual(battle.units[0].health, 100)
        XCTAssertEqual(try XCTUnwrap(battle.snapshot.enemies.first?.variant?.shieldFraction), 51.0 / 76, accuracy: 1e-8)
        XCTAssertTrue(battle.snapshot.enemies.first?.variant?.isShieldFlashing == true)
        battle.damageUnit(at: 0, amount: 61)
        XCTAssertEqual(battle.units[0].health, 95)
        XCTAssertEqual(battle.snapshot.enemies.first?.variant?.shieldFraction, 0)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .variantShield })
        battle.damageUnit(at: 0, amount: 10)
        XCTAssertEqual(battle.units[0].health, 85)
    }

    func testAWorldPressCanBreakTheShieldWithoutKillingTheMachine() {
        let battle = Battle(seed: 2)
        var target = enemy(100, at: 0, variant: .shield)
        target.position = BattlePoint(x: 0, y: 188)
        battle.units = [target]
        battle.time = 1.48
        battle.moveUnits(frame)
        XCTAssertEqual(battle.units[0].health, 85.5, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.enemies.first?.variant?.shieldFraction, 0)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .variantShield })
    }

    func testFrostTimingRespectsVisibilityAndARealHitSlowsMovement() throws {
        var variant = EnemyVariantRuntime(.ice, maxHealth: 100, cooldown: 0.02)
        XCTAssertNil(variant.action(dt: 0.02, distance: 300, visible: false, random: { 0 }))
        XCTAssertEqual(variant.cooldown, 0.5)
        XCTAssertEqual(variant.action(dt: 0.5, distance: 360, visible: true, random: { 0.6 }), .frostShot)
        XCTAssertEqual(variant.cooldown, 3.2, accuracy: 1e-8)

        let offscreen = Battle(seed: 2)
        offscreen.units = [enemy(100, at: 100, variant: .ice)]
        offscreen.advanceEnemyVariant(at: 0, dt: frame, viewport: .init(center: .zero, halfExtent: Vector2(x: 80, y: 80)))
        XCTAssertFalse(offscreen.snapshot.projectiles.contains { $0.isVariantFrost })
        XCTAssertEqual(offscreen.units[0].variant?.cooldown, 0.5)

        let battle = Battle(seed: 2)
        battle.units = [enemy(100, at: 100, variant: .ice)]
        let startingHealth = battle.health
        advance(battle)
        let shot = try XCTUnwrap(battle.snapshot.projectiles.first { $0.isVariantFrost })
        XCTAssertEqual(shot.radius, 6)
        XCTAssertEqual(shot.position.x, 100 - 190 * frame, accuracy: 1e-8)
        advance(battle, steps: 30)
        XCTAssertEqual(battle.health, startingHealth - 12, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.isVariantFrost })
        let from = battle.position.x
        let expected = battle.undilatedWalkingSpeed * frame
        battle.step(seconds: frame, movement: Vector2(x: 1))
        XCTAssertEqual(battle.position.x - from, expected * 0.6, accuracy: 1e-8)
        battle.time += 1.6
        let after = battle.position.x
        battle.step(seconds: frame, movement: Vector2(x: 1))
        XCTAssertEqual(battle.position.x - after, expected, accuracy: 1e-8)
    }

    func testBlinkJumpsTowardThePilotAndWaitsForFreezeToEnd() {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, at: 220, variant: .blink)]
        battle.units[0].freezeUntil = 0.3
        advance(battle, steps: 17)
        XCTAssertEqual(battle.units[0].position.x, 220)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .variantBlink })
        advance(battle, steps: 2)
        XCTAssertEqual(battle.units[0].position.x, 90)
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .variantBlink }.count, 3)
        XCTAssertTrue((2.2...3.4).contains(battle.units[0].variant?.cooldown ?? 0))
    }

    func testAcidDeathCreatesADamagingPoolAndAwardsVariantExperience() throws {
        let battle = Battle(seed: 2)
        battle.units = [enemy(100, at: 10, variant: .acid)]
        let startingHealth = battle.health
        battle.damageUnit(at: 0, amount: 200)
        battle.reapDestroyedUnits()
        let pool = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .variantAcid })
        XCTAssertTrue(pool.isActive)
        XCTAssertEqual(pool.shape, .circle(center: Vector2(x: 10, y: 0), radius: 36))
        XCTAssertEqual(battle.loot.first { $0.kind == .experience }?.value, 1.6)
        advance(battle)
        XCTAssertEqual(battle.health, startingHealth - 12, accuracy: 1e-8)
        battle.position = BattlePoint(x: 55, y: 0)
        advance(battle, steps: 200)
        XCTAssertEqual(battle.health, startingHealth - 12, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .variantAcid })
    }

    func testVolatileDeathWarnsThenDamagesThePilotAndItsOwnNearbyMachinesOnce() throws {
        let battle = Battle(seed: 2)
        let startingHealth = battle.health
        battle.units = [enemy(100, at: 40, variant: .volatile), enemy(101, at: 60), enemy(102, at: 160)]
        battle.damageUnit(at: 0, amount: 200)
        battle.reapDestroyedUnits()
        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .variantVolatile })
        XCTAssertFalse(warning.isActive)
        XCTAssertEqual(warning.shape, .circle(center: Vector2(x: 40, y: 0), radius: 60))
        advance(battle, steps: 32)
        XCTAssertEqual(battle.health, startingHealth)
        XCTAssertEqual(battle.units.map(\.health), [100, 100])
        advance(battle)
        XCTAssertEqual(battle.health, startingHealth - 32, accuracy: 1e-8)
        XCTAssertEqual(battle.units.map(\.health), [47, 100])
        XCTAssertGreaterThan(battle.units[0].impulse.x, 0)
        advance(battle, steps: 24)
        XCTAssertEqual(battle.units.map(\.health), [47, 100])
        XCTAssertGreaterThan(battle.units[0].position.x, 60)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .variantVolatile })
    }

    private func advance(_ battle: Battle, steps: Int = 1) {
        for _ in 0..<steps {
            battle.time += frame
            battle.moveUnits(frame)
            battle.moveShots(frame)
        }
    }

    private func enemy(_ id: Int, at x: Double, variant: EnemyVariant? = nil) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 9, damage: 20,
                       position: BattlePoint(x: x, y: 0), health: 100, shotCooldown: 10,
                       variant: variant.map { EnemyVariantRuntime($0, maxHealth: 100, cooldown: 0) })
    }
}
