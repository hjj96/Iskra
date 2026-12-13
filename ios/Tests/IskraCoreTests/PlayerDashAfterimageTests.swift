import XCTest
@testable import IskraCore

final class PlayerDashAfterimageTests: XCTestCase {
    private let frame = 1.0 / 60
    private let seed: UInt64 = 39

    func testSpiderSamplesActualStepsAtSourceCadenceWithoutChangingGameplayRNG() throws {
        let battle = try fixture(branch: .c, rank: 5)
        var observed = [Int: PlayerDashAfterimage]()
        for tick in 1...22 {
            battle.step(seconds: frame, movement: tick == 1 ? Vector2(x: 1) : .zero, dash: tick == 1)
            let snapshot = battle.snapshot
            for sample in snapshot.dashAfterimages where observed[sample.id] == nil {
                observed[sample.id] = sample
                XCTAssertEqual(sample.position, snapshot.playerPosition)
                XCTAssertEqual(sample.startedAt, snapshot.visualTime)
            }
        }
        let samples = observed.values.sorted { $0.id < $1.id }
        XCTAssertEqual(samples.count, 6)
        XCTAssertEqual(samples.map(\.id), [1, 2, 3, 4, 5, 6])
        for (index, sample) in samples.enumerated() {
            let birth = Double(1 + index * 4) * frame
            XCTAssertEqual(sample.startedAt, birth, accuracy: 1e-8)
            XCTAssertEqual(sample.position.x, birth * 640 * 0.62, accuracy: 1e-8)
            XCTAssertEqual(sample.kind, .spiderLeap)
            XCTAssertEqual(sample.heading, 0)
            XCTAssertEqual(sample.duration, 0.11)
            XCTAssertEqual(sample.opacity, 0.26)
        }
        XCTAssertFalse(battle.snapshot.isDashing)
        battle.step(seconds: 0.12, movement: .zero)
        XCTAssertTrue(battle.snapshot.dashAfterimages.isEmpty)
        var untouched = BattleRandom(seed: seed)
        XCTAssertEqual(battle.random.next(), untouched.next())
    }

    func testSpiderKeepsResolvedWallAnchorAndRestartsCadenceForSecondLaunch() throws {
        let battle = try fixture(branch: .c, rank: 5)
        let wall = Battle.halfArena - Battle.playerRadius
        battle.position = BattlePoint(x: wall - 2, y: 0)
        battle.step(seconds: frame, movement: Vector2(x: 1), dash: true)
        let initial = try XCTUnwrap(battle.snapshot.dashAfterimages.first)
        XCTAssertEqual(initial.position, Vector2(x: wall))
        battle.step(seconds: 0.10, movement: .zero)
        XCTAssertEqual(battle.snapshot.dashAfterimages, [initial])
        battle.step(seconds: 0.253, movement: .zero)
        XCTAssertFalse(battle.snapshot.isDashing)
        XCTAssertTrue(battle.snapshot.dashAfterimages.isEmpty)

        battle.step(seconds: frame, movement: Vector2(y: 1), dash: true)
        let restarted = try XCTUnwrap(battle.snapshot.dashAfterimages.first)
        XCTAssertGreaterThan(restarted.id, initial.id)
        XCTAssertEqual(restarted.position, battle.snapshot.playerPosition)
        XCTAssertEqual(restarted.position.x, wall)
        XCTAssertGreaterThan(restarted.position.y, 0)
        XCTAssertEqual(restarted.heading, .pi / 2, accuracy: 1e-8)
    }

    func testBlinkEmitsSixAssembledGhostsOnResolvedSegmentAndRegularSplitDoesNot() throws {
        let blink = try fixture(branch: .b, rank: 5)
        let wall = Battle.halfArena - Battle.playerRadius
        blink.position = BattlePoint(x: wall - 72, y: 33)
        let startedAt = blink.snapshot.visualTime
        blink.step(seconds: frame, movement: Vector2(x: 1), dash: true)
        let snapshot = blink.snapshot
        XCTAssertEqual(snapshot.playerPosition, Vector2(x: wall, y: 33))
        XCTAssertEqual(snapshot.dashAfterimages.count, 6)
        for (index, sample) in snapshot.dashAfterimages.enumerated() {
            XCTAssertEqual(sample.kind, .phaseBlink)
            XCTAssertEqual(sample.position, Vector2(x: wall - 72 + 12 * Double(index), y: 33))
            XCTAssertEqual(sample.startedAt, startedAt)
            XCTAssertEqual(sample.duration, 0.30)
            XCTAssertEqual(sample.opacity, 0.45)
        }
        blink.step(seconds: 0.31, movement: .zero)
        XCTAssertTrue(blink.snapshot.dashAfterimages.isEmpty)

        let split = try fixture(branch: .c, rank: 3)
        split.step(seconds: 0.08, movement: Vector2(x: 1), dash: true)
        XCTAssertTrue(split.snapshot.isDashing)
        XCTAssertTrue(split.snapshot.dashAfterimages.isEmpty)
    }

    func testBlockingOverdriveAgesExistingGhostsWithoutSamplingPausedMotion() throws {
        let battle = try fixture(branch: .c, rank: 5)
        battle.step(seconds: 0.10, movement: Vector2(x: 1), dash: true)
        let active = battle.snapshot
        let last = try XCTUnwrap(active.dashAfterimages.last)
        battle.step(seconds: 0.40, movement: .zero, overdrive: true)
        let paused = battle.snapshot
        XCTAssertEqual(paused.hud.elapsed, active.hud.elapsed)
        XCTAssertEqual(paused.playerPosition, active.playerPosition)
        XCTAssertTrue(paused.dashAfterimages.isEmpty)
        XCTAssertGreaterThan(paused.visualTime, last.startedAt + last.duration)

        battle.step(seconds: 0.56, movement: .zero)
        let resumed = battle.snapshot
        XCTAssertGreaterThan(resumed.hud.elapsed, paused.hud.elapsed)
        let newSample = try XCTUnwrap(resumed.dashAfterimages.first)
        XCTAssertGreaterThan(newSample.startedAt, paused.visualTime)
        XCTAssertGreaterThan(newSample.id, last.id)
        XCTAssertEqual(newSample.kind, .spiderLeap)
    }

    private func fixture(branch: ChassisBranchID, rank: Int) throws -> Battle {
        let legs = try XCTUnwrap(ChassisModule(part: .legs, rank: rank, branch: branch))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [legs]))
        return Battle(seed: seed, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
                      startingLoadout: RobotLoadout(), sandbox: true, startingChassis: chassis)
    }
}
