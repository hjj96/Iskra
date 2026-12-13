@testable import IskraCore
import XCTest

final class SupplementalArenaTests: XCTestCase {
    private let frame = 1.0 / 60

    func testSupplementalLaunchWinsModeSelectionAndPreservesTheFittedRig() throws {
        let robot = RobotID.osa
        let loadout = robot.prototype.startingLoadout(roll: 0)
        let chassis = ChassisBuild(robot: robot)
        let battle = Battle(map: .hive, robot: robot, seed: 39, startingLoadout: loadout,
                            permanentUpgrades: PermanentBonuses(upgrades: [.hp: 2]), startingChassis: chassis,
                            startingPracticeScenario: .target, startingOperation: .distributor,
                            startingCampaignProtocol: .reserve, unlockedCampaignProtocols: [.reserve],
                            startingAbilityTrial: .boomerang, startingSupplementalArena: .dock)
        let snapshot = battle.snapshot
        let arena = try XCTUnwrap(snapshot.supplementalArena)
        XCTAssertTrue(snapshot.isPractice)
        XCTAssertEqual(arena.id, .dock)
        XCTAssertEqual(arena.route, SupplementalSectorID.dock.definition.route)
        XCTAssertEqual(arena.palette, SupplementalSectorID.dock.definition.palette)
        XCTAssertGreaterThan(arena.arenaHalfWidth, WorkshopPracticeScenario.halfWidth)
        XCTAssertGreaterThan(arena.arenaHalfHeight, arena.route.bossEntry.y)
        XCTAssertEqual(snapshot.playerPosition, arena.route.safePath.first)
        XCTAssertEqual(snapshot.playerHeading, .pi / 2, accuracy: 1e-8)
        XCTAssertEqual(snapshot.loadout, loadout)
        XCTAssertEqual(snapshot.chassis, chassis)
        XCTAssertEqual(battle.permanentUpgrades, PermanentBonuses())
        XCTAssertNil(snapshot.operation)
        XCTAssertNil(snapshot.abilityTrial)
        XCTAssertNil(snapshot.campaignProtocol)
        XCTAssertNil(snapshot.buildGoal)
        XCTAssertTrue(snapshot.hazards.isEmpty)
        XCTAssertTrue(snapshot.obstacles.isEmpty)
    }

    func testBothAuthoredCoursesCanBeWalkedToTheCargoAndBeacon() throws {
        for id in SupplementalSectorID.allCases {
            let battle = Battle(seed: 41, startingSupplementalArena: id)
            let route = id.definition.route
            if id == .foundry {
                walk(battle, toward: route.cache)
            } else {
                for waypoint in route.safePath.dropFirst().dropLast() { walk(battle, toward: waypoint) }
                walk(battle, toward: route.cache)
            }
            XCTAssertTrue(battle.snapshot.supplementalArena?.cacheCollected == true, id.rawValue)
            XCTAssertFalse(battle.snapshot.supplementalArena?.beaconReached == true, id.rawValue)
            walk(battle, toward: route.beacon)
            let outcome = try XCTUnwrap(battle.snapshot.result, id.rawValue)
            XCTAssertEqual(outcome.phase, .victory)
            XCTAssertTrue(outcome.isPractice)
            XCTAssertEqual(outcome.supplementalArena, .init(id: id, cacheCollected: true, beaconReached: true))
            XCTAssertEqual(outcome.level, 1)
            XCTAssertEqual(outcome.scrap, 0)
            XCTAssertEqual(outcome.bossesDefeated, 0)
            XCTAssertNil(outcome.finalTrophy)
            XCTAssertTrue(battle.snapshot.pickups.isEmpty)
        }
    }

