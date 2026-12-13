import XCTest
@testable import IskraCore

final class CampaignProtocolTests: XCTestCase {
    private let quiet = BattleConfiguration(bossTimeScale: 1_000, waveIntervalScale: 1_000)
    private let frame = 1.0 / 60

    func testBossProtocolsUseDefeatReceiptsAndTheAuthoredSectors() {
        var progress = PilotProgress()
        XCTAssertTrue(progress.unlockedCampaignProtocols.isEmpty)
        observe(.hammer, on: .rust, defeated: false, in: &progress)
        XCTAssertFalse(progress.isUnlocked(.reserve))
        observe(.hammer, on: .rust, defeated: true, in: &progress)
        observe(.dockkeeper, on: .rust, defeated: true, in: &progress)
        XCTAssertEqual(progress.unlockedCampaignProtocols, [.reserve])

        finish(.rust, with: .iskra, in: &progress)
        XCTAssertTrue(progress.isUnlocked(.repair))
        finish(.cryo, with: .iskra, in: &progress)
        finish(.neon, with: .iskra, in: &progress)
        observe(.dockkeeper, on: .orbit, defeated: true, in: &progress)
        XCTAssertTrue(progress.isUnlocked(.dockDrive))
        finish(.orbit, with: .iskra, in: &progress)
        XCTAssertFalse(progress.isUnlocked(.coreShield))
        finish(.hive, with: .iskra, in: &progress)
        XCTAssertTrue(progress.isUnlocked(.coreShield))
        XCTAssertFalse(progress.isUnlocked(.calibration))
    }

    func testMasteryNeedsTwoDifferentSectorsAndTwoWinningPrototypesAndSurvivesSaving() throws {
        var progress = PilotProgress()
        finish(.rust, with: .iskra, in: &progress)
        finish(.rust, with: .osa, in: &progress)
        XCTAssertEqual(progress.campaignProtocolMastery, CampaignProtocolMastery(sectorsCleared: 1, prototypesUsed: 2))
        XCTAssertFalse(progress.isUnlocked(.calibration))

        let failed = BattleResult(phase: .defeated, map: .cryo, robot: .osa, elapsed: 900, kills: 18,
                                  bossesDefeated: 4, scrap: 0, level: 11)
        XCTAssertTrue(progress.record(failed, runID: UUID()))
        XCTAssertEqual(progress.completedRobots(on: .cryo), [])
        finish(.cryo, with: .iskra, in: &progress)
        XCTAssertEqual(progress.campaignProtocolMastery, CampaignProtocolMastery(sectorsCleared: 2, prototypesUsed: 2))
        XCTAssertTrue(progress.isUnlocked(.calibration))

        let reloaded = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertEqual(reloaded, progress)
        XCTAssertTrue(reloaded.isUnlocked(.calibration))
    }

