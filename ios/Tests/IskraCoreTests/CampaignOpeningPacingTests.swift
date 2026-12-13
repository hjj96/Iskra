import Foundation
import XCTest
@testable import IskraCore

final class CampaignOpeningPacingTests: XCTestCase {
    func testOpeningUpgradeRequiresThreeKillsAndElapsedCombatTime() {
        let battle = makeBattle(earnedFirstUpgrade: true)
        defeatEnemies(2, in: battle)
        advance(battle, seconds: 21)
        XCTAssertEqual(battle.snapshot.hud.kills, 2)
        XCTAssertEqual(battle.snapshot.hud.level, 1)

        defeatEnemies(1, in: battle)
        battle.step(seconds: 0.5, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.level, 1)
        battle.step(seconds: 0.5, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.level, 2)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertEqual(battle.snapshot.hud.experienceProgress, 0)
    }

    func testQuickSortiePreservesModuleChoiceAndLaterLevelsUseExperience() throws {
        let battle = makeBattle(quickSortie: true, earnedFirstUpgrade: true)
        advance(battle, seconds: 22)
        defeatEnemies(2, in: battle)
        battle.step(seconds: 0.1, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.level, 1)
        defeatEnemies(1, in: battle)
        battle.step(seconds: 0.1, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.level, 2)
        let offers = battle.snapshot.armoryChoices
        XCTAssertEqual(offers.count, 3)
        XCTAssertTrue(offers.allSatisfy {
            if case .module = $0.kind { return true }
            return false
        })
        battle.choose(try XCTUnwrap(offers.first))
        defeatEnemies(3, in: battle)
        advance(battle, seconds: 2)
        XCTAssertEqual(battle.snapshot.hud.level, 2)
        XCTAssertEqual(battle.snapshot.hud.experienceProgress, 0)
    }

    func testOlderCheckpointConfigurationAndFriendChallengesKeepOriginalPacing() throws {
        let legacy = BattleConfiguration(bossTimeScale: 1_000, waveIntervalScale: 1_000)
        let encoded = try JSONEncoder().encode(legacy)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(raw["earnedFirstUpgrade"])
        let restored = try JSONDecoder().decode(BattleConfiguration.self, from: encoded)
        XCTAssertNil(restored.earnedFirstUpgrade)
        XCTAssertNil(BattleConfiguration.friendChallenge.earnedFirstUpgrade)
        let battle = Battle(seed: 28, configuration: restored, armoryEnabled: true)
        defeatEnemies(3, in: battle)
        advance(battle, seconds: 23)
        XCTAssertEqual(battle.snapshot.hud.level, 1)
    }

    func testCheckpointRecordsTheNewRuleForRestoration() throws {
        let rules = BattleConfiguration(earnedFirstUpgrade: true)
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .osa, seed: 28, configuration: rules)
        let battle = setup.makeBattle(runID: UUID())
        advance(battle, seconds: 1)
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        let encoded = try JSONEncoder().encode(checkpoint)
        let decoded = try JSONDecoder().decode(BattleCheckpoint.self, from: encoded)
        XCTAssertEqual(decoded.setup.configuration.earnedFirstUpgrade, true)
        XCTAssertEqual(try decoded.restore().snapshot, battle.snapshot)
    }

    private func makeBattle(quickSortie: Bool = false, earnedFirstUpgrade: Bool) -> Battle {
        Battle(seed: 28, configuration: .init(bossTimeScale: 1_000, waveIntervalScale: 1_000,
                                               quickSortie: quickSortie, earnedFirstUpgrade: earnedFirstUpgrade),
               armoryEnabled: true)
    }

    private func defeatEnemies(_ count: Int, in battle: Battle) {
        for _ in 0..<count {
            battle.units.append(Unit(id: battle.issueID(), kind: .skitter, boss: nil, maxHealth: 6, speed: 0,
                                     radius: 9, damage: 0, position: BattlePoint(x: 450, y: 450),
                                     health: 0, shotCooldown: 60))
        }
        battle.reapDestroyedUnits()
    }

    private func advance(_ battle: Battle, seconds: Int) {
        for _ in 0..<seconds { battle.step(seconds: 1, movement: .zero) }
    }
}