    func testBeaconNeedsCargoAndWithdrawalKeepsThePartialReceipt() throws {
        let id = SupplementalSectorID.dock
        let battle = Battle(seed: 19, startingSupplementalArena: id)
        let route = id.definition.route
        battle.position = point(route.beacon)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertFalse(battle.snapshot.supplementalArena?.beaconReached == true)
        XCTAssertNil(battle.snapshot.result)
        battle.position = point(route.cache)
        battle.step(seconds: frame, movement: .zero)
        battle.withdraw()
        let outcome = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(outcome.phase, .withdrawn)
        XCTAssertEqual(outcome.supplementalArena, .init(id: id, cacheCollected: true, beaconReached: false))
        XCTAssertFalse(outcome.supplementalArena?.isComplete == true)
        XCTAssertEqual(outcome.scrap, 0)
    }

    func testDockCollisionUsesRotatedSourceFootprintsAndDamagesOnlyOnClosing() throws {
        let battle = Battle(seed: 17, startingSupplementalArena: .dock)
        let arena = try XCTUnwrap(battle.snapshot.supplementalArena)
        let wall = try XCTUnwrap(arena.route.obstacles.first { $0.kind == .wall })
        let side = point(wall.position) + BattlePoint(x: 0, y: 40)
        XCTAssertNotEqual(battle.resolveWorldPosition(side, radius: 5, arenaRadius: 5), side)
        let horizontalOffset = point(wall.position) + BattlePoint(x: 40, y: 0)
        XCTAssertEqual(battle.resolveWorldPosition(horizontalOffset, radius: 5, arenaRadius: 5), horizontalOffset)
        XCTAssertEqual(battle.resolveWorldPosition(BattlePoint(x: 2_000, y: 2_000), radius: 5, arenaRadius: 5),
                       BattlePoint(x: arena.arenaHalfWidth - 5, y: arena.arenaHalfHeight - 5))

        battle.units.removeAll()
        battle.position = BattlePoint(x: -64, y: 204)
        let before = battle.health
        for _ in 0..<66 { battle.step(seconds: frame, movement: .zero) }
        let after = battle.health
        XCTAssertLessThan(after, before)
        XCTAssertGreaterThan(abs(battle.position.y - 204), 16)
        battle.position = BattlePoint(x: -64, y: 204)
        battle.immunity = 0
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.health, after, accuracy: 1e-8)
        XCTAssertGreaterThan(abs(battle.position.y - 204), 16)
    }

    func testInductionPulseHitsTheMarkedHalfAndCanDefeatThePracticeRobot() throws {
        let id = SupplementalSectorID.foundry
        let battle = Battle(seed: 31, startingSupplementalArena: id)
        battle.units.removeAll()
        var source = SupplementalArenaHazards(sector: id)
        let warning = source.advance(to: 1.2)
        guard case .inductionPlate(let plate) = warning.snapshot else { return XCTFail("Expected a Foundry plate") }
        let center = id.definition.hazard.center
        let candidates = [Vector2(x: center.x, y: center.y - 26), Vector2(x: center.x, y: center.y + 26)]
        let unsafe = try XCTUnwrap(candidates.first(where: plate.marksUnsafeHalf(at:)))
        let safe = try XCTUnwrap(candidates.first { !plate.marksUnsafeHalf(at: $0) })
        battle.position = point(safe)
        battle.step(seconds: 1, movement: .zero)
        battle.health = 1
        battle.position = point(unsafe)
        battle.step(seconds: 0.7, movement: .zero)
        let outcome = try XCTUnwrap(battle.snapshot.result)
        XCTAssertEqual(outcome.phase, .defeated)
        XCTAssertTrue(outcome.isPractice)
        XCTAssertEqual(outcome.supplementalArena?.id, .foundry)
        XCTAssertEqual(outcome.scrap, 0)
    }

    private func point(_ vector: Vector2) -> BattlePoint { BattlePoint(x: vector.x, y: vector.y) }

    private func walk(_ battle: Battle, toward target: Vector2) {
        for _ in 0..<780 where battle.snapshot.phase == .playing {
            let difference = point(target) - battle.position
            if difference.length < 4 { return }
            battle.step(seconds: frame, movement: difference.normalized().vector)
        }
    }
}
