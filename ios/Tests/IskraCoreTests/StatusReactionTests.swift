import XCTest
@testable import IskraCore

final class StatusReactionTests: XCTestCase {
    func testAllSixReactionsPublishStableDiscoveryKeysAndRealImpactAnchors() {
        let battle = Battle(seed: 55)
        battle.units = (0..<6).map { enemy($0, x: -850 + Double($0) * 340) }
        battle.applyStatusChill(0.3, frost: 100, to: 0)
        battle.applyBurn(6, to: 0)
        battle.applyBurn(6, to: 1)
        battle.applyStatusShock(0.3, to: 1)
        battle.applyCorrosion(0.2, to: 2)
        battle.applyBurn(6, to: 2)
        battle.applyStatusChill(0.3, to: 3)
        battle.applyStatusShock(0.3, to: 3)
        battle.applyCorrosion(0.2, to: 4)
        battle.applyStatusChill(0.3, frost: 50, to: 4)
        battle.applyCorrosion(0.2, to: 5)
        battle.applyStatusShock(0.3, to: 5)

        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.statusReactions.map(\.reaction), StatusReaction.allCases)
        XCTAssertEqual(snapshot.discoveredStatusReactions, Set(StatusReaction.allCases))
        XCTAssertEqual(snapshot.statusReactions.map(\.origin), battle.units.map { $0.position.vector })
        XCTAssertEqual(snapshot.statusReactions.map(\.impactTime), Array(repeating: battle.visualTime, count: 6))
        for kind in StatusReaction.allCases { XCTAssertEqual(StatusReaction(discoveryKey: kind.discoveryKey), kind) }
        XCTAssertEqual(StatusReaction.superconductor.discoveryKey, "reaction.super")
        battle.visualTime = 3
        XCTAssertTrue(battle.snapshot.statusReactions.isEmpty)
        XCTAssertEqual(battle.snapshot.discoveredStatusReactions.count, 6)
    }

    func testThermoshockConsumesBurnAndFreezeAndUsesSourceOrdinaryDamageShares() {
        let battle = Battle(seed: 55)
        battle.units = [enemy(601, x: 0), enemy(602, x: 55), enemy(603, x: 90)]
        battle.applyBurn(10, to: 0)
        battle.applyStatusChill(0.3, frost: 50, to: 0)
        XCTAssertEqual(battle.statusReactionEvents.map(\.reaction), [.thermo])
        XCTAssertEqual(battle.statusReactionEvents.first?.radius, 56)
        XCTAssertEqual(battle.statusReactionEvents.first?.targetPoints, [Vector2(x: 55, y: 0)])
        XCTAssertNil(battle.units[0].burn)
        XCTAssertEqual(battle.units[0].frost, 0)
        XCTAssertEqual(battle.units[0].freezeUntil, 0)
        XCTAssertEqual(battle.units[0].chilledUntil, 0.3, accuracy: 1e-8)
        XCTAssertEqual(battle.units.map(\.health), [700, 900, 1_000])
    }

    func testBossChillIsEnoughToReactAndShockDoesNotImmobilizeIt() {
        let battle = Battle(seed: 55)
        var boss = enemy(601, x: 0)
        boss = IskraCore.Unit(id: boss.id, kind: nil, boss: .hammer, maxHealth: 1_000,
                             speed: 0, radius: 25, damage: 0, position: boss.position, health: 1_000, shotCooldown: 30)
        battle.units = [boss, enemy(602, x: 240)]
        battle.applyStatusChill(0.3, frost: 0, to: 0)
        battle.applyBurn(8, to: 0)
        XCTAssertEqual(battle.units[0].health, 1_000 - 40 * battle.weaponPower * 1.5, accuracy: 1e-8)
        XCTAssertEqual(battle.statusReactionEvents.first?.reaction, .thermo)
        battle.applyStatusShock(1.0, to: 0)
        XCTAssertEqual(battle.units[0].stun, 0)
        XCTAssertTrue(battle.snapshot.enemies[0].activeStatuses.contains(.shock))
        battle.applyStatusChill(0.3, frost: 0, to: 1)
        battle.applyBurn(8, to: 1)
        XCTAssertEqual(battle.statusReactionEvents.count, 1)
        XCTAssertTrue(battle.snapshot.enemies[1].activeStatuses.isSuperset(of: [.burn, .chill]))
    }

    func testAllReactionTypesSharePerVictimCooldownAndCaptionsUsePerKindThrottle() {
        let battle = Battle(seed: 55)
        battle.units = [enemy(601, x: -750), enemy(602, x: -250), enemy(603, x: 250), enemy(604, x: 750)]
        battle.units[1].fieldElite = CampaignEliteRuntime(affix: .volatile, isLieutenant: false)
        battle.units[2].fieldElite = CampaignEliteRuntime(affix: .volatile, isLieutenant: true)
        battle.units[3] = IskraCore.Unit(id: 604, kind: nil, boss: .hammer, maxHealth: 1_000, speed: 0,
                                      radius: 25, damage: 0, position: BattlePoint(x: 750, y: 0), health: 1_000, shotCooldown: 30)
        for index in battle.units.indices {
            battle.applyBurn(9, to: index)
            battle.applyStatusShock(0.3, to: index)
        }
        XCTAssertEqual(battle.statusReactionEvents.map(\.showsCaption), [true, false, false, false])
        func tryShort(_ index: Int, at time: Double) {
            battle.time = time
            battle.visualTime = time
            battle.applyCorrosion(0.2, to: index, fromReaction: true)
            battle.applyStatusShock(0.3, to: index)
        }
        tryShort(0, at: 0.59)
        XCTAssertFalse(battle.discoveredStatusReactions.contains(.short))
        tryShort(0, at: 0.6)
        XCTAssertTrue(battle.statusReactionEvents.contains { $0.reaction == .short && $0.origin.x == -750 })
        tryShort(1, at: 0.99)
        XCTAssertFalse(battle.statusReactionEvents.contains { $0.reaction == .short && $0.origin.x == -250 })
        tryShort(1, at: 1)
        XCTAssertTrue(battle.statusReactionEvents.contains { $0.reaction == .short && $0.origin.x == -250 })
        for index in [2, 3] { tryShort(index, at: 1.99) }
        XCTAssertFalse(battle.statusReactionEvents.contains { $0.reaction == .short && $0.origin.x > 0 })
        for index in [2, 3] { tryShort(index, at: 2) }
        XCTAssertEqual(battle.statusReactionEvents.filter { $0.reaction == .short && $0.origin.x > 0 }.count, 2)
    }

    func testPlasmaTakesFourNearbyTargetsAndItsPropagatedBurnCannotReact() throws {
        let battle = Battle(seed: 55)
        battle.units = [enemy(601, x: 0)] + (1...6).map { enemy(601 + $0, x: Double($0) * 15) }
        battle.applyStatusChill(0.4, frost: 100, to: 1)
        battle.applyBurn(8, to: 0)
        battle.applyStatusShock(0.3, to: 0)
        let pulse = try XCTUnwrap(battle.statusReactionEvents.first)
        XCTAssertEqual(pulse.reaction, .plasma)
        XCTAssertEqual(pulse.targetPoints.count, 4)
        XCTAssertEqual(battle.units[0].burn?.until, 0.5)
        XCTAssertTrue(battle.snapshot.enemies[1].activeStatuses.isSuperset(of: [.burn, .frozen]))
        XCTAssertTrue(battle.units[5...6].allSatisfy { $0.burn == nil && $0.health == 1_000 })
        XCTAssertEqual(battle.discoveredStatusReactions, [.plasma])
    }

    func testSuperconductorPrefersChilledTargetsAndDoesNotCascadeOtherReactions() throws {
        let battle = Battle(seed: 55)
        battle.units = [enemy(601, x: 0), enemy(602, x: 50), enemy(603, x: 60), enemy(604, x: 78),
                        enemy(605, x: 92), enemy(606, x: 110), enemy(607, x: 132)]
        battle.applyStatusChill(0.3, to: 0)
        battle.applyStatusChill(0.3, frost: 60, to: 2)
        battle.applyBurn(8, to: 2, fromReaction: true)
        // Propagated frost must not consume this fire, even on a newly frozen target.
        battle.applyStatusShock(0.3, to: 0)
        let pulse = try XCTUnwrap(battle.statusReactionEvents.first)
        XCTAssertEqual(pulse.reaction, .superconductor)
        XCTAssertEqual(pulse.targetPoints.count, 5)
        XCTAssertEqual(pulse.targetPoints.first, Vector2(x: 60, y: 0))
        XCTAssertEqual(Set(pulse.targetPoints.map(\.x)).count, 5)
        XCTAssertTrue(battle.snapshot.enemies[2].activeStatuses.isSuperset(of: [.burn, .chill, .frozen]))
        XCTAssertEqual(battle.discoveredStatusReactions, [.superconductor])
    }

    func testThermitePoolCapAndTimedTicksDoNotTriggerNewReactions() throws {
        let battle = Battle(seed: 55)
        battle.units = (0..<13).map { enemy($0, x: Double($0 % 5) * 130, y: Double($0 / 5) * 130) }
        for index in battle.units.indices {
            battle.applyCorrosion(0.2, to: index)
            battle.applyBurn(8, to: index)
        }
        XCTAssertEqual(battle.reactionCombat.pools.count, 12)
        XCTAssertEqual(battle.statusReactionEvents.count, 13)
        XCTAssertEqual(battle.statusReactionEvents.filter { $0.poolRadius == 34 && $0.poolDuration == 2.4 }.count, 12)
        XCTAssertEqual(battle.statusReactionEvents.filter(\.showsCaption).count, 1)
        battle.units.append(enemy(999, x: 32))
        let neighbor = battle.units.count - 1
        battle.applyStatusChill(0.3, frost: 100, to: neighbor)
        battle.advanceStatusReactionPools()
        let first = battle.units[neighbor].health
        XCTAssertLessThan(first, 1_000)
        XCTAssertTrue(battle.snapshot.enemies[neighbor].activeStatuses.isSuperset(of: [.burn, .corrode, .frozen]))
        battle.time = 0.29
        battle.advanceStatusReactionPools()
        XCTAssertEqual(battle.units[neighbor].health, first)
        battle.time = 0.3
        battle.advanceStatusReactionPools()
        XCTAssertLessThan(battle.units[neighbor].health, first)
        XCTAssertEqual(battle.discoveredStatusReactions, [.thermite])
    }

    func testAnAbsorbedProjectileCannotTriggerSecondaryStatuses() throws {
        let battle = Battle(seed: 55)
        battle.units = [enemy(601, x: 50)]
        battle.units[0].variant = EnemyVariantRuntime(.shield, maxHealth: 1_000, cooldown: 0)
        battle.applyStatusChill(0.3, frost: 100, to: 0)
        let flamer = try XCTUnwrap(EquippedWeapon(weapon: .flamer, slot: .armL))
        let point = battle.units[0].position
        var shot = Shot(id: 100, side: .player, velocity: .zero, radius: 4, damage: 10, position: point,
                        remaining: 0, hitsLeft: 0, armory: WeaponFlight(mount: flamer, style: .bolt, burn: 10, corrosion: 0.2))
        _ = battle.resolveWeaponImpact(&shot, at: point, enemy: 0)
        XCTAssertEqual(battle.units[0].health, 1_000)
        XCTAssertNil(battle.units[0].burn)
        XCTAssertEqual(battle.units[0].corrosionUntil, 0)
        XCTAssertTrue(battle.discoveredStatusReactions.isEmpty)
    }

    private func enemy(_ id: Int, x: Double, y: Double = 0) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 1_000, speed: 0, radius: 10, damage: 0,
                       position: BattlePoint(x: x, y: y), health: 1_000, shotCooldown: 30)
    }
}
