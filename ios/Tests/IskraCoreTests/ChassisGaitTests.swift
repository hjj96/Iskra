import Foundation
import XCTest
@testable import IskraCore

final class ChassisGaitTests: XCTestCase {
    func testSpiderSourceFiltersProjectedSidewaysAndReverseMotion() {
        var motion = SpiderGaitMotion()
        let frame = 0.05
        let blend = 1 - exp(-19 * frame)
        motion.advance(seconds: frame, displacement: BattlePoint(x: 0, y: 5), input: 1, walkingSpeed: 200,
                       bobSpeed: 200, legsHeading: 0, modelScale: 2, walkingAllowed: true)
        let sideways = motion.pose(time: frame, grounded: true)
        XCTAssertEqual(sideways.travel, 2.5, accuracy: 1e-8)
        XCTAssertEqual(sideways.weight, blend * 0.5, accuracy: 1e-8)
        XCTAssertEqual(sideways.lateral, -1.48 * blend, accuracy: 1e-8)
        XCTAssertEqual(sideways.forward, 1 - blend, accuracy: 1e-8)

        motion.advance(seconds: frame, displacement: BattlePoint(x: -10, y: 0), input: 1, walkingSpeed: 200,
                       bobSpeed: 200, legsHeading: 0, modelScale: 2, walkingAllowed: true)
        let reverse = motion.pose(time: 2 * frame, grounded: true)
        XCTAssertEqual(reverse.travel, 7.5, accuracy: 1e-8)
        XCTAssertEqual(reverse.forward, (1 - blend) * (1 - blend) - blend, accuracy: 1e-8)
        XCTAssertEqual(reverse.lateral, sideways.lateral * (1 - blend), accuracy: 1e-8)

        motion.advance(seconds: frame, displacement: .zero, input: 0, walkingSpeed: 200,
                       bobSpeed: 200, legsHeading: 1, modelScale: 2, walkingAllowed: true)
        let stopped = motion.pose(time: 3 * frame, grounded: true)
        XCTAssertEqual(stopped.travel, reverse.travel)
        XCTAssertEqual(stopped.forward, reverse.forward)
        XCTAssertEqual(stopped.lateral, reverse.lateral)
        XCTAssertEqual(stopped.weight, reverse.weight * (1 - blend), accuracy: 1e-8)
    }