    func testOldSavePreservesBossUnlocksAndInvalidMasteryCannotAwardCredit() throws {
        let old = Data(#"{"schemaVersion":2,"clearedMaps":["rust","cryo"],"bestByMap":{"orbit":3},"prototypeMilestones":["win"]}"#.utf8)
        let progress = try JSONDecoder().decode(PilotProgress.self, from: old)
        XCTAssertEqual(progress.unlockedCampaignProtocols, [.reserve, .repair, .dockDrive, .coreShield])
        XCTAssertEqual(progress.campaignProtocolMastery, CampaignProtocolMastery(sectorsCleared: 0, prototypesUsed: 0))

        let partial = Data(#"{"schemaVersion":2,"clearedMaps":["rust","cryo"],"campaignMastery":{"rust":["iskra",9,"osa","future"],"orbit":["omega"],"cryo":{"broken":true}}}"#.utf8)
        let sanitized = try JSONDecoder().decode(PilotProgress.self, from: partial)
        XCTAssertEqual(sanitized.completedRobots(on: .rust), [.iskra, .osa])
        XCTAssertEqual(sanitized.completedRobots(on: .orbit), [])
        XCTAssertFalse(sanitized.isUnlocked(.calibration))
    }

    func testCampaignBudgetRejectsLockedProtocolsAndAllPracticeAndOperationRequests() {
        let locked = Battle(seed: 40, startingCampaignProtocol: .repair)
        XCTAssertNil(locked.snapshot.campaignProtocol)
        XCTAssertEqual(locked.snapshot.hud.maxHealth, 100)
        let operation = Battle(seed: 40, startingOperation: .beacon, startingCampaignProtocol: .repair,
                               unlockedCampaignProtocols: [.repair])
        let practice = Battle(seed: 40, startingPracticeScenario: .boss, startingCampaignProtocol: .repair,
                              unlockedCampaignProtocols: [.repair])
        let sandbox = Battle(seed: 40, sandbox: true, startingCampaignProtocol: .repair,
                             unlockedCampaignProtocols: [.repair])
        for battle in [operation, practice, sandbox] {
            XCTAssertNil(battle.snapshot.campaignProtocol)
            XCTAssertFalse(battle.snapshot.campaignProtocolRepairUsed)
            XCTAssertEqual(battle.snapshot.campaignProtocolPulseRemaining, 0)
        }
    }

    func testReserveAddsAChargeAndSlowsActualRechargeByTwentyPercent() {
        let normal = makeBattle(nil)
        let reserve = makeBattle(.reserve)
        XCTAssertEqual(reserve.snapshot.dashCapacity, normal.snapshot.dashCapacity + 1)
        XCTAssertEqual(reserve.snapshot.dashCharges, 2)
        for battle in [normal, reserve] {
            battle.step(seconds: frame, movement: Vector2(x: 1), dash: true)
            advance(battle, seconds: 2.65)
        }
        XCTAssertEqual(normal.snapshot.dashCharges, 1)
        XCTAssertEqual(reserve.snapshot.dashCharges, 1)
        advance(reserve, seconds: 0.4)
        XCTAssertEqual(reserve.snapshot.dashCharges, 1)
        advance(reserve, seconds: 0.1)
        XCTAssertEqual(reserve.snapshot.dashCharges, 2)
    }

    func testEmergencyRepairUsesTheReducedMaximumAndOnlyTriggersOnASurvivedHit() throws {
        let repair = makeBattle(.repair)
        XCTAssertEqual(repair.maxHealth, 90)
        repair.applyChassis(try XCTUnwrap(repair.chassisBuild))
        XCTAssertEqual(repair.maxHealth, 90)
        repair.health = 39
        damage(repair, amount: 12)
        XCTAssertEqual(repair.health, 49.5, accuracy: 1e-8)
        XCTAssertTrue(repair.snapshot.campaignProtocolRepairUsed)

        repair.immunity = 0
        repair.health = 37
        damage(repair, amount: 12)
        XCTAssertEqual(repair.health, 25, accuracy: 1e-8)
        XCTAssertTrue(repair.snapshot.campaignProtocolRepairUsed)

        let lethal = makeBattle(.repair)
        lethal.health = 10
        damage(lethal, amount: 12)
        XCTAssertEqual(lethal.snapshot.phase, .defeated)
        XCTAssertFalse(lethal.snapshot.campaignProtocolRepairUsed)
    }

    func testDockDriveChangesActualWalkingAndArmor() {
        let normal = makeBattle(nil)
        let drive = makeBattle(.dockDrive)
        for battle in [normal, drive] { battle.step(seconds: 0.10, movement: Vector2(x: 1)) }
        XCTAssertEqual(drive.snapshot.playerPosition.x - normal.snapshot.playerPosition.x, 1.8, accuracy: 1e-8)
        for battle in [normal, drive] { damage(battle, amount: 10) }
        XCTAssertEqual(normal.health - drive.health, 2, accuracy: 1e-8)
    }

    func testCalibrationAcceleratesRealProjectilesAndPaysTheBaseCooldownTradeoff() throws {
        let normal = makeBattle(nil)
        let calibrated = makeBattle(.calibration)
        XCTAssertEqual(calibrated.outputCooldown - normal.outputCooldown, 0.07, accuracy: 1e-8)
        for battle in [normal, calibrated] {
            addEnemy(.brute, to: battle, at: 350)
            battle.step(seconds: 0.16, movement: .zero)
        }
        func travel(in battle: Battle) throws -> Double {
            let projectile = try XCTUnwrap(battle.snapshot.projectiles.first { $0.side == .player })
            let origin = try XCTUnwrap(projectile.launchOrigin)
            return hypot(projectile.position.x - origin.x, projectile.position.y - origin.y)
        }
        XCTAssertEqual(try travel(in: calibrated), try travel(in: normal) * 1.2, accuracy: 1e-8)
    }

    func testCoreShieldClearsNearbyHostileShotsAddsPushAndShortensPrototypeOverdrive() throws {
        let normal = makeBattle(nil)
        let shield = makeBattle(.coreShield)
        for battle in [normal, shield] {
            battle.applyRelayPlayerReward(.overdrive)
            battle.applyRelayPlayerReward(.overdrive)
            addEnemy(.skitter, to: battle, at: 100)
            addEnemy(.brute, to: battle, at: 110)
            addEnemy(.skitter, to: battle, at: 155)
            _ = battle.addShot(side: .hostile, from: BattlePoint(x: 100, y: 0), direction: .zero,
                               speed: 0, damage: 1, life: 4, radius: 3)
            _ = battle.addShot(side: .hostile, from: BattlePoint(x: 116, y: 0), direction: .zero,
                               speed: 0, damage: 1, life: 4, radius: 3)
            _ = battle.addShot(side: .player, from: BattlePoint(x: 80, y: 0), direction: .zero,
                               speed: 0, damage: 1, life: 4, radius: 3)
            battle.step(seconds: 0.55, movement: .zero, overdrive: true)
        }
        XCTAssertEqual(normal.overdriveRemaining - shield.overdriveRemaining, 2, accuracy: 1e-8)
        XCTAssertEqual(shield.snapshot.campaignProtocolPulseRemaining, 0.42, accuracy: 1e-8)
        XCTAssertEqual(shield.snapshot.projectiles.filter { $0.side == .hostile }.map(\.position.x), [116])
        XCTAssertEqual(shield.snapshot.projectiles.filter { $0.side == .player }.map(\.position.x), [80])
        XCTAssertEqual(shield.units[0].impulse.x - normal.units[0].impulse.x, 480, accuracy: 1e-8)
        XCTAssertEqual(shield.units[1].impulse.x - normal.units[1].impulse.x, 192, accuracy: 1e-8)
        XCTAssertEqual(shield.units[2].impulse, normal.units[2].impulse)
        advance(shield, seconds: 0.8)
        XCTAssertEqual(shield.snapshot.campaignProtocolPulseRemaining, 0, accuracy: 1e-8)
    }

    private func makeBattle(_ option: CampaignProtocol?) -> Battle {
        Battle(seed: 7, configuration: quiet, armoryEnabled: true, startingCampaignProtocol: option,
               unlockedCampaignProtocols: Set(CampaignProtocol.allCases))
    }

    private func advance(_ battle: Battle, seconds: Double) {
        var remaining = seconds
        while remaining > 1e-8 {
            let elapsed = min(remaining, 1)
            battle.step(seconds: elapsed, movement: .zero)
            remaining -= elapsed
        }
    }

    private func addEnemy(_ kind: EnemyKind, to battle: Battle, at x: Double) {
        battle.units.append(Unit(id: battle.issueID(), kind: kind, boss: nil, maxHealth: 500, speed: 0, radius: 12,
                                 damage: 0, position: BattlePoint(x: x, y: 0), health: 500, shotCooldown: 60))
    }

    private func damage(_ battle: Battle, amount: Double) {
        _ = battle.addShot(side: .hostile, from: battle.position, direction: .zero, speed: 0,
                           damage: amount, life: 2, radius: 3)
        battle.step(seconds: frame, movement: .zero)
    }

    private func observe(_ boss: BossID, on map: MapID, defeated: Bool, in progress: inout PilotProgress) {
        let encounter = EncounterObservation(source: .campaign(map), enemies: [], variants: [], bosses: [boss],
                                             defeatedBosses: defeated ? [boss] : [])
        XCTAssertTrue(progress.recordEncounters(encounter))
    }

    private func finish(_ map: MapID, with robot: RobotID, in progress: inout PilotProgress) {
        let result = BattleResult(phase: .victory, map: map, robot: robot, elapsed: 940, kills: 20,
                                  bossesDefeated: map.data.bosses.count, scrap: 0, level: 15)
        XCTAssertTrue(progress.record(result, runID: UUID()))
    }
}
