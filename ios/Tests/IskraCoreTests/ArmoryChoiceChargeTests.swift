import Foundation
import XCTest
@testable import IskraCore

final class ArmoryChoiceChargeTests: XCTestCase {
    func testFixedQuickSortieOpeningKeepsItsChargeForEveryPrototype() throws {
        for robot in RobotID.allCases {
            let battle = Battle(robot: robot, seed: 7, configuration: .init(quickSortie: true), armoryEnabled: true,
                                permanentUpgrades: .init(upgrades: [.reroll: 1, .banish: 1]))
            levelUp(battle)
            let opening = battle.snapshot
            XCTAssertEqual(opening.armoryChoices.count, 3, robot.rawValue)
            XCTAssertEqual(opening.rerollsRemaining, 1)
            assertNoReroll(battle)
            let rejected = try XCTUnwrap(opening.banishableArmoryChoices.first)
            XCTAssertTrue(battle.banish(rejected))
            XCTAssertEqual(battle.snapshot.armoryChoices.count, 2)
            XCTAssertEqual(battle.snapshot.banishedArmoryChoiceKeys, [rejected.banishKey])
            XCTAssertEqual(battle.snapshot.banishesRemaining, 0)
            XCTAssertTrue(battle.snapshot.banishableArmoryChoices.isEmpty)
            assertNoReroll(battle)
        }
    }

    func testReorderingThreePerksDoesNotSpendAndLastPerkRemainsSelectable() throws {
        let battle = Battle(seed: 7, startingLoadout: try fullLoadout(level: Armory.campaignLevelLimit),
                            permanentUpgrades: .init(upgrades: [.reroll: 1, .banish: 3]), startingChassis: try fullChassis())
        battle.drop(.experience, at: battle.position, value: 1_000)
        battle.step(seconds: 1 / 60, movement: .zero)
        let first = try XCTUnwrap(battle.snapshot.banishableArmoryChoices.first)
        XCTAssertTrue(battle.banish(first))
        XCTAssertEqual(battle.snapshot.armoryChoices.count, 3)
        assertNoReroll(battle)
        XCTAssertTrue(battle.banish(try XCTUnwrap(battle.snapshot.banishableArmoryChoices.first)))
        let perk = try XCTUnwrap(battle.snapshot.armoryChoices.first)
        for _ in 0..<6 {
            guard let next = battle.snapshot.armoryChoices.first(where: { $0.kind == perk.kind }) else { break }
            battle.choose(next)
        }
        XCTAssertEqual(battle.snapshot.armoryChoices.count, 1)
        let last = try XCTUnwrap(battle.snapshot.armoryChoices.first)
        XCTAssertEqual(battle.snapshot.banishesRemaining, 1)
        XCTAssertTrue(battle.snapshot.banishableArmoryChoices.isEmpty)
        XCTAssertFalse(battle.banish(last))
        XCTAssertEqual(battle.snapshot.banishesRemaining, 1)
        XCTAssertEqual(battle.snapshot.armoryChoices, [last])
        assertNoReroll(battle)
        battle.choose(last)
        XCTAssertEqual(battle.snapshot.armoryChoices.first?.level, last.level + 1)
    }

