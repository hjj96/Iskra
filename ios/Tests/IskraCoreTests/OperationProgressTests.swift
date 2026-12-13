import Foundation
import XCTest
@testable import IskraCore

final class OperationProgressTests: XCTestCase {
    func testOperationDefinitionsUseTheOriginalSeedsAndObjectives() {
        XCTAssertEqual(OperationID.allCases, [.beacon, .intercept, .distributor])
        XCTAssertEqual(OperationID.allCases.map { $0.data.map }, [.rust, .orbit, .spillway])
        XCTAssertEqual(OperationID.allCases.map { $0.data.seed }, [0x156802, 0x27de41, 0x383c62])
        XCTAssertEqual(OperationID.allCases.map { $0.data.duration }, [360, 420, 480])
        XCTAssertEqual(OperationID.allCases.map { $0.data.progressTarget }, [2, 2, 60])
        XCTAssertEqual(OperationID.experienceMultiplier, 1.7)
        XCTAssertEqual(OperationID.firstClearReward, 30)
    }

    func testFirstCampaignEndingAndRequiredBossVictoriesUnlockOperations() {
        var pilot = PilotProgress()
        for operation in OperationID.allCases {
            XCTAssertFalse(pilot.isOperationUnlocked(operation))
            XCTAssertEqual(pilot.operationUnlockNote(for: operation), OperationID.beacon.data.unlockNote)
        }
        XCTAssertTrue(pilot.record(battle(.withdrawn, on: .rust, bosses: 0), runID: UUID()))
        XCTAssertTrue(pilot.isOperationUnlocked(.beacon))
        XCTAssertFalse(pilot.isOperationUnlocked(.intercept))
        XCTAssertEqual(pilot.operationUnlockNote(for: .intercept), OperationID.intercept.data.unlockNote)
        XCTAssertFalse(pilot.isOperationUnlocked(.distributor))

        XCTAssertTrue(pilot.record(battle(.defeated, on: .rust, bosses: 1), runID: UUID()))
        XCTAssertTrue(pilot.isOperationUnlocked(.intercept))
        XCTAssertFalse(pilot.isUnlocked(MapID.orbit))
        for map in [MapID.rust, .cryo, .neon] {
            XCTAssertTrue(pilot.record(battle(.victory, on: map, bosses: map.data.bosses.count), runID: UUID()))
        }
        XCTAssertTrue(pilot.record(battle(.defeated, on: .orbit, bosses: 4), runID: UUID()))
        XCTAssertFalse(pilot.isOperationUnlocked(.distributor))
        XCTAssertTrue(pilot.record(battle(.victory, on: .orbit, bosses: MapID.orbit.data.bosses.count), runID: UUID()))
        XCTAssertTrue(pilot.isOperationUnlocked(.distributor))
        XCTAssertFalse(pilot.isUnlocked(MapID.spillway))
        XCTAssertFalse(pilot.selectMap(.spillway))
    }

    func testAllAttemptsUpdateIndependentBestsAndOnlyFirstClearBanksScrap() throws {
        var pilot = PilotProgress()
        XCTAssertTrue(pilot.record(battle(.withdrawn, on: .rust, bosses: 0), runID: UUID()))
        let first = try XCTUnwrap(pilot.recordOperation(operation(.withdrawn, elapsed: 120, progress: 1, hp: 100), runID: UUID()))
        XCTAssertEqual(first.reward, 0)
        XCTAssertEqual(first.record, OperationRecord(attempts: 1, bestTime: 120, bestProgress: 1))

        let unmet = try XCTUnwrap(pilot.recordOperation(operation(.requirements, elapsed: 360, progress: 1, hp: 82), runID: UUID()))
        XCTAssertEqual(unmet.record, OperationRecord(attempts: 2, bestTime: 360, bestProgress: 1))
        let clearID = UUID()
        let clear = operation(.complete, elapsed: 360, progress: 2, hp: 41)
        let credited = try XCTUnwrap(pilot.recordOperation(clear, runID: clearID))
        XCTAssertEqual(credited.reward, 30)
        XCTAssertEqual(credited.record, OperationRecord(attempts: 3, clears: 1, bestTime: 360, bestProgress: 2, bestHp: 41))
        let better = try XCTUnwrap(pilot.recordOperation(operation(.complete, elapsed: 360, progress: 2, hp: 66), runID: UUID()))
        XCTAssertEqual(better.reward, 0)
        XCTAssertEqual(better.record.bestHp, 66)

        let stored = try JSONEncoder().encode(pilot)
        var restored = try JSONDecoder().decode(PilotProgress.self, from: stored)
        XCTAssertNil(restored.recordOperation(clear, runID: clearID))
        XCTAssertFalse(restored.record(battle(.withdrawn, on: .rust, bosses: 0), runID: clearID))
        XCTAssertEqual(restored.operationRecord(for: .beacon).attempts, 4)
        XCTAssertEqual(restored.scrap, 30)
        XCTAssertEqual(restored.runs, 1)
        XCTAssertEqual(restored.bestBosses(on: .rust), 0)
    }

