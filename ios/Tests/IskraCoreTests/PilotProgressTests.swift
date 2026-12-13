import Foundation
import XCTest
@testable import IskraCore

final class PilotProgressTests: XCTestCase {
    func testOldSaveNormalizesUnavailableSelectionsWithoutLosingWallet() throws {
        let data = Data(#"{"selectedMap":"cryo","selectedRobot":"osa","scrap":50,"runs":1}"#.utf8)
        var progress = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertEqual(progress.selectedMap, .rust)
        XCTAssertEqual(progress.selectedRobot, .iskra)
        XCTAssertEqual(progress.scrap, 50)
        XCTAssertEqual(progress.runs, 1)
        XCTAssertEqual(progress.bestBosses(on: .rust), 0)

        XCTAssertTrue(progress.record(result(phase: .defeated, kills: 12, bosses: 1, scrap: 17), runID: UUID()))
        XCTAssertTrue(progress.isUnlocked(RobotID.osa))
        XCTAssertEqual(progress.selectedRobot, .iskra)
    }

    func testUnknownSelectionIdentifiersAreRecoverable() throws {
        let data = Data(#"{"selectedMap":"removedMap","selectedRobot":"removedRobot","scrap":17}"#.utf8)
        let progress = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertEqual(progress.selectedMap, .rust)
        XCTAssertEqual(progress.selectedRobot, .iskra)
        XCTAssertEqual(progress.scrap, 17)
        XCTAssertEqual(progress.runs, 0)
    }

    func testSeenChassisAssembliesSurviveReloadWithoutChangingAnExistingSave() throws {
        let decoder = JSONDecoder()
        var progress = try decoder.decode(PilotProgress.self, from: Data(#"{"schemaVersion":2,"scrap":17}"#.utf8))
        XCTAssertTrue(progress.discoveredChassisAssemblies.isEmpty)

        let keys: Set<String> = ["part/legs/-/1", "form/iskra/-/A/1"]
        XCTAssertTrue(progress.discoverChassisAssemblies(keys))
        XCTAssertFalse(progress.discoverChassisAssemblies(keys))
        let restored = try decoder.decode(PilotProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertEqual(restored.discoveredChassisAssemblies, keys)
        XCTAssertEqual(restored.scrap, 17)

        let damaged = Data(#"{"schemaVersion":2,"scrap":17,"discoveredChassisAssemblies":[false,"part/legs/-/1"]}"#.utf8)
        let recovered = try decoder.decode(PilotProgress.self, from: damaged)
        XCTAssertEqual(recovered.discoveredChassisAssemblies, ["part/legs/-/1"])
        XCTAssertEqual(recovered.scrap, 17)
    }

    func testMalformedFieldsDoNotEraseValidProgressOrRewardReceipts() throws {
        let runID = UUID()
        let data = Data("""
        {"selectedMap":false,"selectedRobot":"osa","scrap":17,"runs":null,
         "bestByMap":{"rust":2,"cryo":[]},"clearedMaps":[1,null],
         "recordedRuns":[7,"bad identifier","\(runID.uuidString)"]}
        """.utf8)
        var progress = try JSONDecoder().decode(PilotProgress.self, from: data)

        XCTAssertEqual(progress.selectedMap, .rust)
        XCTAssertEqual(progress.selectedRobot, .osa)
        XCTAssertEqual(progress.bestBosses(on: .rust), 2)
        XCTAssertEqual(progress.runs, 1)
        XCTAssertFalse(progress.record(result(phase: .defeated, kills: 12, bosses: 2, scrap: 17), runID: runID))
        XCTAssertEqual(progress.scrap, 17)
    }

    func testCompatibleMapsAndSelectionsSurviveSavingOnAnOlderBuild() throws {
        let data = Data("""
        {"schemaVersion":1,"selectedMap":"unknownMap","selectedRobot":"unknownRobot",
         "bestByMap":{"unknownMap":6,"cryo":3},"clearedMaps":["unknownMap"]}
        """.utf8)
        let progress = try JSONDecoder().decode(PilotProgress.self, from: data)

        XCTAssertEqual(progress.selectedMap, .rust)
        XCTAssertEqual(progress.selectedRobot, .iskra)
        XCTAssertFalse(progress.isUnlocked(RobotID.osa))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(progress)) as? [String: Any])
        XCTAssertEqual(saved["selectedMap"] as? String, "unknownMap")
        XCTAssertEqual(saved["selectedRobot"] as? String, "unknownRobot")
        XCTAssertEqual(saved["bestByMap"] as? [String: Int], ["unknownMap": 6, "cryo": 3])
        XCTAssertEqual(saved["clearedMaps"] as? [String], ["unknownMap"])
    }

    func testFutureOrInvalidSchemaDoesNotDecodeAsAnEmptyProfile() {
        for version in ["3", "0", "null", #""unknown""#] {
            let data = Data("{\"schemaVersion\":\(version),\"scrap\":100}".utf8)
            XCTAssertThrowsError(try JSONDecoder().decode(PilotProgress.self, from: data))
        }
    }

    func testReportedClearAndPartialBossRecordAreIndependent() throws {
        let partial = Data(#"{"bestByMap":{"rust":8}}"#.utf8)
        let cleared = Data(#"{"clearedMaps":["rust"],"bestByMap":{"rust":2}}"#.utf8)
        let decoder = JSONDecoder()

        XCTAssertEqual(try decoder.decode(PilotProgress.self, from: partial).bestBosses(on: .rust), 4)
        XCTAssertEqual(try decoder.decode(PilotProgress.self, from: cleared).bestBosses(on: .rust), 5)
    }

    func testRecordingIsIdempotentAcrossReloadAndKeepsTheBestRun() throws {
        var progress = PilotProgress()
        let first = result(phase: .defeated, kills: 12, bosses: 2, scrap: 27)
        let second = result(phase: .withdrawn, kills: 4, bosses: 1, scrap: 3)
        let firstID = UUID()
        let secondID = UUID()
        XCTAssertTrue(progress.record(first, runID: firstID))
        XCTAssertFalse(progress.record(first, runID: firstID))
        XCTAssertTrue(progress.record(second, runID: secondID))
        let data = try JSONEncoder().encode(progress)
        var restored = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertFalse(restored.record(first, runID: firstID))
        XCTAssertFalse(restored.record(second, runID: secondID))
        XCTAssertEqual(restored.bestBosses(on: .rust), 2)
        XCTAssertEqual(restored.scrap, 30)
        XCTAssertEqual(restored.runs, 2)
    }

    func testRelayOperatorPaysOnceForThreeCapturesInTheSameCampaignRun() throws {
        let decoder = JSONDecoder()
        var progress = try decoder.decode(PilotProgress.self, from: Data("{\"schemaVersion\":2,\"scrap\":17}".utf8))
        let partial = result(phase: .defeated, kills: 12, bosses: 2, scrap: 10, relaysCaptured: 2)
        for _ in 0..<2 { XCTAssertTrue(progress.record(partial, runID: UUID())) }
        XCTAssertFalse(progress.hasRelayOperatorAchievement)
        XCTAssertEqual(progress.scrap, 37)

        let accomplished = result(phase: .withdrawn, kills: 12, bosses: 2, scrap: 20, relaysCaptured: 3)
        let receipt = UUID()
        XCTAssertTrue(progress.record(accomplished, runID: receipt))
        XCTAssertTrue(progress.hasRelayOperatorAchievement)
        XCTAssertEqual(progress.scrap, 207)

        progress = try decoder.decode(PilotProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertFalse(progress.record(accomplished, runID: receipt))
        XCTAssertTrue(progress.record(accomplished, runID: UUID()))
        XCTAssertTrue(progress.hasRelayOperatorAchievement)
        XCTAssertEqual(progress.scrap, 227)
    }

    func testProgressRejectsUnavailableSelectionsAndUnfinishedRuns() {
        var progress = PilotProgress()
        XCTAssertTrue(progress.isUnlocked(MapID.rust))
        XCTAssertTrue(progress.isUnlocked(RobotID.iskra))
        XCTAssertFalse(progress.selectMap(.cryo))
        XCTAssertFalse(progress.selectRobot(.osa))
        XCTAssertFalse(progress.record(result(phase: .playing, kills: 12, bosses: 1, scrap: 43), runID: UUID()))
        XCTAssertFalse(progress.record(result(phase: .victory, map: .cryo, kills: 99, bosses: 5, scrap: 99), runID: UUID()))
        XCTAssertEqual(progress.scrap, 0)
        XCTAssertEqual(progress.runs, 0)
        XCTAssertEqual(progress.bestBosses(on: .rust), 0)
    }

    func testMalformedResultsCannotBankRewardsOrConsumeTheRunID() {
        let invalid = [
            result(phase: .victory, kills: 12, bosses: 4, scrap: 27),
            result(phase: .victory, kills: 12, bosses: 6, scrap: 27),
            result(phase: .withdrawn, kills: 12, bosses: 5, scrap: 27),
            result(phase: .defeated, kills: 1, bosses: 2, scrap: 27),
            result(phase: .defeated, kills: 12, bosses: -1, scrap: 27),
            result(phase: .defeated, kills: 12, bosses: 1, scrap: -5),
            result(phase: .defeated, kills: 12, bosses: 1, scrap: 27, elapsed: .infinity),
            result(phase: .defeated, kills: 12, bosses: 1, scrap: 27, elapsed: -1),
            result(phase: .defeated, kills: 12, bosses: 1, scrap: 27, level: 0),
        ]
        var progress = PilotProgress()
        let runID = UUID()
        for result in invalid {
            XCTAssertFalse(progress.record(result, runID: runID))
        }
        XCTAssertEqual(progress, PilotProgress())
        XCTAssertTrue(progress.record(result(phase: .victory, kills: 12, bosses: 5, scrap: 27), runID: runID))
        XCTAssertEqual(progress.bestBosses(on: .rust), 5)
        XCTAssertEqual(progress.scrap, 27)
        XCTAssertEqual(progress.runs, 1)
    }

    func testFirstBossUnlocksOsaAndSelectionSurvivesReload() throws {
        var progress = PilotProgress()
        XCTAssertFalse(progress.isUnlocked(RobotID.osa))
        XCTAssertTrue(progress.record(result(phase: .defeated, kills: 8, bosses: 1, scrap: 11), runID: UUID()))
        XCTAssertTrue(progress.isUnlocked(RobotID.osa))
        XCTAssertTrue(progress.selectRobot(.osa))
        let data = try JSONEncoder().encode(progress)
        let restored = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertEqual(restored.selectedRobot, .osa)
        XCTAssertEqual(restored.bestBosses(on: .rust), 1)
        XCTAssertFalse(restored.isUnlocked(MapID.cryo))
    }

    func testVersionOneProfileRetainsWalletRecordsAndSelectionsWhenWorkshopSaves() throws {
        let runID = UUID()
        let oldData = Data("""
        {"schemaVersion":1,"selectedMap":"rust","selectedRobot":"osa","scrap":180,"runs":5,
         "bestByMap":{"rust":2},"recordedRuns":["\(runID.uuidString)"]}
        """.utf8)
        var progress = try JSONDecoder().decode(PilotProgress.self, from: oldData)
        XCTAssertTrue(progress.permanentUpgrades.isEmpty)
        XCTAssertNil(progress.workshopBlueprint)

        let weapon = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 5))
        let blueprint = try XCTUnwrap(RobotLoadout(weapons: [weapon]))
        XCTAssertTrue(progress.saveBlueprint(blueprint))
        XCTAssertFalse(progress.saveBlueprint(blueprint))
        XCTAssertTrue(progress.buy(.hp))
        let data = try JSONEncoder().encode(progress)
        var restored = try JSONDecoder().decode(PilotProgress.self, from: data)

        XCTAssertEqual(restored.workshopBlueprint, blueprint)
        XCTAssertEqual(restored.permanentUpgrades, [.hp: 1])
        XCTAssertEqual(restored.permanentBonuses.maxHealth, 10)
        XCTAssertEqual(restored.scrap, 140)
        XCTAssertEqual(restored.runs, 5)
        XCTAssertEqual(restored.selectedRobot, .osa)
        XCTAssertEqual(restored.bestBosses(on: .rust), 2)
        XCTAssertFalse(restored.record(result(phase: .defeated, kills: 12, bosses: 2, scrap: 17), runID: runID))
    }

    func testPurchasesChargeEscalatingPricesAndRefundExactAmount() throws {
        let expectedPrices = [40, 112, 216, 352, 520]
        var progress = PilotProgress()
        XCTAssertTrue(progress.record(result(phase: .defeated, kills: 0, bosses: 0, scrap: 1_240), runID: UUID()))

        var wallet = 1_240
        for (rank, price) in expectedPrices.enumerated() {
            XCTAssertEqual(PermanentUpgradeID.hp.data.cost(at: rank), price)
            XCTAssertTrue(progress.canBuy(.hp))
            XCTAssertTrue(progress.buy(.hp))
            wallet -= price
            XCTAssertEqual(progress.scrap, wallet)
            XCTAssertEqual(progress.upgradeRank(.hp), rank + 1)
        }
        XCTAssertEqual(progress.scrap, 0)
        XCTAssertEqual(progress.permanentBonuses.maxHealth, 50)
        XCTAssertEqual(progress.spentOnPermanentUpgrades, 1_240)
        XCTAssertNil(PermanentUpgradeID.hp.data.cost(at: 5))
        XCTAssertFalse(progress.canBuy(.hp))
        XCTAssertFalse(progress.buy(.hp))
        XCTAssertFalse(progress.buy(.might))
        XCTAssertTrue(progress.refundPermanentUpgrades())
        XCTAssertEqual(progress.scrap, 1_240)
        XCTAssertEqual(progress.permanentBonuses, PermanentBonuses())
        XCTAssertEqual(progress.runs, 1)
        XCTAssertFalse(progress.refundPermanentUpgrades())
    }

    func testWorkshopSavesChassisAndWeaponsTogetherAndAcceptsOlderWeaponDrafts() throws {
        let weapon = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR))
        let blueprint = try XCTUnwrap(RobotLoadout(weapons: [weapon]))
        var old = PilotProgress()
        XCTAssertTrue(old.saveBlueprint(blueprint))
        var restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(restored.workshopBlueprint, blueprint)
        XCTAssertNil(restored.workshopChassis)

        var chassis = ChassisBuild(robot: .iskra)
        XCTAssertTrue(chassis.rankUp(.core))
        XCTAssertTrue(restored.saveBlueprint(blueprint, chassis: chassis))
        XCTAssertFalse(restored.saveBlueprint(blueprint, chassis: chassis))
        let completed = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(restored))
        XCTAssertEqual(completed.workshopBlueprint, blueprint)
        XCTAssertEqual(completed.workshopChassis, chassis)
    }

    func testMalformedWorkshopFieldsKeepValidRanksAndProgress() throws {
        let data = Data("""
        {"schemaVersion":2,"scrap":72,"runs":7,"permanentUpgrades":{"hp":99,"might":-2,"regen":"bad",
         "greed":2,"unknownUpgrade":45},"workshopBlueprint":false}
        """.utf8)
        var progress = try JSONDecoder().decode(PilotProgress.self, from: data)

        XCTAssertNil(progress.workshopBlueprint)
        XCTAssertEqual(progress.permanentUpgrades, [.hp: 5, .greed: 2])
        XCTAssertEqual(progress.scrap, 72)
        XCTAssertEqual(progress.runs, 7)
        XCTAssertTrue(progress.refundPermanentUpgrades())
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(progress)) as? [String: Any])
        XCTAssertEqual(saved["permanentUpgrades"] as? [String: Int], ["unknownUpgrade": 45])
    }

