import XCTest
@testable import IskraCore

final class BossLifecycleTests: XCTestCase {
    func testCampaignArrivalKeepsBossStationaryAndInvulnerableUntilAssembly() throws {
        let battle = makeBattle()
        battle.deployBoss(.hammer)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        let initial = battle.units[boss]
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 1)
        XCTAssertEqual(battle.snapshot.hud.bossTransition?.kind, .arrival)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .bossArrival })

        advance(battle, by: 1.75)
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertEqual(battle.units[boss].health, initial.health)
        XCTAssertEqual(battle.units[boss].position, initial.position)
        XCTAssertNil(battle.snapshot.hud.bossCue)

        advance(battle, by: 0.5)
        XCTAssertNil(battle.snapshot.hud.bossTransition)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .bossArrival })
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertLessThan(battle.units[boss].health, initial.health)
    }

    func testNewPhaseClearsExistingAttackAndProtectsBossForOnePointFourSeconds() throws {
        let battle = makeBattle()
        battle.deployBoss(.hammer)
        advance(battle, by: 2.25)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.nextBossAttack = battle.time
        advance(battle, by: 1.0 / 60)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Таран")

        battle.units[boss].health = battle.units[boss].maxHealth * 0.63
        advance(battle, by: 1.0 / 60)
        let transition = try XCTUnwrap(battle.snapshot.hud.bossTransition)
        XCTAssertEqual(transition.kind, .reconfigure)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 2)
        XCTAssertNil(battle.snapshot.hud.bossCue)
        XCTAssertNil(battle.snapshot.bossPose)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .attack })

        advance(battle, by: 1.37)
        let health = battle.units[boss].health
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertEqual(battle.units[boss].health, health)
        advance(battle, by: 0.05)
        XCTAssertNil(battle.snapshot.hud.bossTransition)
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertLessThan(battle.units[boss].health, health)
    }

    func testCoreUsesItsOwnPhaseBreakpointsAndStillDeploysItsNodes() throws {
        let battle = makeBattle(map: .hive)
        battle.position = BattlePoint(x: 540, y: -140)
        battle.deployBoss(.core, expeditionEntry: BattlePoint(x: -160, y: 0))
        advance(battle, by: 2.25)
        let core = try XCTUnwrap(battle.units.firstIndex { $0.boss == .core })
        battle.units[core].health = battle.units[core].maxHealth * 0.63
        advance(battle, by: 1.0 / 60)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 1)
        battle.units[core].health = battle.units[core].maxHealth * 0.59
        advance(battle, by: 1.0 / 60)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 2)
        advance(battle, by: 1.45)
        battle.units[core].health = battle.units[core].maxHealth * 0.25
        advance(battle, by: 1.0 / 60)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 3)
        XCTAssertEqual(battle.snapshot.hud.bossTransition?.kind, .reconfigure)
        let created = battle.snapshot.coreShieldLinks
        XCTAssertEqual(created.count, 4)
        XCTAssertTrue(created.allSatisfy { $0.nodePosition == $0.hostPosition })

        advance(battle, by: 1.0 / 60)
        let firstOrbitStep = battle.snapshot.coreShieldLinks
        XCTAssertEqual(firstOrbitStep.map(\.id), created.map(\.id))
        for link in firstOrbitStep {
            XCTAssertEqual(hypot(link.nodePosition.x - link.hostPosition.x, link.nodePosition.y - link.hostPosition.y),
                           12, accuracy: 1e-8)
        }

        advance(battle, by: 0.80)
        let deployed = battle.snapshot
        XCTAssertEqual(deployed.hud.bossTransition?.kind, .reconfigure)
        XCTAssertEqual(deployed.coreShieldLinks.count, 4)
        XCTAssertTrue(deployed.coreShieldLinks.allSatisfy {
            hypot($0.nodePosition.x - $0.hostPosition.x, $0.nodePosition.y - $0.hostPosition.y) > 115
        })
        XCTAssertFalse(deployed.telegraphs.contains { $0.kind == .coreRay })

        for index in battle.units.indices where battle.units[index].kind == .coreNode {
            XCTAssertTrue(battle.damageUnit(at: index, amount: 10_000))
        }
        advance(battle, by: 0.45)
        XCTAssertNotNil(battle.snapshot.hud.bossTransition)
        XCTAssertTrue(battle.snapshot.coreShieldLinks.isEmpty)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        advance(battle, by: 0.20)
        XCTAssertNil(battle.snapshot.hud.bossTransition)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Реактор открыт")
    }

    func testActivatingOverdriveBeforeArrivalDoesNotRaiseBossHealth() throws {
        let neutral = makeBattle()
        let boosted = makeBattle()
        boosted.overdriveRemaining = 7
        XCTAssertGreaterThan(boosted.weaponPower, neutral.weaponPower)
        neutral.deployBoss(.hammer)
        boosted.deployBoss(.hammer)
        let original = try XCTUnwrap(neutral.snapshot.enemies.first { $0.boss == .hammer })
        let other = try XCTUnwrap(boosted.snapshot.enemies.first { $0.boss == .hammer })
        XCTAssertEqual(original.maxHealth, other.maxHealth)
    }

    private func makeBattle(map: MapID = .rust) -> Battle {
        Battle(map: map, seed: 348, configuration: .init(bossTimeScale: 20, bossHealthScale: 16, waveIntervalScale: 1_000),
               armoryEnabled: true)
    }

    private func advance(_ battle: Battle, by duration: Double) {
        var remaining = duration
        while remaining > 1e-8 {
            let step = min(remaining, 0.5)
            battle.step(seconds: step, movement: .zero)
            remaining -= step
        }
    }
}
