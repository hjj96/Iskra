import Foundation
import XCTest
@testable import IskraCore

final class WorkshopIsolationTests: XCTestCase {
    func testNamedPracticeResultCannotUseCampaignMapOrConsumeItsReceiptID() throws {
        let battle = Battle(seed: 55, startingPracticeScenario: .swarm)
        XCTAssertTrue(battle.snapshot.isPractice)
        battle.withdraw()
        let practice = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(practice.map, .rust)
        XCTAssertEqual(practice.phase, .withdrawn)
        XCTAssertTrue(practice.isPractice)
        XCTAssertEqual(practice.scrap, 0)
        XCTAssertNil(practice.finalTrophy)

        let runID = UUID()
        var progress = PilotProgress()
        let original = progress
        XCTAssertFalse(progress.record(practice, runID: runID))
        XCTAssertEqual(progress, original)

        let campaign = BattleResult(phase: .withdrawn, map: .rust, robot: .iskra, elapsed: 10,
                                    kills: 1, bossesDefeated: 0, scrap: 12, level: 1)
        XCTAssertFalse(campaign.isPractice)
        XCTAssertTrue(progress.record(campaign, runID: runID))
        XCTAssertEqual(progress.runs, 1)
        XCTAssertEqual(progress.scrap, 12)
    }

    func testEquippedWorkshopBuildCannotBecomeCampaignDiscoveriesOrExport() throws {
        let gear = try evolvedBuild()
        let battle = Battle(seed: 55, startingLoadout: gear.loadout, startingChassis: gear.chassis,
                            startingPracticeScenario: .swarm)
        battle.time = 610
        let practice = battle.snapshot
        XCTAssertTrue(practice.isPractice)
        XCTAssertFalse(practice.enemies.isEmpty)
        XCTAssertEqual(practice.loadout, gear.loadout)
        XCTAssertEqual(practice.chassis, gear.chassis)
        XCTAssertTrue(PrototypeMilestone.observed(in: practice).isEmpty)
        XCTAssertNil(WorkshopRunBuild(snapshot: practice, robot: .iskra, isCampaign: true))
        XCTAssertEqual(DevelopmentProgress(snapshot: practice).mode, .practice)
        var tracker = EncounterTracker(source: .campaign(.rust))
        XCTAssertNil(tracker.observe(practice))

        let campaign = Battle(seed: 55, startingLoadout: gear.loadout, startingChassis: gear.chassis)
        let snapshot = campaign.snapshot
        XCTAssertFalse(snapshot.isPractice)
        XCTAssertTrue(PrototypeMilestone.observed(in: snapshot).contains(.evolvedWeapon))
        XCTAssertNotNil(WorkshopRunBuild(snapshot: snapshot, robot: .iskra, isCampaign: true))
        XCTAssertFalse(try XCTUnwrap(tracker.observe(snapshot)).evolutions.isEmpty)
    }

