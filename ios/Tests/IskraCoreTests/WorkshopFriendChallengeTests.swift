import Foundation
import XCTest
@testable import IskraCore

final class WorkshopFriendChallengeTests: XCTestCase {
    func testBenchmarkVictoryCreatesShareableChallenge() throws {
        let rig = WorkshopReadyBuild.bastionSnake.blueprint
        let scenario = WorkshopFriendChallenge.scenario
        var chassis = rig.chassis
        chassis.hammerDrive = .legs
        let build = try XCTUnwrap(WorkshopBlueprint(name: "Бастион друга", robot: rig.robot, loadout: rig.loadout, chassis: chassis))
        let battle = Battle(map: scenario.map, robot: build.robot, seed: 1, configuration: .friendChallenge,
                            startingLoadout: build.loadout, startingChassis: build.chassis, startingPracticeScenario: scenario)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        XCTAssertEqual(battle.units[boss].health, 5_940)
        battle.units[boss].health = 0
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let result = try XCTUnwrap(battle.snapshot.result)
        let challenge = try XCTUnwrap(WorkshopFriendChallenge(build: build, result: result))
        let code = try challenge.code()
        XCTAssertTrue(WorkshopFriendChallenge.recognizes(code))
        let restored = try WorkshopFriendChallenge.decode(code)
        XCTAssertEqual(restored, challenge)
        XCTAssertEqual(restored.build.loadout.weapons.map(\.slot), build.loadout.weapons.map(\.slot))
        XCTAssertEqual(restored.build.chassis.hammerDrive, .legs)
        XCTAssertEqual(restored.outcome(for: restored.build, result: result), .tied)
        XCTAssertEqual(try WorkshopFriendChallenge.decode("iskra://challenge?" + code), challenge)
    }

    func testWeaponAndChassisOptionsChangeOneInstalledPieceAtTheSameRank() throws {
        let challenge = try fixture()
        let base = challenge.build
        XCTAssertEqual(challenge.changeCount(in: base), 0)
        let occupied = try XCTUnwrap(base.loadout.weapons.first)
        let weapon = try XCTUnwrap(challenge.weaponReplacements(in: occupied.slot).first)
        let withWeapon = try XCTUnwrap(challenge.replacing(weapon: weapon))
        XCTAssertNotEqual(withWeapon.loadout, base.loadout)
        XCTAssertEqual(withWeapon.loadout.weapons.map(\.slot), base.loadout.weapons.map(\.slot))
        XCTAssertEqual(withWeapon.loadout[occupied.slot]?.level, occupied.level)
        XCTAssertEqual(challenge.changeCount(in: withWeapon), 1)

        let module = try XCTUnwrap(challenge.chassisReplacements(for: .legs).first)
        let withModule = try XCTUnwrap(challenge.replacing(module: module))
        XCTAssertEqual(withModule.chassis[.legs].rank, base.chassis[.legs].rank)
        XCTAssertEqual(challenge.changeCount(in: withModule), 1)
        let double = try XCTUnwrap(WorkshopBlueprint(name: base.name, robot: base.robot,
                                                      loadout: withWeapon.loadout, chassis: withModule.chassis))
        XCTAssertEqual(challenge.changeCount(in: double), 2)
        XCTAssertNil(challenge.outcome(for: double, result: receipt(for: base.robot, seconds: 12)))
    }

