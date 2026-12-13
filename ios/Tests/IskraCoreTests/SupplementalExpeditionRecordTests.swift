import Foundation
import XCTest
@testable import IskraCore

final class SupplementalExpeditionRecordTests: XCTestCase {
    func testArchivesIndependentBestsAndReloadRejectsDuplicateAndCrossModeReceipts() throws {
        var profile = try legacyProfile()
        let runID = UUID()
        let first = receipt(.dock, phase: .defeated, time: 160, level: 4, kills: 12, scrap: 19, bosses: [.dockkeeper])
        let second = receipt(.dock, phase: .withdrawn, time: 120, level: 7, kills: 25, scrap: 11)
        XCTAssertEqual(profile.supplementalExpeditionRecord(for: .dock).attempts, 0)
        let banked = try XCTUnwrap(profile.recordSupplementalExpedition(first, runID: runID))
        XCTAssertEqual(banked.reward, 19)
        XCTAssertEqual(banked.record.defeatedBosses, [.dockkeeper])
        XCTAssertTrue(profile.isUnlocked(CampaignProtocol.dockDrive))
        XCTAssertEqual(profile.bossStatus(.dockkeeper, on: .orbit), .unknown)
        XCTAssertNotNil(profile.recordSupplementalExpedition(second, runID: UUID()))

        var reloaded = try reopen(profile)
        let record = reloaded.supplementalExpeditionRecord(for: .dock)
        XCTAssertEqual(record.attempts, 2)
        XCTAssertEqual(record.clears, 0)
        XCTAssertEqual(record.bestTime, 160)
        XCTAssertEqual(record.bestLevel, 7)
        XCTAssertEqual(record.bestKills, 25)
        XCTAssertEqual(record.bestBosses, 1)
        XCTAssertEqual(record.defeatedBosses, [.dockkeeper])
        XCTAssertEqual(reloaded.supplementalExpeditionRecord(for: .foundry).attempts, 0)
        XCTAssertNil(reloaded.recordSupplementalExpedition(first, runID: runID))
        XCTAssertFalse(reloaded.record(campaignWithdrawal(), runID: runID))
        XCTAssertNil(reloaded.recordOperation(beaconWithdrawal(), runID: runID))
        XCTAssertEqual(reloaded.scrap, 47)
        XCTAssertEqual(reloaded.runs, 2)
        XCTAssertEqual(reloaded.campaignProtocolMastery.sectorsCleared, 0)
    }

    func testFoundryAndOrbitBothGiveTheWardenAwardExactlyOnce() throws {
        let defeat = receipt(.foundry, phase: .defeated, time: 370, level: 14, kills: 60, scrap: 8, bosses: [.warden])
        let orbitEncounter = EncounterObservation(source: .campaign(.orbit), enemies: [], variants: [],
                                                   bosses: [.warden], defeatedBosses: [.warden])
        let orbitClear = BattleResult(phase: .victory, map: .orbit, robot: .iskra, elapsed: 950,
                                      kills: 270, bossesDefeated: 5, scrap: 10, level: 22)
        for orbitFirst in [false, true] {
            var profile = try legacyProfile(coreWin: true)
            XCTAssertFalse(profile.isOperationUnlocked(.distributor))
            if orbitFirst {
                XCTAssertTrue(profile.recordEncounters(orbitEncounter))
                XCTAssertEqual(profile.scrap, 237)
            }
            let settlement = try XCTUnwrap(profile.recordSupplementalExpedition(defeat, runID: UUID()))
            XCTAssertEqual(settlement.reward, orbitFirst ? 8 : 228)
            XCTAssertEqual(profile.scrap, 245)
            XCTAssertTrue(profile.isOperationUnlocked(.distributor))
            XCTAssertEqual(profile.bestBosses(on: .orbit), 0)
            XCTAssertEqual(profile.sectorRecord(on: .orbit).attempts, 0)
            XCTAssertTrue(profile.completedRobots(on: .orbit).isEmpty)
            if !orbitFirst { XCTAssertTrue(profile.recordEncounters(orbitEncounter)) }
            XCTAssertEqual(profile.scrap, 245)
            XCTAssertTrue(profile.record(orbitClear, runID: UUID()))
            XCTAssertEqual(profile.scrap, 255)
        }
    }

