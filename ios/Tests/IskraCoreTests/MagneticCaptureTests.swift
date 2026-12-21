import XCTest
@testable import IskraCore

final class MagneticCaptureTests: XCTestCase {
    private func encounter(_ evolution: EvolutionID?, pair: Bool = false) throws -> Battle {
        let slots: [MountSlot] = pair ? [.armR, .armL] : [.armR]
        let weapons = try slots.map { slot in
            try XCTUnwrap(EquippedWeapon(weapon: .magnet, slot: slot, level: evolution == nil ? 8 : 12, evolution: evolution))
        }
        let kit = try XCTUnwrap(RobotLoadout(weapons: weapons))
        let b = Battle(seed: 200, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000, patrols: true),
                       startingLoadout: kit, sandbox: true)
        for i in 0..<12 {
            let at = BattlePoint(x: 91 + Double(i) * 4, y: Double(i - 6) * 12)
            b.units.append(Unit(id: 8264 + i, kind: .skitter, boss: nil, maxHealth: 800, speed: 0,
                                radius: 8, damage: 0, position: at, health: 800, shotCooldown: 60))
        }
        return b
    }

    func testDualWristCaptureAndReleaseDoNotMixOrStayAttached() throws {
        let b = try encounter(nil, pair: true)
        b.step(seconds: 0.39, movement: .zero)
        let first = b.snapshot.enemies.compactMap(\.magneticCapture)
        XCTAssertEqual(first.count, 12)
        XCTAssertEqual(first.filter { $0.slot == .armR }.count, 6)
        XCTAssertEqual(first.filter { $0.slot == .armL }.count, 6)
        XCTAssertTrue(first.allSatisfy { $0.phase == .held && $0.lift > 9 })
        XCTAssertTrue(b.units.allSatisfy { $0.position.length > 38 })
        b.step(seconds: 0.44, movement: .zero)
        let released = b.snapshot.enemies.compactMap(\.magneticCapture)
        XCTAssertTrue(released.allSatisfy { $0.phase == .launched && $0.lift > 0 })
        XCTAssertEqual(released.count, 12)
        b.step(seconds: 0.70, movement: .zero)
        XCTAssertTrue(b.snapshot.enemies.compactMap(\.magneticCapture).isEmpty)
    }

    func testTwoArmsPullOppositeClustersIntoSeparateFans() throws {
        let b = try encounter(nil, pair: true)
        for i in 6..<12 { b.units[i].position.x = -b.units[i].position.x }
        b.step(seconds: 0.53, movement: .zero)
        let groups = try [MountSlot.armL, .armR].map { slot in
            try XCTUnwrap(b.armory.weapons[slot]?.held)
        }
        let axis = BattlePoint(angle: b.playerOrientationForMounts)
        for (i, group) in groups.enumerated() {
            XCTAssertEqual(group.count, 6)
            let pack = b.units.filter { group.contains($0.id) }
            for (j, unit) in pack.enumerated() {
                let lateral = (unit.position - b.position).dot(axis.perpendicular) * (i == 0 ? 1 : -1)
                XCTAssertGreaterThan(lateral, 4)
                for other in pack.dropFirst(j + 1) {
                    XCTAssertGreaterThan((unit.position - other.position).length, 19.5)
                }
            }
        }
    }

    func testFrozenMachinesKeepTheirPlaceAndTheirPersonalSpace() throws {
        let b = try encounter(nil)
        b.units.removeAll()
        b.deployEnemy(.skitter, at: .init(x: 87, y: 64))
        b.deployEnemy(.skitter, at: .init(x: 89, y: 62))
        b.units[0].freezeUntil = 2
        let post = b.units[0].position
        for _ in 0..<18 { b.separateWalkers(dt: 1/60, carried: []) }
        XCTAssertEqual(b.units[0].position, post)
        XCTAssertGreaterThan((b.units[1].position - post).length, 20)
    }

    func testRailHoldsItsAxisAndAlwaysLands() throws {
        let b = try encounter(.magRail)
        b.step(seconds: 0.18, movement: .init(x: 1))
        b.step(seconds: 0.26, movement: .init(y: -1))
        let mark = try XCTUnwrap(b.snapshot.enemies.compactMap(\.magneticCapture).first)
        XCTAssertEqual(mark.phase, .rail)
        XCTAssertEqual(mark.axis, 0, accuracy: 1e-8)
        XCTAssertGreaterThan(mark.lift, 10)
        b.step(seconds: 0.37, movement: .init(y: -1))
        let missile = try XCTUnwrap(b.snapshot.enemies.compactMap(\.magneticCapture).first)
        XCTAssertEqual(missile.phase, .launched)
        XCTAssertEqual(missile.axis, mark.axis, accuracy: 1e-8)
        b.step(seconds: 0.54, movement: .zero)
        XCTAssertTrue(b.snapshot.enemies.compactMap(\.magneticCapture).isEmpty)
    }

    func testOrbitHandoverHasNoStaleMarks() throws {
        let b = try encounter(.magstorm)
        b.step(seconds: 1, movement: .zero)
        b.step(seconds: 1, movement: .zero)
        b.step(seconds: 0.71, movement: .zero)
        let carried = b.snapshot.enemies.compactMap(\.magneticCapture)
        XCTAssertEqual(carried.count, 10)
        XCTAssertTrue(carried.allSatisfy { $0.phase == .orbit && $0.progress > 0.8 })
        b.step(seconds: 0.34, movement: .zero)
        let marks = b.snapshot.enemies.filter { $0.magneticCapture?.phase == .launched }
        XCTAssertEqual(Set(marks.map(\.id)), b.airliftedMagnetUnits)
        XCTAssertEqual(marks.count, 10)
    }
}
