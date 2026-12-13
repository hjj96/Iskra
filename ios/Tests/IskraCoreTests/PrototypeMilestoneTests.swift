import Foundation
import XCTest
@testable import IskraCore

final class PrototypeMilestoneTests: XCTestCase {
    func testSnapshotReducerUsesActualChassisAndInstalledEvolution() throws {
        var standard = RobotLoadout()
        XCTAssertTrue(standard.equip(.cryo, level: 12))
        let before = Battle(seed: 30, startingLoadout: standard, startingChassis: ChassisBuild(robot: .omega))
        before.time = 599.99
        XCTAssertTrue(PrototypeMilestone.observed(in: before.snapshot).isEmpty)

        let chassis = try XCTUnwrap(ChassisBuild(modules: try [
            XCTUnwrap(ChassisModule(part: .core, rank: 3, branch: .a)),
            XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .c)),
            XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .c)),
        ]))
        let evolved = try XCTUnwrap(EquippedWeapon(weapon: .cryo, slot: .armR, level: 12, evolution: .cryofork))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [evolved]))
        let after = Battle(seed: 30, startingLoadout: loadout, startingChassis: chassis)
        after.time = 600
        XCTAssertEqual(PrototypeMilestone.observed(in: after.snapshot), [.reachedAssault, .survivedTenMinutes, .evolvedWeapon])
    }

    func testOnlyCompleteHiveVictoryQualifiesForSwarmCoreMilestone() {
        func observed(_ phase: BattlePhase, map: MapID, bosses: Int) -> Set<PrototypeMilestone> {
            let result = BattleResult(phase: phase, map: map, robot: .iskra, elapsed: 900, kills: 12,
                                      bossesDefeated: bosses, scrap: 80, level: 3)
            return PrototypeMilestone.observed(form: nil, elapsed: result.elapsed, loadout: nil, result: result)
        }
        XCTAssertEqual(observed(.victory, map: .hive, bosses: 5), [.survivedTenMinutes, .defeatedSwarmCore])
        XCTAssertEqual(observed(.defeated, map: .hive, bosses: 4), [.survivedTenMinutes])
        XCTAssertEqual(observed(.withdrawn, map: .hive, bosses: 5), [.survivedTenMinutes])
        XCTAssertEqual(observed(.victory, map: .hive, bosses: 4), [.survivedTenMinutes])
        XCTAssertEqual(observed(.victory, map: .rust, bosses: 5), [.survivedTenMinutes])
        XCTAssertFalse(PrototypeMilestone.observed(form: nil, elapsed: .infinity, loadout: nil, result: nil).contains(.survivedTenMinutes))
    }

    func testMilestonesPersistSourceRewardsExactlyOnceAndRespectPlayableFlags() throws {
        var progress = PilotProgress()
        let milestones = Set(PrototypeMilestone.allCases)
        for milestone in milestones { XCTAssertFalse(progress.meetsPrototypeUnlock(milestone.robot)) }
        XCTAssertFalse(progress.recordPrototypeMilestones([]))
        XCTAssertTrue(progress.recordPrototypeMilestones([.reachedAssault, .survivedTenMinutes]))
        XCTAssertEqual(progress.scrap, 250)
        XCTAssertTrue(progress.recordPrototypeMilestones(milestones))
        XCTAssertEqual(progress.scrap, 970)
        XCTAssertEqual(progress.runs, 0)
        for milestone in milestones {
            XCTAssertTrue(progress.meetsPrototypeUnlock(milestone.robot))
            XCTAssertEqual(progress.isUnlocked(milestone.robot), milestone.robot.data.isImplemented)
        }

        let data = try JSONEncoder().encode(progress)
        var recovered = try JSONDecoder().decode(PilotProgress.self, from: data)
        XCTAssertEqual(recovered.prototypeMilestones, milestones)
        XCTAssertFalse(recovered.recordPrototypeMilestones(milestones))
        XCTAssertEqual(recovered.scrap, 970)
    }

    func testOldAndMixedSavesStillPreserveExistingProgress() throws {
        let older = #"{"schemaVersion":1,"selectedRobot":"osa","scrap":17,"bestByMap":{"rust":1}}"#
        let old = try JSONDecoder().decode(PilotProgress.self, from: Data(older.utf8))
        XCTAssertEqual(old.scrap, 17)
        XCTAssertEqual(old.selectedRobot, .osa)
        XCTAssertTrue(old.prototypeMilestones.isEmpty)

        let damaged = #"{"schemaVersion":2,"scrap":250,"prototypeMilestones":["form3",42,"survive10",null,"futureUnlock"],"discoveredEditionKeys":["blaster/far-lens"]}"#
        var profile = try JSONDecoder().decode(PilotProgress.self, from: Data(damaged.utf8))
        XCTAssertEqual(profile.prototypeMilestones, [.reachedAssault, .survivedTenMinutes])
        XCTAssertEqual(profile.discoveredEditionKeys, ["blaster/far-lens"])
        XCTAssertFalse(profile.recordPrototypeMilestones([.reachedAssault]))
        XCTAssertEqual(profile.scrap, 250)
        let roundTrip = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
        XCTAssertEqual(roundTrip["prototypeMilestones"] as? [String], ["form3", "futureUnlock", "survive10"])
    }
}
