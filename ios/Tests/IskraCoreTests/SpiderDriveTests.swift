import Foundation
import XCTest
@testable import IskraCore

final class SpiderDriveTests: XCTestCase {
    func testFinalArachnaWaitsForTrophyDecisionBeforeSettlingVictory() throws {
        let battle = fixture(map: .cryo, snake: true)
        XCTAssertEqual(MapID.cryo.data.bosses.last, .arachna)
        for boss in MapID.cryo.data.bosses { try defeat(boss, in: battle) }

        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertTrue(battle.snapshot.spiderSalvagePending)
        XCTAssertNil(battle.snapshot.result)
        let elapsed = battle.snapshot.hud.elapsed
        battle.step(seconds: 0.3, movement: .init(x: 1), dash: true)
        XCTAssertEqual(battle.snapshot.hud.elapsed, elapsed)
        XCTAssertTrue(battle.installSpiderDrive(.back))
        XCTAssertNil(battle.snapshot.chassis?.snakeDrive)
        XCTAssertEqual(battle.snapshot.chassis?.spiderDrive, .back)
        XCTAssertFalse(battle.snapshot.spiderSalvagePending)
        for _ in 0..<600 where battle.snapshot.chassisAssembly != nil {
            battle.step(seconds: 1.0 / 60, movement: .zero)
        }
        XCTAssertEqual(battle.snapshot.result?.phase, .victory)
        XCTAssertNotNil(battle.snapshot.result?.finalTrophy)
        XCTAssertEqual(battle.snapshot.result?.winningBuild?.chassis.snakeDrive, .back)
        XCTAssertNil(battle.snapshot.result?.winningBuild?.chassis.spiderDrive)
        XCTAssertEqual(battle.snapshot.result?.lastCombatBuild?.chassis.spiderDrive, .back)
        XCTAssertNil(battle.snapshot.result?.lastCombatBuild?.chassis.snakeDrive)
    }

    func testStoringRewardKeepsTrophyAndPracticeGrantsNothing() throws {
        let campaign = fixture(map: .hive, snake: true)
        try defeat(.arachna, in: campaign)
        XCTAssertTrue(campaign.storeSpiderDrive())
        XCTAssertEqual(campaign.snapshot.chassis?.snakeDrive, .back)
        XCTAssertNil(campaign.snapshot.chassis?.spiderDrive)
        XCTAssertFalse(campaign.installSpiderDrive(.back))

        let practice = fixture(map: .hive, sandbox: true)
        try defeat(.arachna, in: practice)
        XCTAssertFalse(practice.snapshot.spiderSalvagePending)
    }

    func testDashArmsThreeCaptureGroundWeb() throws {
        let battle = fixture(sandbox: true, mount: .legs)
        battle.step(seconds: 0.26, movement: .init(x: 1), dash: true)
        let web = try XCTUnwrap(battle.snapshot.spiderDriveWeb)
        XCTAssertEqual(web.mount, .legs)
        XCTAssertEqual(web.start.x, web.end.x, accuracy: 1e-6)
        XCTAssertEqual(abs(web.end.y - web.start.y), 104, accuracy: 1e-6)
        let center = BattlePoint(x: web.origin.x, y: web.origin.y)
        battle.units = [
            target(991, center + BattlePoint(x: 0, y: 30)),
            target(992, center + BattlePoint(x: 0, y: -30)),
            target(993, center + BattlePoint(x: 0, y: 52), kind: .wingdrone),
            target(994, center + BattlePoint(x: 0, y: -52)),
            target(995, center + BattlePoint(x: 0, y: 50)),
            target(996, center + BattlePoint(x: -38, y: 50))
        ]
        battle.step(seconds: 0.05, movement: .zero)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.step(seconds: 0.16, movement: .zero)
        for index in [0, 1, 3] {
            XCTAssertLessThan(battle.units[index].health, 100)
            XCTAssertGreaterThan(battle.units[index].slowUntil, battle.time)
        }
        for index in [2, 4, 5] { XCTAssertEqual(battle.units[index].health, 100) }
        XCTAssertEqual(battle.snapshot.spiderDriveWeb?.catches, 3)
        battle.step(seconds: 0.3, movement: .zero)
        XCTAssertNil(battle.snapshot.spiderDriveWeb)
    }

    func testSpinalFittingPullsOnceTowardWebMidpoint() throws {
        let battle = fixture(sandbox: true, mount: .back)
        battle.units = [target(981, BattlePoint(x: 62, y: -38)),
                        target(982, BattlePoint(x: 62, y: 40)),
                        target(983, BattlePoint(x: 107, y: 0))]
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let web = try XCTUnwrap(battle.snapshot.spiderDriveWeb)
        XCTAssertEqual(web.mount, .back)
        XCTAssertEqual(web.start, Vector2(x: 62, y: -38))
        XCTAssertEqual(web.end, Vector2(x: 62, y: 40))
        battle.step(seconds: 0.15, movement: .zero)
        XCTAssertEqual(battle.units[0].health, 100)
        battle.step(seconds: 0.17, movement: .zero)
        XCTAssertLessThan(battle.units[0].health, 100)
        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertGreaterThan(battle.units[0].impulse.y, 0)
        XCTAssertLessThan(battle.units[1].impulse.y, 0)
        XCTAssertEqual(battle.units[2].health, 100)
        let health = battle.units[0].health
        battle.step(seconds: 0.55, movement: .zero)
        XCTAssertEqual(battle.units[0].health, health)
        XCTAssertNil(battle.snapshot.spiderDriveWeb)
    }

    func testBlueprintProfileAndLegacyConfigurationRoundTrips() throws {
        var profile = PilotProgress()
        XCTAssertTrue(profile.discoverSpiderDrive())
        XCTAssertFalse(profile.discoverSpiderDrive())
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(restored.hasSpiderDrive)

        var build = ChassisBuild()
        build.hammerDrive = .legs
        build.spiderDrive = .back
        XCTAssertNil(build.hammerDrive)
        let code = try WorkshopBlueprintExchange.code(robot: .iskra, loadout: RobotLoadout(), chassis: build)
        XCTAssertEqual(try WorkshopBlueprintExchange.decode(code).chassis.spiderDrive, .back)
        build.snakeDrive = .legs
        XCTAssertNil(build.spiderDrive)

        let legacy = try JSONEncoder().encode(BattleConfiguration())
        let decoded = try JSONDecoder().decode(BattleConfiguration.self, from: legacy)
        XCTAssertFalse(decoded.offersSpiderSalvage)
        let optedIn = try JSONEncoder().encode(BattleConfiguration(offersSpiderSalvage: true))
        XCTAssertTrue(try JSONDecoder().decode(BattleConfiguration.self, from: optedIn).offersSpiderSalvage)
    }

    private func fixture(map: MapID = .rust, sandbox: Bool = false, snake: Bool = false,
                         mount: SpiderSalvageMount? = nil) -> Battle {
        var build = ChassisBuild()
        if snake { build.snakeDrive = .back }
        if let mount { build.spiderDrive = mount }
        return Battle(map: map, seed: 55, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000,
                                                               offersSpiderSalvage: true),
                      startingLoadout: RobotLoadout(), sandbox: sandbox, startingChassis: build)
    }

    private func defeat(_ boss: BossID, in battle: Battle) throws {
        battle.deployBoss(boss, campaignEntry: BattlePoint(x: 160, y: -64))
        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == boss })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
    }

    private func target(_ id: Int, _ point: BattlePoint, kind: EnemyKind = .skitter) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 100, speed: 0, radius: 8,
                       damage: 0, position: point, health: 100, shotCooldown: 100)
    }
}
