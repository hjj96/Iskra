import XCTest
@testable import IskraCore

final class PlayerOrientationTests: XCTestCase {
    private let tick = 1.0 / 60

    func testTorsoTurnsAcrossTheSignedBoundaryByTheShortArc() {
        let start = Double.pi - 0.05
        let target = -Double.pi + 0.07
        var motion = PlayerOrientationMotion(heading: start)

        motion.advance(seconds: tick, time: tick, movement: .zero, target: target, weaponLock: nil)

        XCTAssertEqual(motion.pose.torsoHeading, start + 0.12 * 14 * tick, accuracy: 1e-8)
        XCTAssertEqual(motion.pose.legsHeading, start, accuracy: 1e-8)
        XCTAssertGreaterThan(motion.pose.headHeading, motion.pose.torsoHeading)
    }

    func testBackstepHysteresisAndHeadTrackingDuringWeaponLock() {
        var motion = PlayerOrientationMotion(heading: 0)
        let target = Double.pi / 2
        for frame in 1...60 {
            motion.advance(seconds: tick, time: Double(frame) * tick, movement: BattlePoint(angle: 2.4),
                           target: target, weaponLock: 0)
        }

        XCTAssertEqual(motion.pose.torsoHeading, 0)
        XCTAssertTrue(motion.pose.isBackpedaling)
        XCTAssertEqual(motion.pose.legsHeading, 2.4 - .pi, accuracy: 1e-5)
        XCTAssertGreaterThan(motion.pose.headHeading, 0.7)

        motion.advance(seconds: tick, time: 1 + tick, movement: BattlePoint(angle: 1.6),
                       target: target, weaponLock: 0)
        XCTAssertTrue(motion.pose.isBackpedaling)
        motion.advance(seconds: tick, time: 1 + 2 * tick, movement: BattlePoint(angle: 1.3),
                       target: target, weaponLock: 0)
        XCTAssertFalse(motion.pose.isBackpedaling)
    }

    func testIdlePauseBeforeTorsoFacesCameraAndHeadScans() {
        var motion = PlayerOrientationMotion(heading: 0)
        for frame in 1...90 {
            motion.advance(seconds: tick, time: Double(frame) * tick, movement: .zero, target: nil, weaponLock: nil)
        }
        XCTAssertEqual(motion.pose.torsoHeading, 0)
        XCTAssertLessThan(motion.pose.headHeading, -0.3)

        for frame in 91...180 {
            motion.advance(seconds: tick, time: Double(frame) * tick, movement: .zero, target: nil, weaponLock: nil)
        }
        XCTAssertEqual(motion.pose.torsoHeading, -.pi / 2, accuracy: 0.03)
    }

    func testVisualTargetPriorityDoesNotChangeTheShotDirection() throws {
        let quietArena = BattleConfiguration(bossTimeScale: 10, waveIntervalScale: 10_000)
        let battle = Battle(seed: 7, configuration: quietArena)
        let closest = BattlePoint(x: 100, y: 0)
        let bossPosition = BattlePoint(x: 0, y: -160)
        battle.units = [
            Unit(id: 1, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 12, damage: 0,
                 position: closest, health: 100, shotCooldown: 30),
            Unit(id: 2, kind: nil, boss: .hammer, maxHealth: 1000, speed: 0, radius: 30, damage: 0,
                 position: bossPosition, health: 1000, shotCooldown: 30),
        ]

        battle.step(seconds: 0.25, movement: .zero)

        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.playerOrientation.torsoHeading, -.pi / 2, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(snapshot.playerShot).heading, 0, accuracy: 1e-8)
    }
}
