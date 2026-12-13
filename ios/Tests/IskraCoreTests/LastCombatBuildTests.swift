import Foundation
import XCTest
@testable import IskraCore

final class LastCombatBuildTests: XCTestCase {
    func testSettlementsArchiveTheRealSectorAndRejectAnOlderReplayAfterReload() throws {
        var profile = try legacyProfile()
        XCTAssertNil(profile.lastCombatBuild)
        let draftChassis = ChassisBuild(robot: .pepel).forWorkshop()
        XCTAssertTrue(profile.saveBlueprint(RobotLoadout(), chassis: draftChassis, robot: .pepel))
        let existing = try XCTUnwrap(WorkshopBlueprint(name: "Чертёж", robot: .pepel, loadout: .init(), chassis: draftChassis))
        XCTAssertTrue(profile.saveWorkshopBuild(existing))

        let campaign = Battle(map: .cryo, robot: .osa, seed: 11, armoryEnabled: true)
        campaign.health = 1
        _ = campaign.addShot(side: .hostile, from: campaign.position, direction: .zero, speed: 0,
                             damage: 30, life: 2, radius: 3)
        campaign.step(seconds: 1 / 60, movement: .zero)
        let campaignResult = try XCTUnwrap(campaign.snapshot.result)
        XCTAssertEqual(campaignResult.phase, .defeated)
        let campaignID = UUID()
        XCTAssertTrue(profile.record(campaignResult, runID: campaignID))
        XCTAssertEqual(profile.lastCombatBuild?.location, .campaign(.cryo))
        XCTAssertEqual(profile.lastCombatBuild?.robot, .osa)

        let expedition = Battle(seed: 14, startingSupplementalExpedition: .dock)
        expedition.withdraw()
        let expeditionResult = try XCTUnwrap(expedition.snapshot.result)
        XCTAssertEqual(expeditionResult.phase, .withdrawn)
        let expeditionID = UUID()
        let beforeExpedition = profile.scrap
        let settlement = try XCTUnwrap(profile.recordSupplementalExpedition(expeditionResult, runID: expeditionID))
        XCTAssertEqual(profile.scrap, beforeExpedition + settlement.reward)
        let latest = try XCTUnwrap(profile.lastCombatBuild)
        XCTAssertEqual(latest.location, .expedition(.dock))
        XCTAssertEqual(latest.location.displayName, SupplementalSectorID.dock.definition.name)
        XCTAssertEqual(latest.loadout, expedition.snapshot.loadout)

        var reloaded = try reopen(profile)
        XCTAssertEqual(reloaded.lastCombatBuild, latest)
        XCTAssertFalse(reloaded.record(campaignResult, runID: campaignID))
        XCTAssertNil(reloaded.recordSupplementalExpedition(expeditionResult, runID: expeditionID))
        XCTAssertEqual(reloaded, profile)
        XCTAssertEqual(reloaded.workshopBlueprint, RobotLoadout())
        XCTAssertEqual(reloaded.workshopChassis, draftChassis)
        XCTAssertEqual(reloaded.workshopRobot, .pepel)
        XCTAssertEqual(reloaded.savedWorkshopBuilds, [existing])

        let copy = try XCTUnwrap(latest.named(latest.suggestedName))
        let secondCopy = try XCTUnwrap(latest.named(latest.suggestedName))
        XCTAssertNotEqual(copy.id, secondCopy.id)
        XCTAssertTrue(reloaded.saveWorkshopBuild(copy, replacingExisting: false))
        XCTAssertEqual(reloaded.savedWorkshopBuilds, [copy, existing])
        XCTAssertEqual(reloaded.lastCombatBuild, latest)
    }

    func testOnlyEligibleTerminalRunsCanReplaceTheArchive() throws {
        var profile = try legacyProfile()
        let campaign = Battle(seed: 20, armoryEnabled: true)
        XCTAssertNil(campaign.snapshot.result)
        campaign.withdraw()
        let result = try XCTUnwrap(campaign.snapshot.result)
        XCTAssertTrue(profile.record(result, runID: UUID()))
        let latest = try XCTUnwrap(profile.lastCombatBuild)
        let operations = Battle(seed: 21, startingOperation: .beacon)
        let trialModes = [Battle(seed: 22, sandbox: true), Battle(seed: 23, startingPracticeScenario: .swarm),
                          Battle(seed: 24, startingAbilityTrial: .stun), Battle(seed: 25, startingSupplementalArena: .dock)]
        for practice in trialModes {
            practice.withdraw()
            let practiceResult = try XCTUnwrap(practice.snapshot.result)
            XCTAssertTrue(practiceResult.isPractice)
            XCTAssertNil(practiceResult.lastCombatBuild)
            XCTAssertFalse(profile.record(practiceResult, runID: UUID()))
        }
        operations.step(seconds: 1 / 60, movement: .zero)
        operations.withdraw()
        let operation = try XCTUnwrap(operations.snapshot.result)
        XCTAssertNil(operation.lastCombatBuild)
        XCTAssertNotNil(profile.recordOperation(try XCTUnwrap(operation.operation), runID: UUID()))

        let legacy = Battle(seed: 26)
        legacy.withdraw()
        let oldResult = try XCTUnwrap(legacy.snapshot.result)
        XCTAssertNil(oldResult.lastCombatBuild)
        XCTAssertTrue(profile.record(oldResult, runID: UUID()))
        XCTAssertEqual(profile.lastCombatBuild, latest)
    }

    func testInvalidArchiveDoesNotDiscardOtherSaveFields() throws {
        var profile = try legacyProfile()
        let battle = Battle(seed: 11, armoryEnabled: true)
        battle.withdraw()
        XCTAssertTrue(profile.record(try XCTUnwrap(battle.snapshot.result), runID: UUID()))
        let named = try XCTUnwrap(profile.lastCombatBuild?.named("Сборка"))
        XCTAssertTrue(profile.saveWorkshopBuild(named))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
        var archive = try XCTUnwrap(json["lastCombatBuild"] as? [String: Any])
        archive["location"] = ["campaign": ["_0": "spillway"]]
        json["lastCombatBuild"] = archive
        let recovered = try JSONDecoder().decode(PilotProgress.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(recovered.lastCombatBuild)
        XCTAssertEqual(recovered.savedWorkshopBuilds, [named])
        XCTAssertEqual(recovered.scrap, profile.scrap)
        XCTAssertEqual(recovered.runs, profile.runs)
        XCTAssertEqual(recovered.sectorRecord(on: .rust), profile.sectorRecord(on: .rust))
    }

    private func legacyProfile() throws -> PilotProgress {
        let json = #"{"schemaVersion":1,"runs":2,"scrap":17,"bestByMap":{"rust":5,"cryo":4},"clearedMaps":["rust"]}"#
        return try JSONDecoder().decode(PilotProgress.self, from: Data(json.utf8))
    }

    private func reopen(_ profile: PilotProgress) throws -> PilotProgress {
        try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
    }
}
