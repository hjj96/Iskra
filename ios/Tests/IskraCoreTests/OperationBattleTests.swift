import XCTest
@testable import IskraCore

final class OperationBattleTests: XCTestCase {
    private let frame = 1.0 / 60
    private let quiet = BattleConfiguration(waveIntervalScale: 1_000)

    func testOperationForcesStockIskraAndAuthoredSeedOverAnImportedBuild() throws {
        var blueprint = RobotLoadout()
        XCTAssertTrue(blueprint.equip(.grenadeLauncher))
        let imposed = Battle(map: .hive, robot: .omega, seed: 1, startingLoadout: blueprint, sandbox: true,
                             permanentUpgrades: PermanentBonuses(upgrades: [.hp: 5, .od: 2]),
                             startingPracticeScenario: .boss, startingOperation: .beacon)
        let standard = Battle(seed: 55, startingOperation: .beacon)
        XCTAssertEqual(imposed.snapshot.loadout?.weapons.map(\.weapon), [.blaster])
        XCTAssertEqual(imposed.snapshot.hud.maxHealth, RobotID.iskra.data.maxHealth)
        XCTAssertEqual(imposed.snapshot.hud.overdriveProgress, 0)
        XCTAssertEqual(imposed.snapshot.rerollsRemaining, 2)
        XCTAssertEqual(imposed.snapshot.banishesRemaining, 1)
        XCTAssertEqual(imposed.snapshot.hazards.first?.kind, .press)
        XCTAssertEqual(imposed.snapshot.operation?.remaining, 360)
        for _ in 0..<120 {
            step(imposed, movement: Vector2(x: 0.2, y: 1))
            step(standard, movement: Vector2(x: 0.2, y: 1))
        }
        XCTAssertEqual(imposed.snapshot, standard.snapshot)
    }

