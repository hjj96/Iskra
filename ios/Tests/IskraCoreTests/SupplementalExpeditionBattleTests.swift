@testable import IskraCore
import XCTest

final class SupplementalExpeditionBattleTests: XCTestCase {
    private let frame = 1.0 / 60
    private let tuning = BattleConfiguration(bossTimeScale: 0.02, bossHealthScale: 0.30, waveIntervalScale: 1_000)

    func testExpeditionLaunchUsesTheSelectedStockPrototypeAndPilotBonuses() throws {
        let robot = RobotID.osa
        let imported = RobotID.iskra.prototype.startingLoadout(roll: 0)
        let bonuses = PermanentBonuses(upgrades: [.hp: 2])
        let battle = Battle(map: .hive, robot: robot, seed: 30, startingLoadout: imported, sandbox: true,
                            permanentUpgrades: bonuses, startingChassis: ChassisBuild(robot: .iskra),
                            startingPracticeScenario: .crossfire, startingOperation: .distributor,
                            startingCampaignProtocol: .reserve, unlockedCampaignProtocols: [.reserve],
                            startingAbilityTrial: .boomerang, startingSupplementalArena: .dock, startingSupplementalExpedition: .foundry)
        let snapshot = battle.snapshot
        let expedition = try XCTUnwrap(snapshot.supplementalExpedition)
        XCTAssertFalse(snapshot.isPractice)
        XCTAssertEqual(expedition.id, .foundry)
        XCTAssertEqual(expedition.nextBoss?.appearsAt, 300)
        XCTAssertEqual(snapshot.supplementalArena?.id, .foundry)
        XCTAssertEqual(snapshot.supplementalExpeditionWorld?.halfExtent, 1920)
        XCTAssertEqual(snapshot.loadout, robot.prototype.startingLoadout(roll: 0))
        XCTAssertEqual(snapshot.chassis, ChassisBuild(robot: robot))
        XCTAssertEqual(battle.permanentUpgrades, bonuses)
        XCTAssertEqual(snapshot.rerollsRemaining, 2)
        XCTAssertEqual(snapshot.banishesRemaining, 1)
        XCTAssertNil(snapshot.operation)
        XCTAssertNil(snapshot.abilityTrial)
        XCTAssertNil(snapshot.campaignProtocol)
    }

    func testAuthoredBossThresholdsAndTheQueueNeverSkipAnEncounter() throws {
        for id in SupplementalSectorID.allCases {
            var director = SupplementalExpeditionDirector(id: id)
            let schedule = id.definition.bossSchedule
            XCTAssertEqual(schedule.map(\.appearsAt), [300, 600, 900, 1_200])
            for expected in schedule {
                XCTAssertNil(director.beginBoss(at: expected.appearsAt - 0.01, timeScale: 1))
                XCTAssertEqual(director.beginBoss(at: expected.appearsAt, timeScale: 1), expected)
                XCTAssertNil(director.beginBoss(at: expected.appearsAt + 500, timeScale: 1))
                director.defeat(expected.id, at: expected.appearsAt + 10)
            }
            XCTAssertTrue(director.result.isComplete)
            XCTAssertNil(director.nextBoss)
            XCTAssertEqual(try XCTUnwrap(director.victoryAt), 1_211.6, accuracy: 1e-8)
        }
    }

    func testBothLiveLineupsClearWithoutRequiringCargoAndKeepTheirFinalRewardWindow() throws {
        for id in SupplementalSectorID.allCases {
            let battle = try defeatLineup(id, visitBeacon: id == .foundry)
            XCTAssertNil(battle.snapshot.result)
            XCTAssertTrue(battle.snapshot.pickups.contains { $0.kind == .trophy })
            if id == .dock {
                battle.withdraw()
            } else {
                let elapsed = battle.time
                advance(battle, until: elapsed + 1.5)
                XCTAssertNil(battle.snapshot.result)
                advance(battle, until: elapsed + 1.7)
            }
            let result = try XCTUnwrap(battle.snapshot.result)
            XCTAssertEqual(result.phase, .victory)
            XCTAssertEqual(result.bossesDefeated, 4)
            XCTAssertFalse(result.isPractice)
            XCTAssertEqual(result.supplementalExpedition?.defeatedBosses, id.definition.bossSchedule.map(\.id))
            XCTAssertEqual(result.supplementalExpedition?.beaconReached, id == .foundry)
            XCTAssertFalse(result.supplementalExpedition?.cacheCollected == true)
            XCTAssertTrue(result.supplementalExpedition?.isComplete == true)
            XCTAssertGreaterThan(result.scrap, 0)
            XCTAssertNil(result.finalTrophy)
            XCTAssertNil(result.supplementalArena)
        }
    }

    func testLethalDamageAfterFinalCoreSettlesAsVictory() throws {
        let battle = try defeatLineup(.dock, visitBeacon: false)
        battle.health = 1
        battle.immunity = 0
        let crawler = EnemyKind.skitter.data
        battle.units.append(IskraCore.Unit(id: 9_999, kind: .skitter, boss: nil, maxHealth: 200, speed: 0,
                                          radius: crawler.radius, damage: 100, position: battle.position,
                                          health: 200, shotCooldown: 0))
        battle.step(seconds: frame, movement: .zero)
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertTrue(result.supplementalExpedition?.isComplete == true)
        XCTAssertNil(result.finalTrophy)
    }