    func testDockCoreWinEnablesGlobalWinWithoutAwardingHiveClearOrMastery() throws {
        var profile = try legacyProfile()
        XCTAssertFalse(profile.isUnlocked(SupplementalSectorID.foundry))
        XCTAssertFalse(profile.isUnlocked(RobotID.omega))
        XCTAssertFalse(profile.isUnlocked(MapID.hive))
        let dockLineup = SupplementalSectorID.dock.definition.bossSchedule.map(\.id)
        let dock = receipt(.dock, phase: .victory, time: 1_235, level: 23, kills: 410, scrap: 90, bosses: dockLineup)
        let dockSettlement = try XCTUnwrap(profile.recordSupplementalExpedition(dock, runID: UUID()))
        XCTAssertEqual(dockSettlement.reward, 690)
        XCTAssertEqual(dockSettlement.record.clears, 1)
        XCTAssertTrue(profile.isUnlocked(SupplementalSectorID.foundry))
        XCTAssertTrue(profile.isUnlocked(RobotID.omega))
        XCTAssertTrue(profile.isUnlocked(CampaignProtocol.coreShield))
        XCTAssertTrue(profile.isUnlocked(CampaignProtocol.dockDrive))
        XCTAssertFalse(profile.isUnlocked(MapID.hive))
        XCTAssertEqual(profile.bestBosses(on: .hive), 0)
        XCTAssertTrue(profile.completedRobots(on: .hive).isEmpty)
        XCTAssertFalse(profile.recordPrototypeMilestones([.defeatedSwarmCore]))
        var restored = try reopen(profile)
        let foundryLineup = SupplementalSectorID.foundry.definition.bossSchedule.map(\.id)
        let foundry = receipt(.foundry, phase: .victory, time: 1_225, level: 26, kills: 425, scrap: 95, bosses: foundryLineup)
        let foundrySettlement = try XCTUnwrap(restored.recordSupplementalExpedition(foundry, runID: UUID()))
        XCTAssertEqual(foundrySettlement.reward, 315)
        XCTAssertEqual(restored.scrap, 1_022)
        XCTAssertEqual(restored.runs, 2)
    }

    func testInvalidOrLockedReceiptsDoNotBankScrapOrConsumeTheRunID() throws {
        var profile = try legacyProfile()
        let runID = UUID()
        let foundryLocked = receipt(.foundry, phase: .defeated, time: 500, level: 10, kills: 55, scrap: 70, bosses: [.warden])
        let wrongBoss = receipt(.dock, phase: .withdrawn, time: 900, level: 10, kills: 100, scrap: 99, bosses: [.reaper])
        let falseVictory = receipt(.dock, phase: .victory, time: 900, level: 10, kills: 100, scrap: 99, bosses: [.dockkeeper])
        let duplicateBoss = receipt(.dock, phase: .withdrawn, time: 900, level: 10, kills: 100, scrap: 99,
                                    bosses: [.dockkeeper, .dockkeeper])
        let practice = receipt(.dock, phase: .withdrawn, time: 90, level: 10, kills: 10, scrap: 90, isPractice: true)
        let before = profile
        for invalid in [foundryLocked, wrongBoss, falseVictory, duplicateBoss, practice] {
            XCTAssertNil(profile.recordSupplementalExpedition(invalid, runID: runID))
        }
        XCTAssertEqual(profile, before)
        let valid = receipt(.dock, phase: .withdrawn, time: 8, level: 1, kills: 0, scrap: 2)
        XCTAssertFalse(profile.record(valid, runID: runID))
        XCTAssertEqual(profile.recordSupplementalExpedition(valid, runID: runID)?.reward, 2)
    }

