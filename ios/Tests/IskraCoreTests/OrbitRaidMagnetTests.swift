import XCTest
@testable import IskraCore

final class OrbitRaidMagnetTests: XCTestCase {
    private let frame = 1.0 / 60
    private let forward = BattlePoint(x: 1, y: 0)

    func testLeaderPausesItsWarningUntilMagnetFinishesCarryingIt() throws {
        let battle = try raidInWindup()
        let raid = try XCTUnwrap(battle.orbitRaid)
        let leader = try XCTUnwrap(battle.units.firstIndex { $0.id == raid.leader })
        XCTAssertEqual(laneWidths(in: battle), [26, 26, 44])

        capture(leader, in: battle)
        XCTAssertEqual(battle.armory.weapons[.magnet]?.held, [raid.leader])
        XCTAssertEqual(battle.units[leader].stun, 0)
        XCTAssertEqual(laneWidths(in: battle), [26, 26])
        let heldPosition = battle.units[leader].position
        battle.moveUnits(frame)
        XCTAssertEqual(battle.orbitRaid?.clock, raid.clock)
        XCTAssertEqual(battle.units[leader].position, heldPosition)

        battle.runArmory(0.62, walked: 0, walkingDirection: forward)
        XCTAssertEqual(battle.airliftedMagnetUnits, [raid.leader])
        XCTAssertTrue(battle.armory.weapons[.magnet]?.held.isEmpty == true)
        battle.moveUnits(frame)
        XCTAssertEqual(battle.orbitRaid?.clock, raid.clock)
        XCTAssertEqual(battle.units[leader].position, heldPosition)

        battle.moveShots(0.55)
        battle.advanceWeaponStatuses(at: leader, dt: 0.26)
        XCTAssertTrue(battle.airliftedMagnetUnits.isEmpty)
        XCTAssertEqual(laneWidths(in: battle), [26, 26, 44])
        battle.moveUnits(frame)
        XCTAssertEqual(try XCTUnwrap(battle.orbitRaid).clock, raid.clock + frame, accuracy: 1e-8)
    }

    func testHeldAndThrownWingPilotCannotHitFromItsLockedLane() throws {
        let battle = try raidInWindup()
        var raid = try XCTUnwrap(battle.orbitRaid)
        let wing = try XCTUnwrap(raid.pilots.first)
        let wingIndex = try XCTUnwrap(battle.units.firstIndex { $0.id == wing.id })
        let lane = try XCTUnwrap(raid.lanes.first { $0.actors.contains(wing.id) })
        guard case .lane(let origin, let end, _) = lane.shape else { return XCTFail("Expected a locked flight lane") }

        capture(wingIndex, in: battle)
        XCTAssertEqual(battle.armory.weapons[.magnet]?.held, [wing.id])
        raid.begin(.strike, duration: 0.36)
        battle.orbitRaid = raid
        battle.position = (origin + end) * 0.5
        let health = battle.health
        let heldPosition = battle.units[wingIndex].position

        battle.moveUnits(frame)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == lane.id })
        XCTAssertEqual(battle.health, health)
        XCTAssertEqual(battle.units[wingIndex].position, heldPosition)

        battle.runArmory(0.62, walked: 0, walkingDirection: forward)
        XCTAssertEqual(battle.airliftedMagnetUnits, [wing.id])
        battle.moveUnits(frame)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == lane.id })
        XCTAssertEqual(battle.health, health)
        XCTAssertEqual(battle.units[wingIndex].position, heldPosition)
        XCTAssertTrue(battle.orbitRaid?.struck == false)
    }

    private func raidInWindup() throws -> Battle {
        let magnet = try XCTUnwrap(EquippedWeapon(weapon: .magnet, slot: .armR, level: 1))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [magnet]))
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: loadout)
        XCTAssertNotNil(battle.startOrbitRaid(from: BattlePoint(x: -200, y: 0), direction: forward, passes: 1))
        for _ in 0..<90 where battle.orbitRaid?.phase == .approach { battle.moveUnits(frame) }
        XCTAssertTrue(battle.orbitRaid?.phase == .windup)
        return battle
    }

    private func capture(_ index: Int, in battle: Battle) {
        battle.position = battle.units[index].position + BattlePoint(x: 12, y: 0)
        for other in battle.units.indices where other != index {
            battle.units[other].position = BattlePoint(x: 750, y: 750)
        }
        battle.runArmory(frame, walked: 0, walkingDirection: forward)
    }

    private func laneWidths(in battle: Battle) -> [Double] {
        battle.snapshot.telegraphs.compactMap { mark in
            guard mark.kind == .airRaid, case .lane(_, _, let width) = mark.shape else { return nil }
            return width
        }.sorted()
    }
}
