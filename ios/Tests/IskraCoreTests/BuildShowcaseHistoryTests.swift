import XCTest
@testable import IskraCore

final class BuildShowcaseHistoryTests: XCTestCase {
    func testExportingWinningBuildExcludesPostVictoryFramesAtTheSameTimestamp() {
        let before = WorkshopReadyBuild.catalog[0].blueprint
        let after = WorkshopReadyBuild.catalog[1].blueprint
        let winning = BuildShowcaseHistory.Frame(robot: before.robot, chassis: before.chassis,
                                                 loadout: before.loadout, elapsed: 42)
        let rewarded = BuildShowcaseHistory.Frame(robot: after.robot, chassis: after.chassis,
                                                  loadout: after.loadout, elapsed: 42)
        var history = BuildShowcaseHistory()
        history.record(.init(robot: before.robot, chassis: before.chassis, loadout: before.loadout, elapsed: 0))
        history.record(rewarded)
        XCTAssertEqual(history.before(42).montage(endingWith: winning), [winning])
        XCTAssertEqual(history.montage(endingWith: rewarded).count, 2)
    }

    func testMontageSkipsLevelChangesWithinStageAndKeepsLastEquipment() throws {
        let chassis = ChassisBuild(robot: .iskra)
        var history = BuildShowcaseHistory()
        func frame(_ level: Int, at elapsed: Double) throws -> BuildShowcaseHistory.Frame {
            let fit = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: level))
            let weapons = try XCTUnwrap(RobotLoadout(weapons: [fit]))
            return .init(robot: .iskra, chassis: chassis, loadout: weapons, elapsed: elapsed)
        }
        history.record(try frame(1, at: 0))
        history.record(try frame(2, at: 2))
        history.record(try frame(8, at: 8))
        history.record(try frame(5, at: 3))
        let final = try frame(9, at: 12)
        let result = history.montage(endingWith: final)
        XCTAssertEqual(result.map(\.elapsed), [0, 12])
        XCTAssertEqual(result.last, final)
    }

    func testManyChangesPreserveOpeningAndFinalFitInOrder() {
        let tank = WorkshopReadyBuild.catalog[0].blueprint
        let rocket = WorkshopReadyBuild.catalog[1].blueprint
        var history = BuildShowcaseHistory()
        for index in 0..<72 {
            let build = index.isMultiple(of: 2) ? tank : rocket
            history.record(.init(robot: build.robot, chassis: build.chassis, loadout: build.loadout, elapsed: Double(index)))
        }
        let final = BuildShowcaseHistory.Frame(robot: tank.robot, chassis: tank.chassis, loadout: tank.loadout, elapsed: 75)
        let montage = history.montage(endingWith: final)
        XCTAssertEqual(montage.count, 6)
        XCTAssertEqual(montage.first?.elapsed, 0)
        XCTAssertEqual(montage.last, final)
        XCTAssertEqual(montage.map(\.elapsed), montage.map(\.elapsed).sorted())
    }
}