    func testExistingOperationAndCampaignReceiptsPreventExpeditionReplays() throws {
        var profile = try legacyProfile()
        let campaignID = UUID()
        let operationID = UUID()
        XCTAssertTrue(profile.record(campaignWithdrawal(), runID: campaignID))
        XCTAssertNotNil(profile.recordOperation(beaconWithdrawal(), runID: operationID))
        let cargo = receipt(.dock, phase: .withdrawn, time: 9, level: 1, kills: 0, scrap: 4)
        XCTAssertNil(profile.recordSupplementalExpedition(cargo, runID: campaignID))
        XCTAssertNil(profile.recordSupplementalExpedition(cargo, runID: operationID))
        XCTAssertEqual(profile.supplementalExpeditionRecord(for: .dock).attempts, 0)
    }

    func testMigrationSalvagesValidExpeditionRecordsAndReceiptIDs() throws {
        let recorded = UUID()
        let save = Data("""
        {"schemaVersion":2,"runs":2,"scrap":84,"bestByMap":{"cryo":4},"clearedMaps":["rust"],
        "supplementalExpeditionRecords":{"foundry":false,"dock":{"attempts":2,"clears":0,
        "bestTime":1e100,"bestLevel":4,"bestKills":25,"bestBosses":1,"defeatedBosses":["dockkeeper",7,"futureBoss"]}},
        "recordedSupplementalExpeditions":["bad-id","\(recorded.uuidString)",false]}
        """.utf8)
        var profile = try JSONDecoder().decode(PilotProgress.self, from: save)
        let record = profile.supplementalExpeditionRecord(for: .dock)
        XCTAssertEqual(record.bestTime, 0)
        XCTAssertEqual(record.bestLevel, 4)
        XCTAssertEqual(record.bestKills, 25)
        XCTAssertEqual(record.defeatedBosses, [.dockkeeper])
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(profile), as: UTF8.self).contains("futureBoss"))
        XCTAssertNil(profile.recordSupplementalExpedition(receipt(.dock, phase: .withdrawn, time: 1,
                                                                  level: 1, kills: 0, scrap: 5), runID: recorded))
        XCTAssertEqual(profile.scrap, 84)
    }

    private func legacyProfile(coreWin: Bool = false) throws -> PilotProgress {
        let milestones = coreWin ? #"["win"]"# : "[]"
        let save = Data("""
        {"schemaVersion":2,"runs":2,"scrap":17,"bestByMap":{"cryo":4},"clearedMaps":["rust","cryo","neon"],
        "prototypeMilestones":\(milestones)}
        """.utf8)
        return try JSONDecoder().decode(PilotProgress.self, from: save)
    }

    private func reopen(_ profile: PilotProgress) throws -> PilotProgress {
        try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
    }

    private func receipt(_ sector: SupplementalSectorID, phase: BattlePhase, time: Double,
                         level: Int, kills: Int, scrap: Int, bosses: [BossID] = [], isPractice: Bool = false) -> BattleResult {
        let expedition = SupplementalExpeditionResult(id: sector, cacheCollected: false, beaconReached: false,
                                                      defeatedBosses: bosses)
        return BattleResult(phase: phase, map: .rust, robot: .iskra, elapsed: time, kills: kills,
                            bossesDefeated: bosses.count, scrap: scrap, level: level,
                            supplementalExpedition: expedition, isPractice: isPractice)
    }

    private func campaignWithdrawal() -> BattleResult {
        BattleResult(phase: .withdrawn, map: .rust, robot: .iskra, elapsed: 7, kills: 3,
                     bossesDefeated: 0, scrap: 2, level: 1)
    }

    private func beaconWithdrawal() -> OperationResult {
        OperationResult(operation: .beacon, outcome: .withdrawn, elapsed: 8, progress: 0, level: 1, kills: 2, hp: 100)
    }
}