    func testMixedExpeditionOfferAllowsOnlyTheRankAndNeverChargesForFillers() throws {
        let battle = Battle(seed: 350, permanentUpgrades: .init(upgrades: [.banish: 1]), startingSupplementalExpedition: .dock)
        battle.armoryLoadout = try fullLoadout(level: Armory.operationLevelLimit, lowerBlaster: true)
        battle.applyChassis(try fullChassis())
        levelUp(battle)
        let mixed = battle.snapshot
        let rank = try XCTUnwrap(mixed.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        XCTAssertEqual(mixed.banishableArmoryChoices, [rank])
        XCTAssertEqual(mixed.armoryChoices.count, 3)
        for choice in mixed.armoryChoices where choice != rank {
            XCTAssertFalse(battle.banish(choice))
            XCTAssertEqual(mixed, battle.snapshot)
        }
        XCTAssertTrue(battle.banish(rank))
        let fillers = battle.snapshot
        XCTAssertEqual(fillers.banishesRemaining, 1)
        XCTAssertEqual(fillers.banishedArmoryChoiceKeys, [rank.banishKey])
        XCTAssertTrue(fillers.banishableArmoryChoices.isEmpty)
        XCTAssertEqual(fillers.armoryChoices.count, 3)
        for choice in fillers.armoryChoices {
            guard case .expeditionFiller = choice.kind else { return XCTFail("Expected an expedition filler") }
            XCTAssertFalse(battle.banish(choice))
            XCTAssertEqual(fillers, battle.snapshot)
        }
        battle.choose(try XCTUnwrap(fillers.armoryChoices.first))
        XCTAssertEqual(battle.snapshot.phase, .playing)
    }

    func testPreviewAndPaidDrawAgreeAndDoNotAlterGoalHistoryOnInspection() {
        let battle = Battle(seed: 91, permanentUpgrades: .init(upgrades: [.reroll: 1]), startingBuildGoal: .weapon(.blaster))
        levelUp(battle)
        let signature = battle.currentCheckpointMoment()?.signature
        let before = battle.snapshot
        XCTAssertTrue(before.canRerollArmoryChoices)
        XCTAssertEqual(battle.currentCheckpointMoment()?.signature, signature)
        XCTAssertTrue(battle.rerollArmoryChoices())
        let after = battle.snapshot
        XCTAssertFalse(Set(after.armoryChoices.map(\.id)).subtracting(before.armoryChoices.map(\.id)).isEmpty)
        XCTAssertEqual(after.rerollsRemaining, 0)
        XCTAssertEqual(after.buildGoal?.misses, before.buildGoal?.misses)
        assertNoReroll(battle)
    }

    func testRejectedOpeningDrawIsNotJournaledAndOldPaidRepeatStillReplays() throws {
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 7,
                                           configuration: .init(waveIntervalScale: 0.35, quickSortie: true),
                                           permanentUpgrades: .init(upgrades: [.reroll: 2]))
        let battle = setup.makeBattle(runID: UUID())
        for _ in 0..<1_500 {
            let state = battle.snapshot
            if state.phase == .choosingUpgrade { break }
            let target = state.pickups.first { $0.kind == .experience }?.position ?? state.enemies.first?.position ?? .zero
            let dx = target.x - state.playerPosition.x, dy = target.y - state.playerPosition.y
            let distance = max(1, hypot(dx, dy))
            battle.step(seconds: 1 / 30, movement: .init(x: dx / distance, y: dy / distance))
        }
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        assertNoReroll(battle)
        let restored = try XCTUnwrap(battle.makeCheckpoint()).restore()
        XCTAssertEqual(restored.snapshot, battle.snapshot)

        // Recreate a pre-fix journal in which the first reroll spent a charge for the same three modules.
        battle.recordCheckpointCommand(.reroll)
        XCTAssertTrue(battle.replayArmoryReroll())
        let checkpoint = try XCTUnwrap(battle.makeCheckpoint())
        XCTAssertThrowsError(try checkpoint.restore(), "Current journals cannot pay for an unchanged offer")
        let bytes = try JSONEncoder().encode(checkpoint)
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var timeline = try XCTUnwrap(Data(base64Encoded: XCTUnwrap(archive["timeline"] as? String)))
        timeline[timeline.count - 1] = 6 // Original command tag, before reroll validation.
        archive["timeline"] = timeline.base64EncodedString()
        let oldData = try JSONSerialization.data(withJSONObject: archive)
        let legacy = try JSONDecoder().decode(BattleCheckpoint.self, from: oldData).restore()
        XCTAssertEqual(legacy.snapshot.armoryChoices, restored.snapshot.armoryChoices)
        XCTAssertEqual(legacy.snapshot.rerollsRemaining, 1)
        assertNoReroll(legacy)
        // No intervening frame. The first new command follows an old command packet.
        legacy.choose(try XCTUnwrap(legacy.snapshot.armoryChoices.first))
        let mixed = try XCTUnwrap(legacy.makeCheckpoint()).restore()
        XCTAssertEqual(mixed.snapshot, legacy.snapshot)
    }

    private func assertNoReroll(_ battle: Battle, file: StaticString = #filePath, line: UInt = #line) {
        let before = battle.snapshot
        let signature = battle.currentCheckpointMoment()?.signature
        XCTAssertFalse(before.canRerollArmoryChoices, file: file, line: line)
        XCTAssertFalse(battle.rerollArmoryChoices(), file: file, line: line)
        XCTAssertEqual(battle.currentCheckpointMoment()?.signature, signature, file: file, line: line)
        XCTAssertEqual(battle.snapshot, before, file: file, line: line)
    }

    private func levelUp(_ battle: Battle) {
        battle.drop(.experience, at: battle.position, value: 10)
        battle.step(seconds: 1 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
    }

    private func fullChassis() throws -> ChassisBuild {
        let modules = try ChassisPart.allCases.map {
            try XCTUnwrap(ChassisModule(part: $0, rank: ChassisBuild.maxRank, branch: $0 == .back ? .c : .a))
        }
        return try XCTUnwrap(ChassisBuild(modules: modules))
    }

    private func fullLoadout(level: Int, lowerBlaster: Bool = false) throws -> RobotLoadout {
        let mounts = try [(WeaponID.blaster, MountSlot.armR), (.flamer, .armL), (.missiles, .shR),
                          (.drones, .shL), (.mines, .back), (.deflector, .chest)].map { weapon, slot in
            try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: lowerBlaster && weapon == .blaster ? level - 1 : level))
        }
        return try XCTUnwrap(RobotLoadout(weapons: mounts))
    }
}
