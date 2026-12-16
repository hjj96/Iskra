import Foundation
import XCTest
@testable import IskraCore

final class BattleCheckpointTests: XCTestCase {
    func testCampaignRoundTripRetainsInitialRulesAndContinuesDeterministically() throws {
        let trigon = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: 7))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [trigon]))
        let setup = BattleCheckpoint.Setup(map: .cryo, robot: .iskra, seed: UInt64.max - 6, startingLoadout: loadout,
                                           permanentUpgrades: .init(upgrades: [.hp: 2, .od: 1]),
                                           startingBuildGoal: .weapon(.volt), startingCampaignProtocol: .reserve,
                                           unlockedCampaignProtocols: [.reserve])
        let runID = UUID()
        let battle = setup.makeBattle(runID: runID)
        battle.setChassisAssemblyReducedMotion(true)
        battle.setPrototypeOverdriveViewport(.init(center: .init(x: 24, y: -4), halfExtent: .init(x: 278, y: 465)))
        battle.setTriangleDockOffsets(.init(primary: .init(x: 9, y: 11)), for: .armR)
        XCTAssertTrue(battle.setBuildGoal(.weapon(.cryo)))
        for frame in 0..<165 {
            stepMovement(battle, frame: frame)
        }
        XCTAssertEqual(battle.snapshot.campaignProtocol, .reserve)
        XCTAssertEqual(battle.snapshot.buildGoal?.goal, .weapon(.cryo))
        XCTAssertNotEqual(battle.snapshot.playerPosition, .zero)

        let saved = try roundTrip(battle)
        XCTAssertEqual(saved.runID, runID)
        XCTAssertEqual(saved.elapsed, battle.snapshot.hud.elapsed, accuracy: 1e-8)
        let restored = try saved.restore()
        assertSameState(battle, restored)
        // A newly attached scene can have different viewport, mount and motion settings.
        // Clear all three before the next tick to cover appending to a restored journal.
        for fight in [battle, restored] {
            fight.setPrototypeOverdriveViewport(nil)
            fight.setTriangleDockOffsets(nil, for: .armR)
            fight.setChassisAssemblyReducedMotion(false)
        }
        for frame in 165..<270 {
            stepMovement(battle, frame: frame)
            stepMovement(restored, frame: frame)
        }
        assertSameState(battle, restored)
        let nextSave = try roundTrip(restored)
        XCTAssertEqual(nextSave.runID, runID)
        let secondSession = try nextSave.restore()
        assertSameState(restored, secondSession)
        XCTAssertNil(secondSession.armory.triangleDockOffsets[.armR])
    }

    func testQuickSortieRestoresHammerAndHisPendingTrophyWithoutPayingTwice() throws {
        let tank = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .tank }).blueprint
        let configuration = BattleConfiguration(bossTimeScale: 0.025, bossHealthScale: 0.02, waveIntervalScale: 0.35,
                                                quickSortie: true, offersHammerSalvage: true)
        let setup = BattleCheckpoint.Setup(map: .rust, robot: tank.robot, seed: 42, configuration: configuration,
                                           startingLoadout: tank.loadout, startingChassis: tank.chassis)
        let battle = setup.makeBattle(runID: UUID())
        var frame = 0
        while frame < 360 && battle.snapshot.hud.boss != .hammer {
            steerTowardEncounter(battle, frame: frame)
            frame += 1
        }
        XCTAssertEqual(battle.snapshot.hud.boss, .hammer)
        XCTAssertNotNil(battle.snapshot.hud.bossTransition)
        let midBoss = try roundTrip(battle).restore()
        assertSameState(battle, midBoss)
        while frame < 600 && !battle.snapshot.hammerSalvagePending {
            steerTowardEncounter(battle, frame: frame)
            steerTowardEncounter(midBoss, frame: frame)
            frame += 1
        }
        assertSameState(battle, midBoss)
        XCTAssertTrue(midBoss.snapshot.hammerSalvagePending)
        XCTAssertEqual(midBoss.snapshot.hud.bossesDefeated, 1)

        let pending = try roundTrip(midBoss).restore()
        assertSameState(battle, pending)
        XCTAssertTrue(pending.snapshot.hammerSalvagePending)
        XCTAssertTrue(pending.installHammerDrive(.legs))
        XCTAssertEqual(pending.snapshot.chassis?.hammerDrive, .legs)
        XCTAssertFalse(pending.snapshot.hammerSalvagePending)
        let receiptCheckpoint = try roundTrip(pending)
        let fitted = try receiptCheckpoint.restore()
        assertSameState(pending, fitted)
        fitted.withdraw()
        let receipt = try XCTUnwrap(fitted.snapshot.result)
        XCTAssertTrue(receipt.isQuickSortie)
        XCTAssertEqual(receipt.bossesDefeated, 1)
        XCTAssertNil(fitted.makeCheckpoint())

        var profile = PilotProgress()
        XCTAssertTrue(profile.recordPrototypeMilestones([.survivedTenMinutes]))
        XCTAssertTrue(profile.record(receipt, runID: receiptCheckpoint.runID))
        var reloadedProfile = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(reloadedProfile.hasSettledCampaignRun(receiptCheckpoint.runID))
        XCTAssertFalse(reloadedProfile.record(receipt, runID: receiptCheckpoint.runID))
        XCTAssertEqual(reloadedProfile.scrap, profile.scrap)
    }

    func testRestoringFinalMontageKeepsWinningAndRewardedBuildsDistinct() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 12))
        let config = BattleConfiguration(bossTimeScale: 0.02, bossHealthScale: 0.001, waveIntervalScale: 1_000,
                                         restBetweenBosses: 0, quickSortie: true)
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 42, configuration: config,
                                           startingLoadout: weapons, startingChassis: ChassisBuild())
        let battle = setup.makeBattle(runID: UUID())
        for frame in 0..<1_800 {
            if battle.snapshot.hud.bossesDefeated == BattleConfiguration.quickSortieBosses.count { break }
            steerTowardEncounter(battle, frame: frame)
        }
        XCTAssertNotNil(battle.snapshot.chassisAssembly)
        let checkpoint = try roundTrip(battle)
        let restored = try checkpoint.restore()
        assertSameState(battle, restored)
        for run in [battle, restored] {
            for _ in 0..<15 where run.snapshot.result == nil { run.step(seconds: 1, movement: .zero) }
        }
        let result = try XCTUnwrap(restored.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result, battle.snapshot.result)
        let winning = try XCTUnwrap(result.winningBuild)
        let awarded = try XCTUnwrap(result.lastCombatBuild)
        XCTAssertLessThan(winning.chassis.totalRanks, awarded.chassis.totalRanks)
        var profile = PilotProgress()
        XCTAssertTrue(profile.record(result, runID: checkpoint.runID))
        XCTAssertFalse(profile.record(result, runID: checkpoint.runID))
        XCTAssertEqual(profile.lastCombatBuild, awarded)
        XCTAssertEqual(profile.scrap, result.scrap)
    }

    func testUnacceptedUpgradeOfferAndRerollSurviveRestart() throws {
        let tank = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .tank }).blueprint
        let setup = BattleCheckpoint.Setup(map: .rust, robot: tank.robot, seed: 42,
                                           configuration: .init(bossTimeScale: 1_000, waveIntervalScale: 0.35, quickSortie: true),
                                           startingLoadout: tank.loadout, permanentUpgrades: .init(upgrades: [.reroll: 2]),
                                           startingChassis: tank.chassis)
        let battle = setup.makeBattle(runID: UUID())
        for frame in 0..<1_500 {
            if battle.snapshot.phase == .choosingUpgrade { break }
            steerTowardEncounter(battle, frame: frame)
        }
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertTrue(battle.rerollArmoryChoices())
        let originalChoice = try XCTUnwrap(battle.snapshot.armoryChoices.first)
        let restored = try roundTrip(battle).restore()
        assertSameState(battle, restored)
        XCTAssertEqual(restored.snapshot.rerollsRemaining, 1)
        let restoredChoice = try XCTUnwrap(restored.snapshot.armoryChoices.first)
        XCTAssertEqual(restoredChoice, originalChoice)
        battle.choose(originalChoice)
        restored.choose(restoredChoice)
        for _ in 0..<180 {
            battle.step(seconds: 1.0 / 60, movement: .zero)
            restored.step(seconds: 1.0 / 60, movement: .zero)
        }
        assertSameState(battle, restored)
    }

    func testInvalidJournalIsRejectedRatherThanReturningAPartialBattle() throws {
        let battle = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 82).makeBattle(runID: UUID())
        battle.step(seconds: 1.0 / 60, movement: .init(x: 0.6, y: -0.5))
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        let encoded = try JSONEncoder().encode(checkpoint)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let cases: [(String, Any, BattleCheckpoint.RestoreError)] = [
            ("version", 10_000, .unsupportedVersion),
            ("elapsed", 7_201.0, .invalidData),
            ("timeline", Data([0xff]).base64EncodedString(), .invalidData),
            ("timeline", Data().base64EncodedString(), .diverged)
        ]
        for (key, value, expected) in cases {
            var decoded = original
            decoded[key] = value
            let damaged = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONSerialization.data(withJSONObject: decoded))
            XCTAssertThrowsError(try damaged.restore()) { error in
                XCTAssertEqual(error as? BattleCheckpoint.RestoreError, expected, key)
            }
        }
    }

    func testOldInFlightUpgradeReopensEvenIfSuspendedBeforeTheFirstNewFrame() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR, level: 12, evolution: .longcurve, variant: "return-bus"))
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 261,
            configuration: .init(bossTimeScale: 100, waveIntervalScale: 0.42),
            startingLoadout: try XCTUnwrap(RobotLoadout(weapons: [mount])))
        let old = setup.makeBattle(runID: UUID())
        old.replaysPreviousArmory = true
        for _ in 0..<540 {
            old.step(seconds: 1.0 / 60, movement: .zero)
            if old.snapshot.projectiles.contains(where: { $0.style == .triangle }) { break }
        }
        XCTAssertTrue(old.snapshot.projectiles.contains { $0.style == .triangle })
        old.setTriangleDockOffsets(.init(primary: .init(x: 10, y: -2)), for: .armR)
        let data = try JSONEncoder().encode(roundTrip(old))
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // All of the identical idle ticks are stored as a single packet.
        var bytes = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(archive["timeline"] as? String)))
        XCTAssertEqual(bytes.first, 9)
        bytes[0] = 7
        archive["timeline"] = bytes.base64EncodedString()
        let save = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONSerialization.data(withJSONObject: archive))
        let resumed = try save.restore()
        XCTAssertTrue(resumed.armory.triangleDockOffsets.isEmpty)
        XCTAssertFalse(resumed.snapshot.projectiles.contains { $0.style == .triangle })
        let immediate = try roundTrip(resumed).restore()
        XCTAssertEqual(immediate.snapshot.loadout?[.armR], mount)
        assertSameState(resumed, immediate)
        for run in [immediate, resumed] {
            for _ in 0..<150 { run.step(seconds: 1.0 / 60, movement: .init(x: 0.5, y: 1)) }
        }
        assertSameState(resumed, try roundTrip(immediate).restore())
    }

    func testEditedUnusedDockOffsetIsRejected() throws {
        let battle = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 82).makeBattle(runID: UUID())
        battle.step(seconds: 1.0 / 60, movement: .zero)
        battle.setTriangleDockOffsets(.init(primary: .init(x: 10, y: -2)), for: .armR)
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        // The last dock packet ends with the primary y coordinate and a missing secondary flag.
        // Flip the y sign so the packet is readable but would change the next simulation step.
        let encoded = try JSONEncoder().encode(checkpoint)
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let timeline = try XCTUnwrap(archive["timeline"] as? String)
        var bytes = try XCTUnwrap(Data(base64Encoded: timeline))
        bytes[bytes.count - 2] ^= 0x80
        archive["timeline"] = bytes.base64EncodedString()
        let edited = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONSerialization.data(withJSONObject: archive))
        XCTAssertThrowsError(try edited.restore()) { error in
            XCTAssertEqual(error as? BattleCheckpoint.RestoreError, .diverged)
        }
    }

    private func roundTrip(_ battle: Battle) throws -> BattleCheckpoint {
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        return try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(checkpoint))
    }

    private func assertSameState(_ first: Battle, _ second: Battle, file: StaticString = #filePath, line: UInt = #line) {
        let a = first.snapshot, b = second.snapshot
        XCTAssertEqual(a.phase, b.phase, file: file, line: line)
        XCTAssertEqual(a.visualTime, b.visualTime, file: file, line: line)
        XCTAssertEqual(a.hud, b.hud, file: file, line: line)
        XCTAssertEqual(a.playerPosition, b.playerPosition, file: file, line: line)
        XCTAssertEqual(a.playerOrientation, b.playerOrientation, file: file, line: line)
        XCTAssertEqual(a.dashCharges, b.dashCharges, file: file, line: line)
        XCTAssertEqual(a.loadout, b.loadout, file: file, line: line)
        XCTAssertEqual(a.chassis, b.chassis, file: file, line: line)
        XCTAssertEqual(a.chassisAssembly, b.chassisAssembly, file: file, line: line)
        XCTAssertEqual(a.enemies, b.enemies, file: file, line: line)
        XCTAssertEqual(a.projectiles, b.projectiles, file: file, line: line)
        XCTAssertEqual(a.pickups, b.pickups, file: file, line: line)
        XCTAssertEqual(a.telegraphs, b.telegraphs, file: file, line: line)
        XCTAssertEqual(a.bossPose, b.bossPose, file: file, line: line)
        XCTAssertEqual(a.armoryChoices, b.armoryChoices, file: file, line: line)
        XCTAssertEqual(a.goldTrophies, b.goldTrophies, file: file, line: line)
        XCTAssertEqual(a.hammerSalvageOrigin, b.hammerSalvageOrigin, file: file, line: line)
        XCTAssertEqual(a.hammerCracks, b.hammerCracks, file: file, line: line)
        XCTAssertEqual(a.result, b.result, file: file, line: line)
    }

    private func stepMovement(_ battle: Battle, frame: Int) {
        if let choice = battle.snapshot.armoryChoices.first { battle.choose(choice) }
        let turn = Double(frame / 31) * 0.8
        let move = Vector2(x: cos(turn), y: sin(turn))
        let seconds = frame.isMultiple(of: 3) ? 1.0 / 40 : 1.0 / 60
        battle.step(seconds: seconds, movement: move, dash: frame.isMultiple(of: 43))
    }

    private func steerTowardEncounter(_ battle: Battle, frame: Int) {
        let state = battle.snapshot
        if let choice = state.armoryChoices.first { battle.choose(choice) }
        let target = state.enemies.first(where: { $0.boss == .hammer })?.position
            ?? state.pickups.first(where: { $0.kind == .experience })?.position
            ?? state.enemies.first?.position
            ?? .init(x: 35, y: 40)
        let dx = target.x - state.playerPosition.x, dy = target.y - state.playerPosition.y
        let distance = hypot(dx, dy)
        let move = Vector2(x: dx / max(distance, 1), y: dy / max(distance, 1))
        battle.step(seconds: 1.0 / 30, movement: move, dash: frame.isMultiple(of: 36) && distance > 150)
    }
}