    func testPermanentBonusesMatchMaximumWorkshopRanks() {
        let upgrades = Dictionary(uniqueKeysWithValues: PermanentUpgradeID.allCases.map { ($0, Int.max) })
        let bonuses = PermanentBonuses(upgrades: upgrades)
        XCTAssertEqual(bonuses.maxHealth, 50)
        XCTAssertEqual(bonuses.damage, 0.25, accuracy: 1e-10)
        XCTAssertEqual(bonuses.armor, 3)
        XCTAssertEqual(bonuses.regeneration, 0.6, accuracy: 1e-10)
        XCTAssertEqual(bonuses.moveSpeed, 0.12, accuracy: 1e-10)
        XCTAssertEqual(bonuses.cooldownReduction, 0.09, accuracy: 1e-10)
        XCTAssertEqual(bonuses.area, 0.15, accuracy: 1e-10)
        XCTAssertEqual(bonuses.duration, 0.15, accuracy: 1e-10)
        XCTAssertEqual(bonuses.pickupRadius, 0.45, accuracy: 1e-10)
        XCTAssertEqual(bonuses.experience, 0.25, accuracy: 1e-10)
        XCTAssertEqual(bonuses.luck, 0.24, accuracy: 1e-10)
        XCTAssertEqual(bonuses.scrap, 0.5, accuracy: 1e-10)
        XCTAssertEqual(bonuses.criticalChance, 0.06, accuracy: 1e-10)
        XCTAssertEqual(bonuses.overdriveStart, 50)
        XCTAssertEqual(bonuses.overdriveCharge, 0.10, accuracy: 1e-10)
        XCTAssertEqual(bonuses.rerolls, 5)
        XCTAssertEqual(bonuses.banishes, 3)
        XCTAssertEqual(bonuses.revives, 2)
    }

    private func result(phase: BattlePhase, map: MapID = .rust, kills: Int, bosses: Int, scrap: Int,
                        elapsed: Double = 290, level: Int = 8, relaysCaptured: Int = 0) -> BattleResult {
        BattleResult(phase: phase, map: map, robot: .iskra, elapsed: elapsed, kills: kills,
                     bossesDefeated: bosses, scrap: scrap, level: level, relaysCaptured: relaysCaptured)
    }
}