    func testBeaconKeepsBothRouteGoalsAndOnlyClearsAtTheEvacuationDeadline() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        XCTAssertEqual(battle.snapshot.operation?.markers.map(\.position), [Vector2(x: 0, y: 201), Vector2(x: 0, y: 422)])
        advance(battle, until: 1.40, movement: Vector2(y: 1))
        XCTAssertEqual(battle.snapshot.operation?.goals.map(\.isComplete), [true, false, false])
        XCTAssertEqual(battle.snapshot.operation?.progress, 1)
        advance(battle, until: 3.10, movement: Vector2(y: 1))
        XCTAssertEqual(battle.snapshot.operation?.goals.map(\.isComplete), [true, true, false])
        XCTAssertNil(battle.snapshot.result)
        battle.time = 360 - frame / 2
        step(battle)
        let result = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.map, .rust)
        XCTAssertEqual(result.robot, .iskra)
        XCTAssertEqual(result.bossesDefeated, 0)
        XCTAssertEqual(result.scrap, 0)
        XCTAssertEqual(result.operation?.outcome, .complete)
        XCTAssertEqual(result.operation?.elapsed, 360)
        XCTAssertEqual(result.operation?.goals.map(\.isComplete), [true, true, true])
    }

    func testMissingObjectivesAtDeadlineAndManualWithdrawalKeepDistinctResults() {
        let missed = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        missed.time = 360 - frame / 2
        step(missed)
        XCTAssertEqual(missed.snapshot.result?.phase, .defeated)
        XCTAssertEqual(missed.snapshot.result?.operation?.outcome, .requirements)
        XCTAssertEqual(missed.snapshot.result?.operation?.goals.map(\.isComplete), [false, false, true])
        let withdrawn = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        step(withdrawn)
        withdrawn.withdraw()
        XCTAssertEqual(withdrawn.snapshot.result?.phase, .withdrawn)
        XCTAssertEqual(withdrawn.snapshot.result?.operation?.outcome, .withdrawn)
        XCTAssertEqual(withdrawn.snapshot.result?.operation?.progress, 0)
    }

    func testInterceptTracksExactRaidsAndCountsEachRealLeaderOnlyOnce() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .intercept)
        battle.time = 130 - 2 * frame
        step(battle)
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.kind == .saucer })
        step(battle)
        let first = try XCTUnwrap(battle.units.firstIndex { $0.kind == .saucer })
        XCTAssertEqual(battle.units[first].maxHealth, 170)
        XCTAssertEqual(battle.snapshot.enemies.filter { $0.kind == .wingdrone }.count, 2)
        XCTAssertEqual(battle.snapshot.operation?.markers.first?.label, "Ведущая тарелка 1/2")
        battle.damageUnit(at: first, amount: 1_000)
        advance(battle, until: 131)
        XCTAssertEqual(battle.snapshot.operation?.progress, 1)
        XCTAssertEqual(battle.snapshot.operation?.goals[0].detail, "1/2")
        XCTAssertNil(battle.snapshot.result)

        battle.units.removeAll()
        battle.time = 315 - frame
        step(battle)
        let second = try XCTUnwrap(battle.units.first { $0.kind == .saucer })
        XCTAssertEqual(second.maxHealth, 260)
        XCTAssertEqual(battle.snapshot.enemies.filter { $0.kind == .wingdrone }.count, 4)
        XCTAssertEqual(battle.snapshot.operation?.markers.first?.label, "Ведущая тарелка 2/2")
        advance(battle, until: 317.66)
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .airRaid }.count, 3)
        XCTAssertEqual(battle.snapshot.enemies.filter { $0.kind == .wingdrone }.compactMap(\.airRaidPose),
                       [.windup, .windup, .windup, .windup])
        let active = try XCTUnwrap(battle.units.firstIndex { $0.id == second.id })
        battle.damageUnit(at: active, amount: 1_000)
        advance(battle, until: 318.6)
        XCTAssertEqual(battle.snapshot.operation?.progress, 2)
        XCTAssertNil(battle.snapshot.result)
        battle.time = 420 - frame / 2
        step(battle)
        XCTAssertEqual(battle.snapshot.result?.operation?.outcome, .complete)
        XCTAssertEqual(battle.snapshot.result?.operation?.elapsed, 420)
    }

    func testInterceptFailsAsSoonAsALeadingSaucerEscapes() {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .intercept)
        battle.time = 130 - frame
        step(battle)
        XCTAssertNotNil(battle.orbitRaid)
        // This approach keeps the formation clear of the active airlocks.
        battle.position = BattlePoint(x: 820, y: -800)
        advance(battle, until: 145)
        XCTAssertEqual(battle.snapshot.result?.operation?.outcome, .escaped)
        XCTAssertEqual(battle.snapshot.result?.phase, .defeated)
        XCTAssertEqual(battle.snapshot.result?.operation?.progress, 0)
        XCTAssertLessThan(battle.snapshot.result?.operation?.elapsed ?? 420, 145)
    }

    func testInterceptCreditsALeadingSaucerDestroyedByTheAirlock() {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .intercept)
        battle.time = 130 - frame
        step(battle)
        XCTAssertNotNil(battle.orbitRaid)
        battle.position = BattlePoint(x: 820, y: 800)
        advance(battle, until: 145)
        XCTAssertEqual(battle.snapshot.operation?.progress, 1)
        XCTAssertNil(battle.orbitRaid)
        XCTAssertNil(battle.snapshot.result)
    }

    func testDistributorAccumulatesOnlyDuringTheRealCurrentAndKeepsElapsedHoldAfterLeaving() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .distributor)
        let channel = try XCTUnwrap(battle.snapshot.hazards.first)
        let current = try XCTUnwrap(channel.current)
        XCTAssertEqual(channel.kind, .current)
        XCTAssertEqual(current.halfLength, 128)
        XCTAssertEqual(current.halfWidth, 56)
        XCTAssertEqual(current.heading, 0)
        XCTAssertEqual(battle.snapshot.obstacles.count, 5)
        battle.position = BattlePoint(x: 0, y: 181)
        advance(battle, until: 1.0)
        XCTAssertTrue(battle.snapshot.operation?.inZone == true)
        XCTAssertFalse(battle.snapshot.operation?.flowing == true)
        XCTAssertEqual(battle.snapshot.operation?.progress, 0)
        XCTAssertEqual(battle.snapshot.playerPosition.x, 0)
        advance(battle, until: 1.48)
        let held = try XCTUnwrap(battle.snapshot.operation?.progress)
        XCTAssertTrue(battle.snapshot.operation?.flowing == true)
        XCTAssertGreaterThan(held, 0)
        XCTAssertGreaterThan(battle.snapshot.playerPosition.x, 10)
        battle.position = BattlePoint(x: 0, y: 0)
        advance(battle, until: 1.75)
        XCTAssertFalse(battle.snapshot.operation?.inZone == true)
        XCTAssertEqual(battle.snapshot.operation?.progress, held)
        battle.time = 480 - frame / 2
        step(battle)
        XCTAssertEqual(battle.snapshot.result?.operation?.outcome, .requirements)
        XCTAssertEqual(battle.snapshot.result?.map, .spillway)
    }

    func testDistributorClearsAfterSixtySecondsOfAccumulatedFlowAndEvacuation() throws {
        let battle = Battle(seed: 1, configuration: quiet, startingOperation: .distributor)
        battle.position = BattlePoint(x: 0, y: 181)
        while battle.time < 235, battle.snapshot.operation?.progress ?? 0 < 60, battle.snapshot.phase == .playing {
            // Keep this objective test focused on the channel rather than enemy attrition.
            battle.units.removeAll { !$0.isFieldCache }
            let x = battle.snapshot.playerPosition.x
            let wet = battle.snapshot.operation?.flowing == true
            let correction = max(-0.9, min(0.9, -x * 0.17 - (wet ? 0.5 : 0)))
            step(battle, movement: Vector2(x: correction))
        }
        XCTAssertEqual(battle.snapshot.operation?.progress, 60)
        XCTAssertEqual(battle.snapshot.operation?.goals.map(\.isComplete), [true, false])
        XCTAssertNil(battle.snapshot.result)
        battle.time = 480 - frame / 2
        step(battle)
        XCTAssertEqual(battle.snapshot.result?.operation?.outcome, .complete)
        XCTAssertEqual(battle.snapshot.result?.operation?.elapsed, 480)
        XCTAssertEqual(battle.snapshot.result?.operation?.progress, 60)
    }

    func testOperationsApplyTheExperienceBonusAndExcludeRankNineAndCampaignWeapons() throws {
        let standard = Battle(seed: 1, configuration: quiet, armoryEnabled: true)
        let operation = Battle(seed: 1, configuration: quiet, startingOperation: .beacon)
        for battle in [standard, operation] {
            battle.loot = [Loot(id: 1, kind: .experience, value: 3, position: .zero)]
            step(battle)
        }
        XCTAssertEqual(operation.snapshot.hud.experienceProgress, standard.snapshot.hud.experienceProgress * 1.7, accuracy: 1e-8)
        var build = try XCTUnwrap(operation.armoryLoadout)
        for _ in 1..<8 { XCTAssertTrue(build.rankUp(.blaster)) }
        operation.armoryLoadout = build
        operation.loot = [Loot(id: 2, kind: .experience, value: 90, position: .zero)]
        operation.step(seconds: frame, movement: .zero)
        XCTAssertEqual(operation.snapshot.phase, .choosingUpgrade)
        for choice in operation.snapshot.armoryChoices {
            switch choice.kind {
            case .rankUp(let weapon): XCTAssertNotEqual(weapon, .blaster)
            case .equip(let weapon, _): XCTAssertFalse(weapon.definition.campaignOnly)
            default: break
            }
        }
    }

    private func advance(_ battle: Battle, until time: Double, movement: Vector2 = .zero) {
        while battle.time + 1e-8 < time, battle.snapshot.result == nil {
            step(battle, movement: movement)
        }
    }

    private func step(_ battle: Battle, movement: Vector2 = .zero) {
        if let choice = battle.snapshot.armoryChoices.first { battle.choose(choice) }
        battle.step(seconds: frame, movement: movement)
    }
}
