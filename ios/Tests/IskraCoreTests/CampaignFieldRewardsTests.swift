import XCTest
@testable import IskraCore

final class CampaignFieldRewardsTests: XCTestCase {
    func testAuthoredCacheScheduleRespectsCapAndSpawnRing() throws {
        var director = CampaignFieldRewards()
        XCTAssertNil(director.cacheOffset(at: 3.99, liveCount: 0, random: { 0 }))
        let first = try XCTUnwrap(director.cacheOffset(at: 4, liveCount: 0, random: { 0 }))
        XCTAssertEqual(first.length, 300, accuracy: 1e-8)
        XCTAssertNil(director.cacheOffset(at: 20, liveCount: 4, random: { 0 }))
        XCTAssertNil(director.cacheOffset(at: 35.99, liveCount: 0, random: { 0 }))
        let far = try XCTUnwrap(director.cacheOffset(at: 36, liveCount: 3, random: { 0.999 }))
        XCTAssertTrue((559...560).contains(far.length))
    }

    func testEliteRosterUsesFirstPlainRustBruteAndSubsequentAffixes() throws {
        var director = CampaignFieldRewards()
        XCTAssertNil(director.eliteSpawn(at: 94.99, on: .rust, random: { 0 }))
        let first = try XCTUnwrap(director.eliteSpawn(at: 95, on: .rust, random: { 0.99 }))
        XCTAssertEqual(first.kind, .brute)
        XCTAssertNil(first.affix)
        XCTAssertEqual(first.healthMultiplier, 9)
        XCTAssertNil(director.eliteSpawn(at: 174.99, on: .rust, random: { 0 }))
        let second = try XCTUnwrap(director.eliteSpawn(at: 175, on: .rust, random: { 0.3 }))
        XCTAssertEqual(second.affix, .overclock)
        XCTAssertEqual(second.healthMultiplier, 7.2, accuracy: 1e-8)
        XCTAssertEqual(second.speedMultiplier, 1.55)

        var hive = CampaignFieldRewards()
        XCTAssertEqual(hive.eliteSpawn(at: 95, on: .hive, random: { 0 })?.kind, .splitter)
        var otherHive = CampaignFieldRewards()
        XCTAssertEqual(otherHive.eliteSpawn(at: 95, on: .hive, random: { 0.99 })?.kind, .spitter)
    }

    func testCacheLootThresholdsAndScrapAmountMatchSource() {
        XCTAssertEqual(CampaignFieldRewards.cacheLoot(random: { 0.36.nextDown }), .repair)
        func scrap(_ value: Double) -> CampaignCacheLoot {
            var rolls = [0.36, value]
            return CampaignFieldRewards.cacheLoot { rolls.removeFirst() }
        }
        XCTAssertEqual(scrap(0), .scrap(3))
        XCTAssertEqual(scrap(0.999), .scrap(8))
        XCTAssertEqual(CampaignFieldRewards.cacheLoot(random: { 0.62 }), .attractor)
        XCTAssertEqual(CampaignFieldRewards.cacheLoot(random: { 0.76 }), .emp)
        XCTAssertEqual(CampaignFieldRewards.cacheLoot(random: { 0.90 }), .freeze)
    }

    func testCachePulseIsConsumedOnceAndHitsOnlyNearbyMachines() throws {
        let battle = Battle(seed: 40, armoryEnabled: true)
        battle.deployBoss(.hammer, campaignEntry: .init(x: 120, y: 0))
        battle.deployEnemy(.brute, at: .init(x: 160, y: 0))
        battle.deployEnemy(.brute, at: .init(x: 600, y: 0))
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.time = battle.units[boss].phaseUntil + 0.1 // Arrival grants temporary immunity.
        let nearby = try XCTUnwrap(battle.units.firstIndex { $0.kind == .brute })
        let far = try XCTUnwrap(battle.units.lastIndex { $0.kind == .brute })
        let original = battle.units.map(\.health)
        battle.drop(.emp, at: .zero, value: 0)
        XCTAssertEqual(battle.snapshot.pickups.first?.kind, .emp)
        battle.gatherLoot(1 / 60)
        XCTAssertTrue(battle.snapshot.pickups.isEmpty)
        XCTAssertEqual(battle.units[boss].health, original[boss] * 0.96, accuracy: 1e-6)
        XCTAssertLessThan(battle.units[nearby].health, original[nearby])
        XCTAssertEqual(battle.units[far].health, original[far])
        let after = battle.units.map(\.health)
        battle.gatherLoot(1 / 60)
        XCTAssertEqual(battle.units.map(\.health), after)
    }

    func testEarlyCacheSweptHitsCanFitEveryEditionWithoutAddingAKill() throws {
        for rarity in [WeaponRarity.rare, .epic, .legendary] {
            let equipped = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 4))
            let loadout = try XCTUnwrap(RobotLoadout(weapons: [equipped]))
            let battle = Battle(seed: 22, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                                startingLoadout: loadout)
            battle.time = 4
            battle.runDirector()
            let cache = try XCTUnwrap(battle.snapshot.fieldCaches.first)
            XCTAssertEqual(cache.health, 6)
            XCTAssertTrue(battle.snapshot.enemies.isEmpty)
            XCTAssertTrue(battle.targets(from: .zero, within: 600).isEmpty)