    func testRejectsExtraPowerViaRankRarityMountOrderOrTrophy() throws {
        let challenge = try fixture()
        let base = challenge.build
        let reordered = try XCTUnwrap(RobotLoadout(weapons: Array(base.loadout.weapons.reversed())))
        let moved = try XCTUnwrap(WorkshopBlueprint(name: base.name, robot: base.robot, loadout: reordered, chassis: base.chassis))
        XCTAssertNil(challenge.changeCount(in: moved))

        var chassis = base.chassis
        chassis.hammerDrive = .arms
        let trophy = try XCTUnwrap(WorkshopBlueprint(name: base.name, robot: base.robot, loadout: base.loadout, chassis: chassis))
        XCTAssertNil(challenge.changeCount(in: trophy))

        var loadout = base.loadout
        XCTAssertTrue(loadout.rankUp(try XCTUnwrap(base.loadout.weapons.first).weapon))
        let ranked = try XCTUnwrap(WorkshopBlueprint(name: base.name, robot: base.robot, loadout: loadout, chassis: base.chassis))
        XCTAssertNil(challenge.changeCount(in: ranked))

        let mount = try XCTUnwrap(base.loadout[.armL])
        let legendary = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: mount.slot, level: mount.level, variant: "heavy-kernel"))
        let rarerLoadout = try XCTUnwrap(RobotLoadout(weapons: base.loadout.weapons.map { $0.slot == mount.slot ? legendary : $0 }))
        let rarer = try XCTUnwrap(WorkshopBlueprint(name: base.name, robot: base.robot, loadout: rarerLoadout, chassis: base.chassis))
        XCTAssertNil(challenge.changeCount(in: rarer))
        XCTAssertNil(challenge.replacing(weapon: legendary))
    }

    func testResultComparisonUsesTheScenarioSeedAndDisplayedHundredths() throws {
        let challenge = try fixture()
        let base = challenge.build
        func outcome(_ seconds: Double, phase: BattlePhase = .victory, seed: UInt64 = WorkshopFriendChallenge.scenario.seed)
            -> WorkshopFriendChallenge.Outcome? {
            challenge.outcome(for: base, result: receipt(for: base.robot, seconds: seconds, phase: phase, seed: seed))
        }
        XCTAssertEqual(outcome(19.99), .faster)
        XCTAssertEqual(outcome(20.003), .tied)
        XCTAssertEqual(outcome(20.01), .slower)
        XCTAssertEqual(outcome(15, phase: .withdrawn), .unfinished)
        XCTAssertNil(outcome(15, seed: 1))
        XCTAssertNil(WorkshopFriendChallenge(build: base, result: receipt(for: base.robot, seconds: 15, rules: nil)))
        XCTAssertNil(WorkshopFriendChallenge(build: base, result: receipt(for: base.robot, seconds: 15, phase: .defeated)))
    }

    func testCorruptOrNewerChallengeCanBeRecognizedAndRejected() throws {
        let challenge = try fixture()
        let code = try challenge.code()
        func packed(_ json: String) -> String {
            "challenge=" + Data(json.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        XCTAssertThrowsError(try WorkshopFriendChallenge.decode(packed(#"{"version":99}"#))) {
            XCTAssertEqual($0 as? WorkshopFriendChallenge.ImportError, .unsupportedRules)
        }
        XCTAssertThrowsError(try WorkshopFriendChallenge.decode("iskra://challenge?" + code + "&" + code))
        XCTAssertThrowsError(try WorkshopFriendChallenge.decode("challenge=!"))
        XCTAssertThrowsError(try WorkshopFriendChallenge.decode(String(repeating: "a", count: WorkshopFriendChallenge.maxInputBytes + 1))) {
            XCTAssertEqual($0 as? WorkshopFriendChallenge.ImportError, .oversized)
        }
    }

    private func fixture() throws -> WorkshopFriendChallenge {
        let build = WorkshopReadyBuild.bastionSnake.blueprint
        return try XCTUnwrap(WorkshopFriendChallenge(build: build, result: receipt(for: build.robot, seconds: 20)))
    }

    private func receipt(for robot: RobotID, seconds: Double, phase: BattlePhase = .victory,
                         seed: UInt64 = WorkshopFriendChallenge.scenario.seed,
                         rules: Int? = WorkshopFriendChallenge.rulesVersion) -> BattleResult {
        let scenario = WorkshopFriendChallenge.scenario
        let metrics = WorkshopBenchmarkRecorder(scenario: scenario, seed: seed, friendChallengeRules: rules)
            .receipt(for: phase, elapsed: seconds)
        return BattleResult(phase: phase, map: scenario.map, robot: robot, elapsed: seconds, kills: 1,
                            bossesDefeated: 0, scrap: 0, level: 1, workshopBenchmarkMetrics: metrics)
    }
}
