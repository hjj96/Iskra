import XCTest
@testable import IskraCore

final class SceneFramePacingTests: XCTestCase {
    typealias Meter = SceneFramePacing
    private let wave = Meter.Phase.wave(afterBosses: 1)

    func testCountsSpriteKitUpdatesWithoutAssumingRefreshRate() throws {
        for rate in [30, 60, 120] {
            var meter = Meter()
            var reports = [Meter.Report]()
            for n in 0...5 * rate {
                if let report = meter.record(at: Double(n) / Double(rate), phase: wave,
                                             enemies: 16, projectiles: n) {
                    reports.append(report)
                }
            }
            XCTAssertEqual(reports.count, 1)
            let item = try XCTUnwrap(reports.first)
            XCTAssertEqual(item.count, 5 * rate)
            XCTAssertEqual(item.overBudget, rate == 30 ? item.count : 0)
            XCTAssertEqual(item.over33MS, rate == 30 ? item.count : 0)
            XCTAssertEqual(item.meanMS, 1_000 / Double(rate), accuracy: 1e-6)
            XCTAssertEqual(item.p95MS, item.meanMS, accuracy: 1e-6)
            XCTAssertEqual(item.worstMS, item.meanMS, accuracy: 1e-6)
            XCTAssertEqual(item.over25MS, rate == 30 ? item.count : 0)
            XCTAssertEqual(item.over50MS, 0)
            XCTAssertEqual(item.peakProjectiles, item.count - 1)
            XCTAssertNil(meter.finish())
        }
    }

    func testLastIntervalFollowsTheFrameThatDrewItAndKeepsContext() throws {
        var meter = Meter()
        XCTAssertNil(meter.record(at: 3, phase: .boss(.hive), enemies: 12, projectiles: 96))
        XCTAssertNil(meter.record(at: 3.016, phase: .boss(.hive), enemies: 25, projectiles: 71))
        let boss = try XCTUnwrap(meter.record(at: 3.105, phase: .fitting, enemies: 41, projectiles: 0))
        XCTAssertEqual(boss.phase, .boss(.hive))
        XCTAssertEqual(boss.worstMS, 89, accuracy: 1e-6)
        XCTAssertEqual(boss.over50MS, 1)
        XCTAssertEqual(boss.peakProjectiles, 96)
        XCTAssertEqual(boss.peakEnemies, 25)
        XCTAssertEqual(boss.enemiesAtWorst, 25)
        XCTAssertEqual(boss.projectilesAtWorst, 71)
        let next = try XCTUnwrap(meter.record(at: 3.121, phase: .chassis, enemies: 0, projectiles: 0))
        XCTAssertEqual(next.phase, .fitting)
        XCTAssertEqual(next.count, 1)
        XCTAssertEqual(next.meanMS, 16, accuracy: 1e-6)
        XCTAssertEqual(next.peakProjectiles, 0)
        XCTAssertNil(meter.finish())
    }

    func testDoesNotAverageAwayTheSlowestFrameOrIncludePausedTime() throws {
        var meter = Meter()
        for i in 0..<20 {
            XCTAssertNil(meter.record(at: Double(i)*0.016, phase: wave, enemies: 2, projectiles: 3))
        }
        XCTAssertNil(meter.record(at: 0.404, phase: wave, enemies: 0, projectiles: 0))
        let first = try XCTUnwrap(meter.finish())
        XCTAssertEqual(first.count, 20)
        XCTAssertEqual(first.p95MS, 16, accuracy: 1e-6)
        XCTAssertEqual(first.worstMS, 100, accuracy: 1e-6)
        XCTAssertEqual(first.over25MS, 1)
        XCTAssertNil(meter.record(at: 305, phase: wave, enemies: 0, projectiles: 0))
        XCTAssertNil(meter.record(at: 305.016, phase: wave, enemies: 0, projectiles: 0))
        let next = try XCTUnwrap(meter.finish())
        XCTAssertEqual(next.worstMS, 16, accuracy: 1e-6)
        XCTAssertEqual(next.count, 1)
    }

    func testBoundaryRoundingRestartAndInvalidTimestamps() throws {
        var meter = Meter()
        for time in [18.0, 18.025, 18.075] {
            XCTAssertNil(meter.record(at: time, phase: wave, enemies: 0, projectiles: 0))
        }
        let first = try XCTUnwrap(meter.record(at: 0, phase: .fitting, enemies: 1, projectiles: 0))
        XCTAssertEqual(first.over25MS, 1)
        XCTAssertEqual(first.over50MS, 0)
        XCTAssertNil(meter.record(at: 0.02, phase: .fitting, enemies: 1, projectiles: 0))
        let second = try XCTUnwrap(meter.record(at: .nan, phase: wave, enemies: 0, projectiles: 0))
        XCTAssertEqual(second.worstMS, 20, accuracy: 1e-6)
        XCTAssertNil(meter.finish())
    }

    func testReleaseBudgetCountsActualIntervalsAndResetsBetweenStages() throws {
        var meter = Meter()
        var t = 14_113.0
        XCTAssertNil(meter.record(at: t, phase: wave, enemies: 0, projectiles: 0))
        for ms in [8.33, 16.67, 16.70, 16.8, 24.9, 25.0, 33.0, 33.33, 50.0] {
            t += ms / 1_000
            XCTAssertNil(meter.record(at: t, phase: wave, enemies: 10, projectiles: 1))
        }
        let report = try XCTUnwrap(meter.record(at: t + 0.075, phase: .wreck, enemies: 0, projectiles: 0))
        XCTAssertEqual(report.count, 10)
        XCTAssertEqual(report.overBudget, 7)
        XCTAssertEqual(report.over25MS, 4)
        XCTAssertEqual(report.over33MS, 3)
        XCTAssertEqual(report.over50MS, 1)
        XCTAssertNil(meter.record(at: t + 0.085, phase: .wreck, enemies: 0, projectiles: 0))
        let closing = try XCTUnwrap(meter.finish())
        XCTAssertEqual(closing.overBudget, 0)
        XCTAssertEqual(closing.over33MS, 0)
    }

    func testContinuousWindowsDoNotLoseAFrameAtBoundary() throws {
        var meter = Meter()
        var counts = [Int]()
        for n in 0...1_281 {
            if let result = meter.record(at: Double(n)*0.001, phase: .wreck, enemies: 1, projectiles: 0) {
                counts.append(result.count)
            }
        }
        counts.append(try XCTUnwrap(meter.finish()).count)
        XCTAssertEqual(counts, [640,640,1])
    }
}
