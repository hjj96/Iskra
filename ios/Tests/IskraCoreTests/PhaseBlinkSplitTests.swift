import XCTest
@testable import IskraCore

final class PhaseBlinkSplitTests: XCTestCase {
    private let tick = 1.0 / 60
    private let tolerance = 1e-8

    func testSixGroupsFollowStaggeredSourceArcsAndSeatAtTheEndpoint() {
        let origin = Vector2(x: -80, y: 10)
        let destination = Vector2(x: 48, y: -86)
        let split = PhaseBlinkSplit(startedAt: 0.3, origin: origin, destination: destination, heading: 0)
        let groups: [PhaseBlinkGroup] = [.legs, .back, .core, .leftArm, .rightArm, .head]
        let delays = [0.0, 0.05, 0.02, 0.07, 0.04, 0.09]
        XCTAssertEqual(PhaseBlinkGroup.allCases, groups)
        XCTAssertEqual(PhaseBlinkSplit.duration, 0.18, accuracy: tolerance)

        for (index, group) in groups.enumerated() {
            let midpoint = split.position(for: group, progress: 0.5)
            // The screen-right motion normal for this diagonal is (-0.6, -0.8).
            let bend = (midpoint.y - (origin.y + destination.y) / 2) / -0.4
            XCTAssertTrue((28.0...64.0).contains(abs(bend)))
            XCTAssertGreaterThan(bend * (index.isMultiple(of: 2) ? -1 : 1), 0)

            let before = split.pose(for: group, elapsed: 0)
            XCTAssertEqual(before.position, origin)
            XCTAssertEqual(before.progress, 0)
            XCTAssertEqual(before.lift, 0)
            for elapsed in [0.025, 0.065, 0.123] {
                let t = min(1, max(0, (elapsed / 0.14 - delays[index]) / 0.9))
                let parameter = t < 0.5 ? 4 * pow(t, 3) : 1 - pow(2 - 2 * t, 3) / 2
                let bent = 2 * (1 - parameter) * parameter * bend
                let pose = split.pose(for: group, elapsed: elapsed)
                XCTAssertEqual(pose.progress, parameter, accuracy: tolerance)
                XCTAssertEqual(pose.position.x, origin.x + 128 * parameter - 0.6 * bent, accuracy: tolerance)
                XCTAssertEqual(pose.position.y, origin.y - 96 * parameter - 0.8 * bent, accuracy: tolerance)
                XCTAssertEqual(pose.lift, sin(.pi * parameter) * 7, accuracy: tolerance)
                XCTAssertLessThanOrEqual(abs(pose.angle), sin(.pi * parameter) * 2.4 * 1.4 + tolerance)
                XCTAssertTrue((-1...1).contains(pose.axisX))
                XCTAssertTrue((-1...1).contains(pose.axisY))
                XCTAssertTrue((-0.4...0.4).contains(pose.axisZ))
            }
            for elapsed in [0.14, 0.179] {
                let seated = split.pose(for: group, elapsed: elapsed)
                XCTAssertEqual(seated.position, destination)
                XCTAssertEqual(seated.progress, 1)
                XCTAssertEqual(seated.lift, 0)
                XCTAssertEqual(seated.angle, 0)
            }
        }
    }

    func testOrdinaryDashArcsMeetTheActualWallStopAndExpire() throws {
        let battle = Battle(seed: 11)
        let wall = Battle.halfArena - Battle.playerRadius
        let start = Vector2(x: wall - 62, y: 21)
        battle.position = BattlePoint(x: start.x, y: start.y)
        battle.step(seconds: 0.10, movement: Vector2(x: 1), dash: true)
        let flying = try XCTUnwrap(battle.snapshot.playerDashSplit)
        XCTAssertNil(battle.snapshot.phaseBlinkSplit)
        XCTAssertEqual(flying.origin, start)
        XCTAssertEqual(flying.destination.x, wall, accuracy: tolerance)
        XCTAssertTrue(battle.snapshot.isDashing)
        let poses = PhaseBlinkGroup.allCases.map { flying.pose(for: $0, elapsed: flying.elapsed) }
        XCTAssertEqual(poses.count, 6)
        XCTAssertTrue(poses.allSatisfy { $0.lift > 0 })
        XCTAssertTrue(poses.contains { $0.position.y > start.y })
        XCTAssertTrue(poses.contains { $0.position.y < start.y })

        battle.step(seconds: 0.121, movement: .zero)
        let stopped = battle.snapshot
        let seated = try XCTUnwrap(stopped.playerDashSplit)
        XCTAssertFalse(stopped.isDashing)
        XCTAssertEqual(seated.destination, stopped.playerPosition)
        for group in PhaseBlinkGroup.allCases {
            let pose = seated.pose(for: group, elapsed: seated.elapsed)
            XCTAssertEqual(pose.position, stopped.playerPosition)
            XCTAssertEqual(pose.lift, 0)
            XCTAssertEqual(pose.angle, 0)
        }
        battle.step(seconds: 0.05, movement: .zero)
        XCTAssertNil(battle.snapshot.playerDashSplit)
    }

