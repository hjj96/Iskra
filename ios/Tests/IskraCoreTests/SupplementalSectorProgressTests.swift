import Foundation
import XCTest
@testable import IskraCore

final class SupplementalSectorProgressTests: XCTestCase {
    func testFoundryUsesNativeHiveClearAndLegacyCoreMilestone() throws {
        let beforeCore = Data(#"{"schemaVersion":2,"bestByMap":{"hive":4},"clearedMaps":["rust","cryo","neon","orbit"]}"#.utf8)
        var progress = try JSONDecoder().decode(PilotProgress.self, from: beforeCore)
        let foundry = SupplementalSectorID.foundry
        XCTAssertFalse(progress.isUnlocked(foundry))
        XCTAssertEqual(progress.supplementalSectorUnlockNote(for: foundry), foundry.definition.unlock.requirementText)

        let run = BattleResult(phase: .victory, map: .hive, robot: .iskra, elapsed: 920, kills: 250,
                               bossesDefeated: 5, scrap: 19, level: 30)
        XCTAssertTrue(progress.record(run, runID: UUID()))
        XCTAssertTrue(progress.isUnlocked(foundry))
        XCTAssertNil(progress.supplementalSectorUnlockNote(for: foundry))
        XCTAssertEqual(progress.scrap, 19)
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertTrue(restored.isUnlocked(foundry))

        let oldBadge = Data(#"{"prototypeMilestones":["win"],"scrap":33}"#.utf8)
        let legacy = try JSONDecoder().decode(PilotProgress.self, from: oldBadge)
        XCTAssertTrue(legacy.isUnlocked(foundry))
        XCTAssertFalse(legacy.isUnlocked(SupplementalSectorID.dock))
        XCTAssertEqual(legacy.scrap, 33)
    }

    func testDockUsesCryoSluiceDefeatRatherThanOrbitDockkeeperOrSighting() throws {
        let prior = Data(#"{"schemaVersion":2,"bestByMap":{"cryo":3,"orbit":3},"clearedMaps":["rust"]}"#.utf8)
        var profile = try JSONDecoder().decode(PilotProgress.self, from: prior)
        let dock = SupplementalSectorID.dock
        XCTAssertTrue(profile.isUnlocked(CampaignProtocol.dockDrive))
        XCTAssertFalse(profile.isUnlocked(dock))

        let seen = EncounterObservation(source: .campaign(.cryo), enemies: [], variants: [],
                                        bosses: [.sluice], defeatedBosses: [])
        XCTAssertTrue(profile.recordEncounters(seen))
        XCTAssertFalse(profile.isUnlocked(dock))
        let defeated = EncounterObservation(source: .campaign(.cryo), enemies: [], variants: [],
                                            bosses: [], defeatedBosses: [.sluice])
        XCTAssertTrue(profile.recordEncounters(defeated))
        XCTAssertTrue(profile.isUnlocked(dock))
        XCTAssertNil(profile.supplementalSectorUnlockNote(for: dock))
        XCTAssertEqual(profile.bestBosses(on: .cryo), 3)
        XCTAssertEqual(profile.scrap, 0)
        XCTAssertFalse(profile.isUnlocked(SupplementalSectorID.foundry))
    }

    func testSavedExtraArenaRecordsCannotCreateCampaignMasteryOrGuideUnlocks() throws {
        let legacy = Data("""
        {"schemaVersion":2,"bestByMap":{"foundry":5,"dock":5},"clearedMaps":["foundry","dock"],
        "campaignMastery":{"foundry":["iskra"],"dock":["osa"]},"scrap":73}
        """.utf8)
        let profile = try JSONDecoder().decode(PilotProgress.self, from: legacy)
        XCTAssertEqual(profile.campaignProtocolMastery.sectorsCleared, 0)
        XCTAssertEqual(profile.campaignProtocolMastery.prototypesUsed, 0)
        XCTAssertFalse(profile.isUnlocked(CampaignProtocol.calibration))
        XCTAssertFalse(profile.isUnlocked(MapID.cryo))
        XCTAssertFalse(profile.isUnlocked(SupplementalSectorID.foundry))
        XCTAssertFalse(profile.isUnlocked(SupplementalSectorID.dock))
        XCTAssertEqual(profile.scrap, 73)
    }
}
