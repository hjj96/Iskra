import Foundation
import XCTest
@testable import IskraCore

final class VanguardTests: XCTestCase {
    private let tick = 1.0 / 60

    private func advance(_ battle: Battle, frames: Int) {
        for _ in 0..<frames {
            battle.time += tick
            battle.moveUnits(tick)
        }
    }

    private func specialist(_ kind: VanguardKind, distance: Double = 137) -> Battle {
        let battle = Battle(seed: 55)
        battle.deployVanguard(kind, at: BattlePoint(x: 0, y: distance), side: 1, delay: 0)
        advance(battle, frames: 1)
        return battle
    }

    private func gainPatrolReward(_ game: Battle) {
        game.deployVanguard(.ram, at: BattlePoint(x: 103, y: 121), side: 1)
        game.units[game.units.count-1].health = 0
        game.reapDestroyedUnits()
    }

    private func rankedGame(left: Int, right: Int) throws -> Battle {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.blaster, in: .armL, level: left))
        XCTAssertTrue(kit.equip(.blaster, in: .armR, level: right))
        let game = Battle(seed: 712, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000,
                                                         evolutionRules: true, patrols: true),
                          startingLoadout: kit, permanentUpgrades: PermanentBonuses(upgrades: [.reroll: 1]))
        gainPatrolReward(game)
        gainPatrolReward(game)
        game.drop(.experience, at: .zero, value: 100)
        for _ in 0..<18 where game.snapshot.armoryChoices.isEmpty { game.step(seconds: tick, movement: .zero) }
        return game
    }

    func testOnePatrolBonusSurvivesRerollAndOnlyRebuildsTheChosenCopy() throws {
        let game = try rankedGame(left: 5, right: 1)
        XCTAssertTrue(game.snapshot.hud.patrolBonusReady)
        XCTAssertTrue(game.rerollArmoryChoices())
        XCTAssertTrue(game.snapshot.hud.patrolBonusReady)
        let old = try XCTUnwrap(game.snapshot.loadout)
        let offer = try XCTUnwrap(game.snapshot.armoryChoices.first)
        XCTAssertEqual(offer.kind, .rankUp(.blaster))
        let alternatives = game.rankOptions(for: offer)
        let right = try XCTUnwrap(alternatives.first { $0.slot == .armR })
        let card = ArmoryChoicePreview(choice: right, loadout: old, chassis: game.snapshot.chassis)
        XCTAssertTrue(card.usesPatrolBonus)
        XCTAssertEqual(card.weapon?.level, 3)
        game.choose(right)
        XCTAssertFalse(game.snapshot.hud.patrolBonusReady)
        let after = try XCTUnwrap(game.snapshot.loadout)
        XCTAssertEqual(after[.armR], card.weapon)
        XCTAssertEqual(old[.armL], after[.armL])
        let animation = try XCTUnwrap(WeaponFitting(before: old, after: after, weapon: .blaster, slot: .armR, quiet: false))
        XCTAssertTrue(animation.replacesPayload)
        let next = try XCTUnwrap(game.snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        XCTAssertEqual(game.rankOptions(for: next).map(\.level), [6, 4])
    }

    func testTopRankCostsOnlyOneAndDoesNotWasteBankedBonus() throws {
        let game = try rankedGame(left: 11, right: 5)
        let top = try XCTUnwrap(game.snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        XCTAssertEqual(top.level, 12)
        game.choose(top)
        XCTAssertTrue(game.snapshot.hud.patrolBonusReady)
        XCTAssertEqual(game.snapshot.loadout?[.armL]?.level, 12)
        let next = try XCTUnwrap(game.snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
        XCTAssertEqual(next.slot, .armR)
        XCTAssertEqual(next.level, 7)
        game.choose(next)
        XCTAssertFalse(game.snapshot.hud.patrolBonusReady)
        XCTAssertEqual(game.snapshot.loadout?[.armR]?.level, 7)
    }

    func testBracedPatrolKeepsExactAimThroughSingleHitsButCanBeInterrupted() throws {
        for kind in VanguardKind.allCases {
            let battle = specialist(kind)
            let target = try XCTUnwrap(battle.regularEnemyTelegraphs.first).shape
            let origin = battle.units[0].position
            let kick = BattlePoint(x: 1, y: 0)
            battle.shove(0, direction: kick, force: 40)
            advance(battle, frames: 6)
            XCTAssertEqual(battle.units[0].position, origin)
            XCTAssertEqual(battle.regularEnemyTelegraphs.first?.shape, target)
            battle.shove(0, direction: kick, force: 35)
            battle.shove(0, direction: kick, force: 35)
            XCTAssertEqual(battle.units[0].vanguard?.phase, .vent)
            XCTAssertTrue(battle.regularEnemyTelegraphs.isEmpty)
            advance(battle, frames: 20)
            XCTAssertGreaterThan(battle.units[0].position.x, origin.x)
            XCTAssertTrue(battle.snapshot.projectiles.isEmpty)
            let heavy = specialist(kind)
            heavy.shove(0, direction: kick, force: 120)
            XCTAssertEqual(heavy.units[0].vanguard?.phase, .vent)
        }
    }

    func testRamShowsFullLaneLocksAimAndExposesDriveAfterPassing() throws {
        let battle = specialist(.ram)
        let before = battle.units[0].health
        _ = battle.damageUnit(at: 0, amount: 10)
        XCTAssertLessThan(before - battle.units[0].health, 5)
        let mark = try XCTUnwrap(battle.regularEnemyTelegraphs.first)
        guard case let .lane(start, end, width) = mark.shape else { return XCTFail("No ram warning") }
        XCTAssertEqual(width, 2 * battle.units[0].contactRadius)
        XCTAssertEqual(start.x, 0)
        XCTAssertLessThan(end.y, -40)
        battle.position.x = 95
        advance(battle, frames: 31)
        XCTAssertEqual(battle.regularEnemyTelegraphs.first?.shape, mark.shape)
        advance(battle, frames: 55)
        XCTAssertEqual(battle.snapshot.enemies[0].vanguard?.phase, .vent)
        XCTAssertEqual(battle.units[0].position.x, 0, accuracy: 1e-8)
        XCTAssertEqual(battle.units[0].position.y, end.y, accuracy: 0.1)
        let exposed = battle.units[0].health
        _ = battle.damageUnit(at: 0, amount: 10)
        XCTAssertGreaterThan(exposed - battle.units[0].health, 14)
    }

    func testForkShotsFollowTheirOwnWarningsAndLeaveAnOpenCenter() throws {
        let battle = specialist(.fork)
        let marks = battle.regularEnemyTelegraphs
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(Set(marks.map(\.id)).count, 2)
        battle.position.x = 60
        advance(battle, frames: 50)
        let fired = battle.snapshot.projectiles.filter { $0.side == .hostile }
        XCTAssertEqual(fired.count, 2)
        for (warning, shot) in zip(marks, fired) {
            guard case let .lane(start, end, _) = warning.shape else { return XCTFail("Missing rail") }
            XCTAssertEqual(shot.position, start)
            XCTAssertEqual(shot.heading, atan2(end.y - start.y, end.x - start.x), accuracy: 1e-6)
            let x = start.x - start.y * (end.x - start.x) / (end.y - start.y)
            XCTAssertGreaterThan(abs(x), Battle.playerRadius + shot.radius + 9)
        }
    }

    func testRotorTargetsGroundOnceAndRespondsToInterrupts() throws {
        for mode in 0...3 {
            let battle = specialist(.rotor)
            let initial = battle.health
            let warning = try XCTUnwrap(battle.regularEnemyTelegraphs.first)
            XCTAssertEqual(warning.shape, .circle(center: .zero, radius: VanguardDrive.radius))
            XCTAssertEqual(warning.vanguard, .rotor)
            if mode == 1 { battle.position.x = 91 }
            if mode == 2 { battle.units[0].stun = 0.22 }
            if mode == 3 { battle.units[0].freezeUntil = 0.4 }
            advance(battle, frames: 65)
            XCTAssertEqual(battle.health, initial - (mode == 0 ? 11 : 0))
            XCTAssertEqual(battle.regularEnemyTelegraphs.filter(\.isActive).count, mode < 2 ? 1 : 0)
            if mode >= 2 { XCTAssertEqual(battle.snapshot.enemies.first?.vanguard?.phase, .vent) }
            else {
                battle.units.removeAll()
                let impact = try XCTUnwrap(battle.regularEnemyTelegraphs.first)
                XCTAssertEqual(impact.vanguard, .rotor)
                XCTAssertEqual(impact.shape, warning.shape)
                XCTAssertTrue(impact.isActive)
            }
        }
    }

    func testCrowdHasFortySeparateOriginsAndTwoEscapeRoutes() {
        let trial = WorkshopPracticeScenario.encirclement
        let battle = Battle(seed: trial.seed, startingPracticeScenario: trial)
        XCTAssertEqual(battle.units.count, 40)
        let initialHP = battle.health
        for (i, unit) in battle.units.enumerated() {
            XCTAssertGreaterThan(unit.position.length, 100)
            XCTAssertGreaterThan(abs(unit.position.x - unit.position.y) / sqrt(2), unit.radius + 22)
            for other in battle.units.dropFirst(i + 1) {
                XCTAssertGreaterThan((unit.position - other.position).length, unit.radius + other.radius)
            }
        }
        for _ in 0..<45 { battle.step(seconds: tick, movement: .zero) }
        XCTAssertEqual(battle.health, initialHP)
    }

    func testFollowupColumnsArriveEarlyOnClearAndRespectWallsAndCrowdLimit() throws {
        let trial = WorkshopPracticeScenario.encirclement
        let game = Battle(seed: trial.seed, startingPracticeScenario: trial)
        for kind in [VanguardKind.ram, .fork, .rotor] {
            game.units.removeAll()
            for _ in 0..<32 { game.step(seconds: tick, movement: .zero) }
            XCTAssertTrue(game.units.isEmpty)
            for _ in 0..<27 { game.step(seconds: tick, movement: .zero) }
            XCTAssertEqual(game.units.compactMap { $0.vanguard?.kind }, [kind])
        }
        let edge = Battle.halfArena - 10
        for sign in [-1.0, 1.0] {
            game.position = BattlePoint(x: sign * edge, y: edge)
            game.units.removeAll()
            for i in 0...6 { game.deployWorkshopFlank(.fork, bearing: Double(i)) }
            XCTAssertGreaterThan(game.units.count, 9)
            XCTAssertLessThanOrEqual(game.units.count, 40)
            XCTAssertEqual(game.units.compactMap { $0.vanguard }.count, 1)
            for (i, unit) in game.units.enumerated() {
                XCTAssertLessThanOrEqual(abs(unit.position.x) + unit.radius, Battle.halfArena)
                XCTAssertLessThanOrEqual(abs(unit.position.y) + unit.radius, Battle.halfArena)
                XCTAssertGreaterThan((unit.position-game.position).length, 175)
                for other in game.units.dropFirst(i+1) {
                    XCTAssertGreaterThan((unit.position-other.position).length, unit.radius + other.radius)
                }
            }
        }
    }

    func testWalkersDisentangleWithoutMovingFrozenOrCarriedUnits() {
        let battle = Battle(seed: 32, sandbox: true)
        let center = BattlePoint(x: 65, y: 80)
        for _ in 0..<12 { battle.deployEnemy(.skitter, at: center) }
        battle.units[0].freezeUntil = 10
        let excluded = battle.units[1].id
        for _ in 0..<36 { battle.separateWalkers(dt: tick, carried: [excluded]) }
        XCTAssertEqual(battle.units[0].position, center)
        XCTAssertEqual(battle.units[1].position, center)
        for (i, unit) in battle.units.enumerated().dropFirst(2) {
            for other in battle.units.dropFirst(i + 1) {
                XCTAssertGreaterThan((unit.position - other.position).length, unit.radius + other.radius)
            }
        }
    }

    func testPatrolHasAllThreeDrivesAndStaggersFirstAttack() {
        let trial = WorkshopPracticeScenario.patrol
        let battle = Battle(seed: trial.seed, startingPracticeScenario: trial)
        XCTAssertEqual(battle.snapshot.enemies.compactMap { $0.vanguard?.kind }, VanguardKind.allCases)
        advance(battle, frames: 45)
        XCTAssertEqual(battle.regularEnemyTelegraphs.count, 1)
    }

    func testOpeningDeckIsDeterministicVariedAndNeverOverlapsTheBoss() throws {
        let routes = Set((0..<6).map { VanguardPattern(seed: UInt64($0)).order })
        XCTAssertEqual(routes.count, 6)
        for route in routes { XCTAssertEqual(Set(route), Set(VanguardKind.allCases)) }
        let oldRules = try JSONDecoder().decode(BattleConfiguration.self, from: JSONEncoder().encode(BattleConfiguration()))
        let previous = Battle(seed: 275, configuration: oldRules)
        XCTAssertNil(previous.vanguardPattern)
        XCTAssertNil(Battle(seed: 275, configuration: .friendChallenge).vanguardPattern)
        let opening = Battle(seed: 275, configuration: SharedSortie.configuration)
        let start = try XCTUnwrap(opening.vanguardPattern)
        opening.time = start.arrival
        opening.advanceVanguardDirector(bossPresent: true, bossDueIn: 100)
        XCTAssertTrue(opening.units.isEmpty)
        opening.time += 8
        opening.advanceVanguardDirector(bossPresent: false, bossDueIn: 8)
        XCTAssertTrue(opening.units.isEmpty)
        opening.time += 9
        opening.advanceVanguardDirector(bossPresent: false, bossDueIn: 70)
        XCTAssertEqual(opening.units.first?.vanguard?.kind, start.next)
        opening.time += 40
        opening.advanceVanguardDirector(bossPresent: false, bossDueIn: 30)
        XCTAssertEqual(opening.units.count, 1)
    }

    func testLivePatrolCheckpointResumesWithTheSameTargetsAndFlow() throws {
        let setup = SharedSortie(seed: 304, robot: .iskra).setup
        let live = setup.makeBattle(runID: UUID())
        live.setChassisAssemblyReducedMotion(true)
        for _ in 0..<2300 {
            if let choice = live.snapshot.armoryChoices.first { live.choose(choice) }
            live.step(seconds: tick, movement: Vector2(x: 0.51, y: 0.21))
            if live.units.contains(where: { $0.vanguard?.phase == .aim }) { break }
        }
        XCTAssertTrue(live.units.contains { $0.vanguard != nil })
        let save = try XCTUnwrap(live.makeCheckpoint())
        let replay = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(save)).restore()
        for battle in [live, replay] {
            for _ in 0..<96 {
                if let choice = battle.snapshot.armoryChoices.first { battle.choose(choice) }
                battle.step(seconds: tick, movement: Vector2(x: -0.63, y: 0.13))
            }
        }
        XCTAssertEqual(live.snapshot.enemies, replay.snapshot.enemies)
        XCTAssertEqual(live.snapshot.telegraphs, replay.snapshot.telegraphs)
        XCTAssertEqual(live.snapshot.playerPosition, replay.snapshot.playerPosition)
    }
}