    func testReaperScythesReturnAndRetargetTheirSecondLoop() throws {
        let start = BattlePoint(x: 0, y: 0)
        let host = BattlePoint(x: 50, y: 0)
        var path = SupplementalScythe(host: 1, side: .positiveX, loops: 2, origin: start, heading: 0)
        let apex = try XCTUnwrap(path.advance(0.7, hostPosition: host, target: .zero))
        XCTAssertEqual(apex.x, 312.5, accuracy: 1e-8)
        XCTAssertEqual(apex.y, 0, accuracy: 1e-8)
        let relaunch = try XCTUnwrap(path.advance(0.7, hostPosition: host, target: BattlePoint(x: 50, y: 200)))
        XCTAssertEqual(relaunch, host)
        let secondApex = try XCTUnwrap(path.advance(0.7, hostPosition: host, target: .zero))
        XCTAssertGreaterThan(secondApex.y, 250)
        XCTAssertNil(path.advance(0.71, hostPosition: host, target: .zero))
    }

    func testFoundryReaperPublishesItsOwnCombatPosesAndBladeFlights() throws {
        let battle = Battle(seed: 30, configuration: tuning, startingSupplementalExpedition: .foundry)
        battle.armoryLoadout = RobotLoadout()
        battle.maxHealth = 200_000
        battle.health = battle.maxHealth
        let opening = SupplementalSectorID.foundry.definition.bossSchedule[0]
        advance(battle, until: opening.appearsAt * 0.02 + frame)
        let first = try XCTUnwrap(battle.units.firstIndex { $0.boss == opening.id })
        battle.units[first].health = 0
        battle.reapDestroyedUnits()
        XCTAssertNil(battle.snapshot.reaperPose)

        let encounter = SupplementalSectorID.foundry.definition.bossSchedule[1]
        advance(battle, until: encounter.appearsAt * 0.02 + frame)
        let entry = battle.snapshot
        let boss = try XCTUnwrap(entry.enemies.first { $0.boss == .reaper })
        XCTAssertEqual(entry.reaperPose?.actorID, boss.id)
        XCTAssertEqual(entry.reaperPose?.sector, .foundry)
        XCTAssertNil(entry.orbitReaperPose)
        XCTAssertNil(entry.hiveReaperPose)
        battle.position = BattlePoint(x: boss.position.x + 120, y: boss.position.y)

        var bladesWentOut = false
        var bladesCameBack = false
        var opened = false
        for _ in 0..<900 {
            battle.step(seconds: frame, movement: .zero)
            let snapshot = battle.snapshot
            let pose = try XCTUnwrap(snapshot.reaperPose)
            let flights = snapshot.projectiles.compactMap(\.reaperScythe)
            XCTAssertEqual(Set(flights.map(\.side)), pose.awayScythes)
            XCTAssertTrue(flights.allSatisfy { $0.ownerID == boss.id && (0..<1).contains($0.progress) })
            if !bladesWentOut, !flights.isEmpty {
                XCTAssertEqual(pose.kind, .throwScythes)
                XCTAssertEqual(flights.count, 2)
                bladesWentOut = true
            } else if bladesWentOut, flights.isEmpty {
                bladesCameBack = true
            }
            if pose.kind == .brake {
                XCTAssertTrue(snapshot.hud.bossVulnerable)
                opened = true
            }
            if bladesCameBack, opened { break }
        }
        XCTAssertTrue(bladesWentOut)
        XCTAssertTrue(bladesCameBack)
        XCTAssertTrue(opened)
    }

    private func defeatLineup(_ id: SupplementalSectorID, visitBeacon: Bool) throws -> Battle {
        let battle = Battle(seed: 30, configuration: tuning, startingSupplementalExpedition: id)
        battle.maxHealth = 200_000
        battle.health = battle.maxHealth
        if visitBeacon {
            let beacon = id.definition.route.beacon
            battle.position = BattlePoint(x: beacon.x, y: beacon.y)
        }
        for (index, encounter) in id.definition.bossSchedule.enumerated() {
            let arrival = encounter.appearsAt * 0.02
            advance(battle, until: arrival - frame)
            XCTAssertNil(battle.snapshot.supplementalExpedition?.activeBoss)
            advance(battle, until: arrival + frame)
            XCTAssertEqual(battle.snapshot.supplementalExpedition?.activeBoss, encounter)
            let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == encounter.id })
            if index == 0 && visitBeacon {
                let entry = id.definition.route.bossEntry
                XCTAssertEqual(battle.units[boss].position, BattlePoint(x: entry.x, y: entry.y))
            }
            battle.units[boss].health = 0
            battle.reapDestroyedUnits()
            XCTAssertEqual(battle.snapshot.supplementalExpedition?.bossesDefeated, index + 1)
        }
        return battle
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.time + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }
}