    func testLockedAndMalformedResultsDoNotConsumeAnAttemptReceipt() {
        var pilot = PilotProgress()
        let runID = UUID()
        let clear = operation(.complete, elapsed: 360, progress: 2, hp: 60)
        XCTAssertNil(pilot.recordOperation(clear, runID: runID))
        XCTAssertTrue(pilot.record(battle(.withdrawn, on: .rust, bosses: 0), runID: UUID()))

        let malformed = [
            operation(.complete, elapsed: 300, progress: 2, hp: 60),
            operation(.complete, elapsed: 360, progress: 1, hp: 60),
            operation(.complete, elapsed: 360, progress: 2, hp: 0),
            operation(.defeat, elapsed: 90, progress: 1, hp: 35),
            operation(.escaped, elapsed: 90, progress: 1, hp: 35),
            operation(.withdrawn, elapsed: .nan, progress: 0, hp: 10),
            operation(.withdrawn, elapsed: 12, progress: 1.5, hp: 10),
        ]
        for result in malformed {
            XCTAssertNil(pilot.recordOperation(result, runID: runID))
        }
        XCTAssertEqual(pilot.operationRecord(for: .beacon), OperationRecord())
        XCTAssertEqual(pilot.recordOperation(clear, runID: runID)?.reward, 30)
    }

    func testCampaignReceiptCannotAlsoBeSettledAsAnOperation() {
        var pilot = PilotProgress()
        let identifier = UUID()
        XCTAssertTrue(pilot.record(battle(.withdrawn, on: .rust, bosses: 0), runID: identifier))
        XCTAssertNil(pilot.recordOperation(operation(.complete, elapsed: 360, progress: 2, hp: 70), runID: identifier))
        XCTAssertEqual(pilot.scrap, 0)
        XCTAssertEqual(pilot.operationRecord(for: .beacon).attempts, 0)
    }

    func testOperationBattlePayloadCannotUpdateCampaignProgressOrTransferFieldScrap() {
        var pilot = PilotProgress()
        XCTAssertTrue(pilot.record(battle(.withdrawn, on: .rust, bosses: 0), runID: UUID()))
        let outcome = operation(.withdrawn, elapsed: 140, progress: 1, hp: 80)
        let wrapper = BattleResult(phase: .withdrawn, map: .rust, robot: .iskra, elapsed: 140, kills: 18,
                                   bossesDefeated: 0, scrap: 999, level: 12, operation: outcome)
        let receipt = UUID()
        XCTAssertFalse(pilot.record(wrapper, runID: receipt))
        XCTAssertEqual(pilot.recordOperation(outcome, runID: receipt)?.record.attempts, 1)
        XCTAssertEqual(pilot.scrap, 0)
        XCTAssertEqual(pilot.runs, 1)
    }

    func testInterceptEscapeAndFractionalDistributorHoldKeepSeparateRecords() throws {
        let data = Data(#"{"schemaVersion":2,"runs":5,"bestByMap":{"rust":1},"clearedMaps":["rust","cryo","neon","orbit"]}"#.utf8)
        var pilot = try JSONDecoder().decode(PilotProgress.self, from: data)
        let escaped = OperationResult(operation: .intercept, outcome: .escaped, elapsed: 335, progress: 1,
                                      level: 13, kills: 30, hp: 72)
        XCTAssertEqual(pilot.recordOperation(escaped, runID: UUID())?.record,
                       OperationRecord(attempts: 1, bestTime: 335, bestProgress: 1))

        for (elapsed, progress) in [(240.0, 12.75), (220.0, 13.25)] {
            let withdrawn = OperationResult(operation: .distributor, outcome: .withdrawn, elapsed: elapsed,
                                            progress: progress, level: 12, kills: 25, hp: 70)
            XCTAssertEqual(pilot.recordOperation(withdrawn, runID: UUID())?.reward, 0)
        }
        XCTAssertEqual(pilot.operationRecord(for: .distributor),
                       OperationRecord(attempts: 2, bestTime: 240, bestProgress: 13.25))
        XCTAssertEqual(pilot.operationRecord(for: .beacon), OperationRecord())
        XCTAssertEqual(pilot.scrap, 0)
    }

    func testMigrationRetainsPriorClearEvenIfAttemptCounterAndOtherRecordsAreDamaged() throws {
        let data = Data(#"{"schemaVersion":1,"scrap":91,"runs":4,"operations":{"beacon":{"attempts":null,"clears":1,"bestTime":360,"bestProgress":"bad","bestHp":40},"intercept":false,"future":{"attempts":7}}}"#.utf8)
        var pilot = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertEqual(pilot.operationRecord(for: .beacon), OperationRecord(attempts: 1, clears: 1, bestTime: 360, bestHp: 40))
        XCTAssertEqual(pilot.operationRecord(for: .intercept), OperationRecord())
        XCTAssertEqual(pilot.recordOperation(operation(.complete, elapsed: 360, progress: 2, hp: 50), runID: UUID())?.reward, 0)
        XCTAssertEqual(pilot.scrap, 91)
        XCTAssertEqual(pilot.runs, 4)

        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pilot)) as? [String: Any])
        let records = try XCTUnwrap(saved["operations"] as? [String: [String: Any]])
        XCTAssertEqual(records["future"]?["attempts"] as? Int, 7)
    }

    private func battle(_ phase: BattlePhase, on map: MapID, bosses: Int) -> BattleResult {
        BattleResult(phase: phase, map: map, robot: .iskra, elapsed: 300, kills: bosses + 3,
                     bossesDefeated: bosses, scrap: 0, level: 2)
    }

    private func operation(_ outcome: OperationOutcome, elapsed: Double, progress: Double, hp: Double) -> OperationResult {
        OperationResult(operation: .beacon, outcome: outcome, elapsed: elapsed, progress: progress,
                        level: 12, kills: 18, hp: hp)
    }
}