    func testSupplementalArenasKeepRouteResultsOutOfEveryCampaignWrite() throws {
        let gear = try evolvedBuild()
        var profile = PilotProgress()
        XCTAssertTrue(profile.saveBlueprint(gear.loadout, chassis: gear.chassis, robot: .iskra))
        let saved = try XCTUnwrap(WorkshopBlueprint(name: "Текущая сборка", loadout: gear.loadout, chassis: gear.chassis))
        XCTAssertTrue(profile.saveWorkshopBuild(saved))
        let baseline = profile

        for arena in SupplementalSectorID.allCases {
            XCTAssertFalse(profile.isUnlocked(arena))
            let battle = Battle(seed: arena.practiceSeed, startingLoadout: gear.loadout,
                                permanentUpgrades: PermanentBonuses(upgrades: [.hp: 2, .od: 1]),
                                startingChassis: gear.chassis, startingPracticeScenario: .swarm,
                                startingOperation: .beacon, startingBuildGoal: .weapon(.blaster),
                                startingCampaignProtocol: .reserve, unlockedCampaignProtocols: [.reserve],
                                startingSupplementalArena: arena)
            let start = battle.snapshot
            XCTAssertTrue(start.isPractice)
            XCTAssertEqual(start.supplementalArena?.id, arena)
            XCTAssertEqual(start.loadout, gear.loadout)
            XCTAssertEqual(start.chassis, gear.chassis)
            XCTAssertEqual(start.dashCapacity, 1 + Int(gear.chassis.stats.number(.dashCharges)))
            XCTAssertEqual(start.hud.maxHealth, RobotID.iskra.data.maxHealth + gear.chassis.stats.number(.maxHp).rounded())
            XCTAssertNil(start.operation)
            XCTAssertNil(start.buildGoal)
            XCTAssertNil(start.campaignProtocol)
            XCTAssertNil(start.abilityTrial)

            let firstEnemy = try XCTUnwrap(battle.units.firstIndex { $0.kind != nil })
            battle.units[firstEnemy].health = 0
            battle.reapDestroyedUnits()
            let afterKill = battle.snapshot
            XCTAssertGreaterThan(afterKill.hud.kills, start.hud.kills)
            XCTAssertTrue(afterKill.pickups.isEmpty)
            XCTAssertTrue(afterKill.editionFinds.isEmpty)
            XCTAssertTrue(afterKill.editionEvents.isEmpty)
            XCTAssertNil(afterKill.editionReserve)
            XCTAssertNil(afterKill.operationTrophy)
            XCTAssertEqual(afterKill.goldTrophies, 0)
            XCTAssertEqual(afterKill.hud.level, start.hud.level)
            XCTAssertEqual(afterKill.hud.scrap, 0)
            XCTAssertTrue(PrototypeMilestone.observed(in: afterKill).isEmpty)
            var notebook = EncounterTracker(source: .campaign(.rust))
            XCTAssertNil(notebook.observe(afterKill))
            XCTAssertNil(WorkshopRunBuild(snapshot: afterKill, robot: .iskra, isCampaign: true))

            let route = arena.definition.route
            battle.position = BattlePoint(x: route.cache.x, y: route.cache.y)
            battle.step(seconds: 1 / 60, movement: .zero)
            XCTAssertEqual(battle.snapshot.supplementalArena?.cacheCollected, true)
            XCTAssertEqual(battle.snapshot.hud.scrap, 0)
            battle.position = BattlePoint(x: route.beacon.x, y: route.beacon.y)
            battle.step(seconds: 1 / 60, movement: .zero)
            let result = try XCTUnwrap(battle.snapshot.result)
            XCTAssertEqual(result.phase, .victory)
            XCTAssertEqual(result.supplementalArena?.id, arena)
            XCTAssertEqual(result.supplementalArena?.isComplete, true)
            XCTAssertTrue(result.isPractice)
            XCTAssertEqual(result.scrap, 0)
            XCTAssertEqual(result.relaysCaptured, 0)
            XCTAssertNil(result.operation)
            XCTAssertNil(result.finalTrophy)
            XCTAssertEqual(battle.snapshot.loadout, gear.loadout)
            XCTAssertEqual(battle.snapshot.chassis, gear.chassis)
            XCTAssertEqual(result.level, start.hud.level)
            XCTAssertFalse(profile.record(result, runID: UUID()))
            XCTAssertEqual(profile, baseline)
            XCTAssertFalse(profile.isUnlocked(arena))

            var comparison = WorkshopComparison()
            comparison.select(saved, for: .a)
            let attempt = try XCTUnwrap(comparison.run(.a)).attempt
            comparison.record(result, for: attempt)
            XCTAssertNil(comparison.result(.a))
        }
        let reopened = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(reopened, baseline)
    }

    private func evolvedBuild() throws -> (loadout: RobotLoadout, chassis: ChassisBuild) {
        let evolution = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let weapon = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: Armory.campaignLevelLimit,
                                                  evolution: evolution))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [weapon]))
        var chassis = ChassisBuild(robot: .iskra)
        XCTAssertTrue(chassis.setWorkshopForm(.assault))
        return (loadout, chassis)
    }
}