    func testSpiderStanceSwingAndTouchdownUseAuthoredCurve() {
        let start = SpiderGaitPose(travel: 0, weight: 1, lateral: 0.25, forward: -1)
        XCTAssertEqual(start.footstep(group: 0).lateral, 9.12 * 0.25, accuracy: 1e-8)
        XCTAssertEqual(start.footstep(group: 0).forward, -9.12, accuracy: 1e-8)
        XCTAssertEqual(start.footstep(group: 1).forward, 6.88, accuracy: 1e-8)
        XCTAssertEqual(start.footstep(group: 0).lift, 0)
        let swing = SpiderGaitPose(travel: 32 * (0.57 + 0.43 / 2), weight: 1, lateral: 0.25, forward: -1)
        XCTAssertEqual(swing.footstep(group: 0).forward, 0, accuracy: 1e-8)
        XCTAssertEqual(swing.footstep(group: 0).lift, 7.3, accuracy: 1e-8)
        XCTAssertEqual(swing.footstep(group: 1).lift, 0)

        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0), 0)
        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0.018), 0.875, accuracy: 1e-8)
        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0.036), 1)
        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0.04), 1)
        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0.11), 0.5, accuracy: 1e-8)
        XCTAssertEqual(SpiderGaitPose.touchdownCompression(age: 0.18), 0)
    }

    func testGroundChassisUseOwnSourcePhasesAndReturnToStand() {
        let control = Vector2(x: 1)
        let spider = build(legs: .c)
        let tracks = build(legs: .a)
        var spiderGait = ChassisGait()
        var trackGait = ChassisGait()
        spiderGait.advance(seconds: 0.08, movement: control, distance: 12, speed: 150,
                           build: spider, robot: .iskra, walkingAllowed: true)
        trackGait.advance(seconds: 0.08, movement: control, distance: 12, speed: 150,
                          build: tracks, robot: .iskra, walkingAllowed: true)
        let time = 0.08
        XCTAssertEqual(spiderGait.pose(build: spider, time: time, reduceMotion: false).walkFrame, 1)
        XCTAssertEqual(spiderGait.pose(build: spider, time: time, reduceMotion: false).legFrame, 2)
        XCTAssertEqual(trackGait.pose(build: tracks, time: time, reduceMotion: false).legFrame, 6)
        spiderGait.advance(seconds: 0.01, movement: .zero, distance: 0, speed: 150,
                           build: spider, robot: .iskra, walkingAllowed: true)
        trackGait.advance(seconds: 0.01, movement: .zero, distance: 0, speed: 150,
                          build: tracks, robot: .iskra, walkingAllowed: true)
        XCTAssertNil(spiderGait.pose(build: spider, time: 0.09, reduceMotion: false).legFrame)
        XCTAssertEqual(trackGait.pose(build: tracks, time: 0.09, reduceMotion: false).legFrame, 6)
        XCTAssertNil(trackGait.pose(build: tracks, time: 0.09, reduceMotion: true).legFrame)
    }

    func testDashAndBlockedSpiderDoNotAdvanceGait() {
        var gait = ChassisGait()
        let spider = build(legs: .c)
        gait.advance(seconds: 0.08, movement: Vector2(x: 1), distance: 0, speed: 150,
                     build: spider, robot: .iskra, walkingAllowed: true)
        XCTAssertNil(gait.pose(build: spider, time: 0.08, reduceMotion: false).legFrame)
        gait.advance(seconds: 0.22, movement: Vector2(x: 1), distance: 132, speed: 150,
                     build: spider, robot: .iskra, walkingAllowed: false)
        XCTAssertNil(gait.pose(build: spider, time: 0.30, reduceMotion: false).legFrame)
        gait.advance(seconds: 0.01, movement: Vector2(x: 1), distance: 1.5, speed: 150,
                     build: spider, robot: .iskra, walkingAllowed: true)
        XCTAssertEqual(gait.pose(build: spider, time: 0.31, reduceMotion: false).legFrame, 0)
    }

    func testBackpedalingReversesGaitsWithoutResettingTheirPhase() {
        let tracks = build(legs: .a)
        var gait = ChassisGait()
        gait.advance(seconds: 0.08, movement: Vector2(x: 1), distance: 12, speed: 150,
                     build: tracks, robot: .iskra, walkingAllowed: true)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.08, reduceMotion: false).walkFrame, 1)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.08, reduceMotion: false).legFrame, 6)
        gait.advance(seconds: 0.08, movement: Vector2(x: -1), distance: 12, speed: 150,
                     build: tracks, robot: .iskra, walkingAllowed: true, backpedaling: true)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.16, reduceMotion: false).walkFrame, 0)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.16, reduceMotion: false).legFrame, 0)
        gait.advance(seconds: 0.08, movement: Vector2(x: -1), distance: 12, speed: 150,
                     build: tracks, robot: .iskra, walkingAllowed: true, backpedaling: true)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.24, reduceMotion: false).walkFrame, 6)
        XCTAssertEqual(gait.pose(build: tracks, time: 0.24, reduceMotion: false).legFrame, 1)
        XCTAssertTrue((0...1).contains(gait.footfall))

        let spider = build(legs: .c)
        var spiderGait = ChassisGait()
        spiderGait.advance(seconds: 0.08, movement: Vector2(x: -1), distance: 12, speed: 150,
                           build: spider, robot: .iskra, walkingAllowed: true, backpedaling: true)
        XCTAssertEqual(spiderGait.pose(build: spider, time: 0.08, reduceMotion: false).legFrame, 5)
    }

    func testLiveWalkInterpolatesAcrossTheCycleAndEasesBackToIdle() {
        let idle = ChassisGait()
        var moving = idle
        let step = 1.0 / 60
        moving.advance(seconds: step, movement: Vector2(x: -1), distance: 2.5, speed: 150,
                       build: nil, robot: .iskra, walkingAllowed: true, backpedaling: true)
        let half = moving.walkMotion(from: idle, fraction: 0.5)
        let end = moving.walkMotion(from: idle, fraction: 1)
        XCTAssertEqual(half.phase, 1 - step * 11 / (4 * .pi), accuracy: 1e-8)
        XCTAssertEqual(half.weight, end.weight * 0.5, accuracy: 1e-8)
        XCTAssertGreaterThan(end.weight, 0)
        XCTAssertLessThan(end.weight, 1)

        var stopping = moving
        stopping.advance(seconds: step, movement: .zero, distance: 0, speed: 150,
                         build: nil, robot: .iskra, walkingAllowed: true)
        let fade = stopping.walkMotion(from: moving, fraction: 1)
        XCTAssertEqual(fade.phase, end.phase, accuracy: 1e-8)
        XCTAssertEqual(fade.weight, end.weight * exp(-10 * step), accuracy: 1e-8)
    }

    func testLiveTreadsWrapForwardAndBackwardAndHoldWhenStopped() throws {
        let tracks = build(legs: .a)
        let idle = ChassisGait()
        XCTAssertNil(idle.treadMotion(from: idle, fraction: 1))

        var beforeWrap = idle
        beforeWrap.advance(seconds: 0.10, movement: Vector2(x: 1), distance: 0, speed: 125,
                           build: tracks, robot: .iskra, walkingAllowed: true)
        var forward = beforeWrap
        forward.advance(seconds: 0.02, movement: Vector2(x: 1), distance: 0, speed: 125,
                        build: tracks, robot: .iskra, walkingAllowed: true)
        XCTAssertEqual(try XCTUnwrap(forward.treadMotion(from: beforeWrap, fraction: 0.25)), 0.945, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(forward.treadMotion(from: beforeWrap, fraction: 1)), 0.08, accuracy: 1e-8)

        var reverse = forward
        reverse.advance(seconds: 0.02, movement: Vector2(x: -1), distance: 2.5, speed: 125,
                        build: tracks, robot: .iskra, walkingAllowed: true, backpedaling: true)
        XCTAssertEqual(try XCTUnwrap(reverse.treadMotion(from: forward, fraction: 0.25)), 0.035, accuracy: 1e-8)

        var stopped = reverse
        stopped.advance(seconds: 0.02, movement: .zero, distance: 0, speed: 125,
                        build: tracks, robot: .iskra, walkingAllowed: true)
        XCTAssertEqual(try XCTUnwrap(stopped.treadMotion(from: reverse, fraction: 0.5)), 0.9, accuracy: 1e-8)
    }

    func testIdleTurbineAndRepulsorKeepSourceHeightAndRespectMotionSetting() throws {
        let mono = build(legs: .e)
        var flown = build(legs: .c)
        flown.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .c)))
        let idle = ChassisGait()
        XCTAssertEqual(try XCTUnwrap(idle.pose(build: mono, time: .pi / 6.4, reduceMotion: false).hoverHeight), 5.8, accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(idle.pose(build: flown, time: .pi / 4.4, reduceMotion: false).hoverHeight), 11.2, accuracy: 1e-10)
        XCTAssertEqual(idle.pose(build: mono, time: 20, reduceMotion: true).hoverHeight, 4.5)
        let reduced = ChassisGait.preview(build: flown, time: 20, reduceMotion: true)
        XCTAssertEqual(reduced, ChassisGait.preview(build: flown, time: 1, reduceMotion: true))
        XCTAssertNil(reduced.walkFrame)
        XCTAssertNil(reduced.legFrame)
        XCTAssertEqual(reduced.hoverHeight, 9)
        let manual = ChassisGait.previewStep(build: mono, frame: 3)
        XCTAssertEqual(manual.legFrame, 3)
        XCTAssertEqual(manual.hoverHeight, 4.5)
    }

    func testMovingLegAtlasesHaveAllHeadingsAndDistinctSpiderPoses() throws {
        let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("IskraIOS/Assets.xcassets")
        let framesFile = assets.appendingPathComponent("ChassisFrames.dataset/ChassisFrames.json")
        let frames = try JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: framesFile))
        for robot in ["iskra", "osa"] {
            for heading in 0..<8 {
                for module in ["0", "1", "2", "3A", "5A", "3B", "3C", "4C", "5C", "3D", "3E", "5E"] {
                    for repulsor in ["", "-repulsor"] {
                        let neutral = "chassis-part-\(robot)-legs-\(module)-\(heading)\(repulsor)"
                        let keys = [neutral] + (0..<ChassisGait.frameCount).map { "\(neutral)-walk-\($0)" }
                        let paths = keys.map { assets.appendingPathComponent("\($0).imageset/\($0).png") }
                        for (key, path) in zip(keys, paths) {
                            XCTAssertEqual(frames[key]?.count, 4, key)
                            XCTAssertTrue(FileManager.default.fileExists(atPath: path.path), key)
                        }
                        if module.hasSuffix("C"), repulsor.isEmpty {
                            let images = try paths.map { try Data(contentsOf: $0) }
                            XCTAssertEqual(Set(images).count, keys.count, neutral)
                        }
                    }
                }
            }
        }
    }

    func testStockWalkingLegAtlasesRetainEveryPrototypeAndHeading() throws {
        let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("IskraIOS/Assets.xcassets")
        let framesFile = assets.appendingPathComponent("RosterFrames.dataset/RosterFrames.json")
        let frames = try JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: framesFile))
        for robot: RobotID in [.razryad, .goliath, .pepel, .omega] {
            let legs = ChassisBuild(robot: robot)[.legs]
            for heading in 0..<8 {
                let base = "roster-part-\(robot.rawValue)-legs-\(legs.rank)-\(heading)"
                let images = try (0..<ChassisGait.frameCount).map { frame in
                    let key = "\(base)-walk-\(frame)"
                    XCTAssertEqual(frames[key]?.count, 4, key)
                    return try Data(contentsOf: assets.appendingPathComponent("\(key).imageset/\(key).png"))
                }
                XCTAssertEqual(Set(images).count, ChassisGait.frameCount, base)
            }
        }
    }

    private func build(legs branch: ChassisBranchID) -> ChassisBuild {
        var build = ChassisBuild(robot: .iskra)
        build.fit(ChassisModule(part: .legs, rank: 3, branch: branch)!)
        return build
    }
}