    func testFirstTickStartsAtTheWallResolvedOriginBeforeAdvancingTheArc() throws {
        let battle = try fixture()
        let wall = Battle.halfArena - Battle.playerRadius
        let origin = Vector2(x: wall - 80, y: 21)
        let destination = Vector2(x: wall, y: 21)
        battle.position = BattlePoint(x: origin.x, y: origin.y)
        let visualTime = battle.snapshot.visualTime
        let charges = battle.snapshot.dashCharges

        battle.step(seconds: tick, movement: Vector2(x: 1), dash: true)
        var snapshot = battle.snapshot
        let split = try XCTUnwrap(snapshot.phaseBlinkSplit)
        XCTAssertEqual(split.startedAt, visualTime)
        XCTAssertEqual(split.elapsed, 0)
        XCTAssertEqual(split.origin, origin)
        XCTAssertEqual(split.destination, destination)
        XCTAssertEqual(snapshot.playerPosition, destination)
        XCTAssertEqual(snapshot.dashCharges, charges - 1)
        XCTAssertEqual(snapshot.dashAfterimages.count, 6)
        XCTAssertFalse(snapshot.isDashPoseActive)
        XCTAssertFalse(snapshot.isDashing)
        XCTAssertEqual(battle.immunity, 0.35 - tick, accuracy: tolerance)

        for frame in 1...10 {
            battle.step(seconds: tick, movement: .zero)
            snapshot = battle.snapshot
            XCTAssertEqual(try XCTUnwrap(snapshot.phaseBlinkSplit).elapsed, Double(frame) * tick, accuracy: tolerance)
        }
        battle.step(seconds: tick, movement: .zero)
        XCTAssertNil(battle.snapshot.phaseBlinkSplit)
        XCTAssertFalse(battle.snapshot.isDashPoseActive)
    }

    func testZeroTravelStaysSeatedAndASecondChargeStartsAFreshSplit() throws {
        let battle = try fixture()
        let point = Vector2(x: Battle.halfArena - Battle.playerRadius, y: 0)
        battle.position = BattlePoint(x: point.x, y: point.y)
        battle.step(seconds: 0.05, movement: Vector2(x: 1), dash: true)
        let first = try XCTUnwrap(battle.snapshot.phaseBlinkSplit)
        XCTAssertEqual(first.elapsed, 2 * tick, accuracy: tolerance)
        XCTAssertEqual(first.origin, point)
        XCTAssertEqual(first.destination, point)
        XCTAssertTrue(battle.snapshot.dashAfterimages.isEmpty)
        for group in PhaseBlinkGroup.allCases {
            let pose = first.pose(for: group, elapsed: first.elapsed)
            XCTAssertEqual(pose.position, point)
            XCTAssertEqual(pose.progress, 0)
            XCTAssertEqual(pose.lift, 0)
            XCTAssertEqual(pose.angle, 0)
        }

        battle.step(seconds: tick, movement: Vector2(y: 1), dash: true)
        let second = try XCTUnwrap(battle.snapshot.phaseBlinkSplit)
        XCTAssertGreaterThan(second.startedAt, first.startedAt)
        XCTAssertEqual(second.elapsed, 0)
        XCTAssertEqual(second.origin, point)
        XCTAssertEqual(second.destination.x, point.x, accuracy: tolerance)
        XCTAssertEqual(second.destination.y, 160, accuracy: tolerance)
        XCTAssertEqual(second.heading, .pi / 2, accuracy: tolerance)
    }

    func testSplitClockPausesDuringTheBlockingOverdriveReveal() throws {
        let battle = try fixture()
        battle.step(seconds: 0.05, movement: Vector2(x: 1), dash: true)
        let before = battle.snapshot
        let split = try XCTUnwrap(before.phaseBlinkSplit)
        battle.step(seconds: 0.40, movement: .zero, overdrive: true)
        let blocked = battle.snapshot
        XCTAssertEqual(blocked.hud.elapsed, before.hud.elapsed)
        XCTAssertEqual(blocked.phaseBlinkSplit, split)
        XCTAssertGreaterThan(blocked.visualTime, before.visualTime)
        XCTAssertTrue(blocked.dashAfterimages.isEmpty)

        battle.step(seconds: 0.50, movement: .zero)
        let resumed = battle.snapshot
        let elapsed = try XCTUnwrap(resumed.phaseBlinkSplit).elapsed
        XCTAssertEqual(elapsed, split.elapsed + resumed.hud.elapsed - before.hud.elapsed, accuracy: tolerance)
        battle.step(seconds: 0.20, movement: .zero)
        XCTAssertNil(battle.snapshot.phaseBlinkSplit)
    }

    private func fixture() throws -> Battle {
        let legs = try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .b))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [legs]))
        return Battle(seed: 39, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
                      startingLoadout: RobotLoadout(), sandbox: true, startingChassis: chassis)
    }
}
