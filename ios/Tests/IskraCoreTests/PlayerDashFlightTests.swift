import Foundation
import XCTest
@testable import IskraCore

final class PlayerDashFlightTests: XCTestCase {
    func testSixPartsFanOutInThreeDimensionsAndSeatTogetherInEveryHeading() throws {
        for index in 0..<8 {
            let angle = Double(index) * Double.pi / 4
            let origin = Vector2(x: 19, y: -7)
            let middle = Vector2(x: origin.x + 70.4 * cos(angle), y: origin.y + 70.4 * sin(angle))
            let split = try XCTUnwrap(PhaseBlinkSplit.thrust(origin: origin, current: middle, progress: 0.5))
            XCTAssertTrue(split.isThrust)
            let core = split.pose(for: .core, elapsed: split.elapsed)
            XCTAssertEqual(core.position.x, middle.x, accuracy: 1e-8)
            XCTAssertEqual(core.position.y, middle.y, accuracy: 1e-8)
            var seen = [Vector2]()
            for group in PhaseBlinkGroup.allCases {
                let pose = split.pose(for: group, elapsed: split.elapsed)
                XCTAssertGreaterThan(pose.lift, 0)
                XCTAssertGreaterThan(abs(pose.angle), 0.05)
                XCTAssertLessThan(abs(pose.angle), 0.9)
                XCTAssertFalse(seen.contains(pose.position))
                seen.append(pose.position)
                let end = split.pose(for: group, elapsed: PhaseBlinkSplit.travelDuration)
                XCTAssertEqual(end.position, split.destination)
                XCTAssertEqual(end.lift, 0)
                XCTAssertEqual(end.angle, 0)
            }
        }
    }

    func testBlockedDashHasNoTrailThroughWall() throws {
        XCTAssertNil(PhaseBlinkSplit.thrust(origin: .zero, current: .zero, progress: 0.5))
        XCTAssertNil(PhaseBlinkSplit.thrust(origin: .zero, current: Vector2(x: 1), progress: 0))
        XCTAssertNil(PhaseBlinkSplit.thrust(origin: .zero, current: Vector2(x: 12), progress: 1))
        for tick in 1..<22 {
            let progress = Double(tick) / 22
            let x = min(28, progress * 140.8)
            let split = try XCTUnwrap(PhaseBlinkSplit.thrust(origin: .zero, current: Vector2(x: x), progress: progress))
            for group in PhaseBlinkGroup.allCases {
                let sample = split.pose(for: group, elapsed: split.elapsed)
                for step in 0...8 {
                    let mark = split.position(for: group, progress: sample.progress - Double(step) * 0.04)
                    XCTAssertGreaterThanOrEqual(mark.x, 0)
                    XCTAssertLessThanOrEqual(mark.x, x + 1e-8)
                }
            }
        }
    }

    func testRegularDashPlaysLongerWithoutChangingDistanceCooldownOrCheckpoint() throws {
        let battle = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 39).makeBattle(runID: UUID())
        battle.step(seconds: 0.11, movement: Vector2(x: 1), dash: true)
        let midway = battle.snapshot
        XCTAssertEqual(midway.dashLaunchPoint, .zero)
        let split = try XCTUnwrap(PhaseBlinkSplit.thrust(origin: .zero, current: midway.playerPosition,
                                                         progress: midway.dashProgress))
        XCTAssertNil(midway.phaseBlinkSplit)
        XCTAssertTrue(midway.dashAfterimages.isEmpty)
        let restored = try XCTUnwrap(battle.makeCheckpoint()).restore()
        let from = try XCTUnwrap(restored.snapshot.dashLaunchPoint)
        XCTAssertEqual(split, PhaseBlinkSplit.thrust(origin: from, current: restored.snapshot.playerPosition,
                                                     progress: restored.snapshot.dashProgress))
        for run in [battle, restored] {
            run.step(seconds: 0.16, movement: .zero)
            XCTAssertEqual(run.snapshot.playerPosition.x, 140.8, accuracy: 1e-8)
            XCTAssertFalse(run.snapshot.isDashing)
            XCTAssertNil(run.snapshot.dashLaunchPoint)
            XCTAssertFalse(run.snapshot.isDashPoseActive)
            XCTAssertEqual(run.snapshot.dashCharges, 0)
        }
        XCTAssertEqual(battle.snapshot, restored.snapshot)
        XCTAssertTrue((0.30...0.33).contains(0.22 / PhaseBlinkSplit.dashPlaybackRate))
    }
}
