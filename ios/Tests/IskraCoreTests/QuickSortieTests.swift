import XCTest
@testable import IskraCore

final class QuickSortieTests: XCTestCase {
    func testRustSortieSchedulesHammerEarlyAndEndsAtThreeBosses() {
        let battle = Battle(seed: 74, configuration: .init(waveIntervalScale: 1_000, quickSortie: true,
                                                           offersHammerSalvage: true), armoryEnabled: true)
        battle.time = 84
        battle.runDirector()
        XCTAssertFalse(battle.units.contains { $0.boss != nil })

        for (index, arrival) in BattleConfiguration.quickSortieArrivals.enumerated() {
            battle.time = arrival
            battle.runDirector()
            let expected = BattleConfiguration.quickSortieBosses[index]
            XCTAssertEqual(battle.units.first { $0.boss != nil }?.boss, expected)
            battle.units.removeAll { $0.boss == nil }
            battle.units[0].health = 0
            battle.reapDestroyedUnits()
            if index == 0 {
                XCTAssertTrue(battle.snapshot.hammerSalvagePending)
                XCTAssertTrue(battle.installHammerDrive(.arms))
                XCTAssertTrue(battle.installHammerDrive(.legs))
            }
        }
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.result?.phase, .victory)
        XCTAssertEqual(battle.snapshot.result?.scheduledBossCount, 3)
        XCTAssertEqual(battle.snapshot.result?.lastCombatBuild?.location, .quickSortie)
        XCTAssertEqual(battle.snapshot.result?.lastCombatBuild?.chassis.hammerDrive, .legs)
        XCTAssertEqual(battle.snapshot.result?.winningBuild?.location, .quickSortie)
        XCTAssertEqual(battle.snapshot.result?.winningBuild?.chassis.hammerDrive, .legs)
    }

    func testQuickSortieTimerAndFirstModuleOffer() {
        let battle = Battle(seed: 84, configuration: .init(waveIntervalScale: 1_000, quickSortie: true), armoryEnabled: true)
        battle.drop(.experience, at: .zero, value: 5)
        battle.step(seconds: 1 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertGreaterThanOrEqual(battle.snapshot.armoryChoices.count, 2)
        XCTAssertTrue(battle.snapshot.armoryChoices.allSatisfy {
            if case .module = $0.kind { return true }
            return false
        })

        let timed = Battle(seed: 84, configuration: .init(waveIntervalScale: 1_000, quickSortie: true), armoryEnabled: true)
        timed.time = BattleConfiguration.quickSortieDuration - 1 / 60
        timed.step(seconds: 1 / 60, movement: .zero)
        XCTAssertEqual(timed.snapshot.result?.phase, .withdrawn)
        XCTAssertEqual(timed.snapshot.result?.isQuickSortie, true)
    }

    func testSortieAwardsScrapAndRecordWithoutClearingCampaign() throws {
        var profile = PilotProgress()
        let result = BattleResult(phase: .victory, map: .rust, robot: .iskra, elapsed: 331,
                                  kills: 210, bossesDefeated: 3, scrap: 165, level: 13, isQuickSortie: true)
        let id = UUID()
        XCTAssertTrue(profile.record(result, runID: id))
        XCTAssertFalse(profile.record(result, runID: id))
        XCTAssertEqual(profile.scrap, 165)
        XCTAssertFalse(profile.isUnlocked(.cryo))
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(restored.quickSortieBestTime, 331)
        XCTAssertEqual(restored.bestBosses(on: .rust), 0)
    }

    func testOsaRequiresCampaignHammerCreditAfterQuickVictory() throws {
        var profile = PilotProgress()
        let quick = BattleResult(phase: .victory, map: .rust, robot: .iskra, elapsed: 331,
                                 kills: 12, bossesDefeated: 3, scrap: 24, level: 8, isQuickSortie: true)
        XCTAssertTrue(profile.record(quick, runID: UUID()))
        XCTAssertFalse(profile.isUnlocked(RobotID.osa))
        XCTAssertEqual(profile.scrap, 24)
        let campaign = BattleResult(phase: .withdrawn, map: .rust, robot: .iskra, elapsed: 201,
                                    kills: 9, bossesDefeated: 1, scrap: 13, level: 4)
        XCTAssertTrue(profile.record(campaign, runID: UUID()))
        XCTAssertTrue(profile.isUnlocked(RobotID.osa))
        XCTAssertFalse(profile.isUnlocked(MapID.cryo))
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(restored.isUnlocked(RobotID.osa))
        XCTAssertEqual(restored.quickSortieBestTime, quick.elapsed)
    }
}