            let seed = try XCTUnwrap((0..<100_000).lazy.map(UInt64.init).first { seed in
                var random = BattleRandom(seed: seed)
                guard random.next() < 0.36 else { return false }
                return CampaignRewards.rollEdition(from: .cache, roll: random.next()) == rarity
            })
            battle.random = BattleRandom(seed: seed)
            let center = BattlePoint(x: cache.position.x, y: cache.position.y)
            battle.addShot(side: .player, from: center - BattlePoint(x: 28, y: 0), direction: BattlePoint(x: 1, y: 0),
                           speed: 500, damage: 6, life: 1, radius: 3)
            battle.moveShots(0.10)
            battle.reapDestroyedUnits()

            XCTAssertTrue(battle.snapshot.fieldCaches.isEmpty)
            XCTAssertEqual(battle.snapshot.hud.kills, 0)
            XCTAssertEqual(battle.snapshot.editionFinds.first?.source, .cache)
            XCTAssertEqual(battle.snapshot.editionFinds.first?.rarity, rarity)
            XCTAssertEqual(battle.snapshot.editionEvents.first?.position, cache.position)
            XCTAssertEqual(battle.snapshot.pickups.first?.kind, .repair)
        }
    }

    func testEliteDeathIndependentlyRollsSupplyAndLegendaryEdition() throws {
        let equipped = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 4))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [equipped]))
        let battle = Battle(seed: 40, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: loadout)
        battle.time = 95
        battle.runDirector()
        let elite = try XCTUnwrap(battle.units.firstIndex { $0.fieldElite != nil })
        let position = battle.units[elite].position.vector
        let desired = try XCTUnwrap((0..<100_000).lazy.map(UInt64.init).first { seed in
            var random = BattleRandom(seed: seed)
            guard random.next() >= 0.018, random.next() >= 0.0025 else { return false }
            _ = random.next()
            return CampaignRewards.rollEdition(from: .elite, roll: random.next()) == .legendary
        })
        battle.random = BattleRandom(seed: desired)
        battle.damageUnit(at: elite, amount: 10_000)
        battle.reapDestroyedUnits()

        XCTAssertEqual(battle.snapshot.editionFinds.first?.source, .elite)
        XCTAssertEqual(battle.snapshot.editionFinds.first?.rarity, .legendary)
        XCTAssertEqual(battle.snapshot.editionEvents.first?.position, position)
        XCTAssertTrue(battle.snapshot.pickups.contains { $0.kind == .supply && $0.position == position })
        XCTAssertEqual(battle.snapshot.hud.kills, 1)
    }

    func testArmoredEliteShedsItsArmorBelowTheSourceThreshold() throws {
        let battle = Battle(seed: 40, armoryEnabled: true)
        battle.deployEnemy(.brute, at: BattlePoint(x: 120, y: 0),
                           elite: CampaignEliteSpawn(kind: .brute, affix: .armored))
        let initial = try XCTUnwrap(battle.snapshot.enemies.first)
        XCTAssertEqual(initial.radius, EnemyKind.brute.data.radius * 1.4)
        XCTAssertEqual(initial.elite?.armorActive, true)
        battle.damageUnit(at: 0, amount: 100)
        XCTAssertEqual(battle.units[0].health, initial.maxHealth - 100 * 0.7 * 0.55, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.enemies.first?.elite?.armorActive, true)

        battle.damageUnit(at: 0, amount: 350)
        XCTAssertEqual(battle.snapshot.enemies.first?.elite?.armorActive, false)
        XCTAssertEqual(battle.units[0].fieldElite?.speedMultiplier, 1.25)
    }

    func testVolatileEliteTelegraphsBeforeItsDeathBurst() throws {
        let battle = Battle(seed: 40, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: RobotLoadout())
        // The blast reaches the player, but the starter scanner cannot pull the elite's XP in.
        let center = BattlePoint(x: 90, y: 0)
        battle.deployEnemy(.brute, at: center, elite: CampaignEliteSpawn(kind: .brute, affix: .volatile))
        battle.damageUnit(at: 0, amount: 2_000)
        battle.reapDestroyedUnits()

        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.shape == .circle(center: center.vector, radius: 92) })
        XCTAssertFalse(warning.isActive)
        let health = battle.health
        battle.step(seconds: 1, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertEqual(battle.snapshot.hud.elapsed, 1, accuracy: 1e-8)
        XCTAssertEqual(battle.health, health)
        battle.step(seconds: 0.15, movement: .zero)
        XCTAssertLessThan(battle.health, health)
        XCTAssertEqual(battle.snapshot.telegraphs.first { $0.id == warning.id }?.isActive, true)
    }
}
