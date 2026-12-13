import XCTest
@testable import IskraCore

final class BattleWorldTests: XCTestCase {
    private let frame = 1.0 / 60

    func testRustPressWarnsThenDamagesThePilotOncePerStrike() throws {
        let battle = Battle(seed: 12, configuration: BattleConfiguration(waveIntervalScale: 100))
        let first = try XCTUnwrap(battle.snapshot.hazards.first)
        XCTAssertEqual(first.kind, .press)
        XCTAssertEqual(first.phase, .idle)
        XCTAssertEqual(first.radius, 44)
        battle.step(seconds: 1, movement: Vector2(y: 1))
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .warning)
        let fullHealth = battle.snapshot.hud.health
        advance(battle, for: 0.49)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .active)
        XCTAssertEqual(battle.snapshot.hud.health, fullHealth - 14 - 1.48 / 60 * 0.8, accuracy: 0.01)
        let struckHealth = battle.snapshot.hud.health
        advance(battle, for: 0.72)
        XCTAssertEqual(battle.snapshot.hud.health, struckHealth)
        XCTAssertEqual(battle.snapshot.hazards.first?.id, first.id)
    }

    func testRustPressBrakesTheHammerMidChargeAndCancelsItsFollowUp() throws {
        let configuration = BattleConfiguration(bossTimeScale: 4.28 / 180, bossHealthScale: 10, waveIntervalScale: 1_000)
        let battle = Battle(seed: 0x44, configuration: configuration)
        for _ in 0..<2 { battle.step(seconds: 1, movement: Vector2(y: 1)) }
        advance(battle, for: 7)
        let hammer = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.units[hammer].position = BattlePoint(x: 0, y: 35)
        battle.units[hammer].health = battle.units[hammer].maxHealth * 0.60
        advance(battle, for: 1.26)
        let running = battle.snapshot
        XCTAssertEqual(running.bossPose?.stage, .active)
        guard case .lane(_, let plannedEnd, _) = try XCTUnwrap(running.telegraphs.first?.shape) else {
            return XCTFail("The Hammer never showed its charge lane")
        }
        advance(battle, for: 0.03)
        let braked = battle.snapshot
        XCTAssertEqual(braked.hazards.first?.phase, .active)
        XCTAssertEqual(braked.bossPose?.stage, .recover)
        XCTAssertTrue(braked.hud.bossVulnerable)
        XCTAssertEqual(running.hud.bossHealth - braked.hud.bossHealth, 0.05, accuracy: 0.001)
        let stopped = try XCTUnwrap(braked.enemies.first { $0.boss == .hammer })
        XCTAssertLessThan(distance(stopped.position, braked.hazards[0].position), braked.hazards[0].radius + stopped.radius)
        XCTAssertGreaterThan(distance(stopped.position, plannedEnd), 150)
        advance(battle, for: 1.85)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.enemies.first { $0.boss == .hammer }?.position, stopped.position)
    }

    func testHammerPhaseThreeRetargetsThenLeavesHotTracksAndMarksThreeFissures() throws {
        let configuration = BattleConfiguration(bossTimeScale: 0.01, bossHealthScale: 20, waveIntervalScale: 1_000)
        let battle = Battle(seed: 0x44, configuration: configuration)
        advance(battle, for: 6.55)
        let hammer = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.units[hammer].position = BattlePoint(x: -160, y: 0)
        battle.units[hammer].health = battle.units[hammer].maxHealth * 0.30

        var firstLane: TelegraphState?
        var secondLane: TelegraphState?
        var firstFissures = [TelegraphState]()
        var impactTimes = [Int: Double]()
        var longestTrail = 0
        var sawBays = false
        for _ in 0..<1_050 {
            let snapshot = battle.snapshot
            guard snapshot.phase == .playing else { break }
            let trail = snapshot.telegraphs.filter { $0.kind == .hotTrack && $0.isActive }
            longestTrail = max(longestTrail, trail.count)
            let bays = snapshot.telegraphs.filter { $0.kind == .hammerBay && !$0.isActive }
            sawBays = sawBays || bays.count == 2
            let fissures = snapshot.telegraphs.filter { $0.kind == .hammerFissure }
            if firstFissures.isEmpty, fissures.count == 3 { firstFissures = fissures }
            for mark in fissures where mark.isActive && impactTimes[mark.id] == nil {
                impactTimes[mark.id] = snapshot.hud.elapsed
            }
            if impactTimes.count == 3 { break }

            var movement = Vector2.zero
            if let lane = snapshot.telegraphs.first(where: { $0.kind == .attack && !$0.isActive }),
               case .lane(let start, let end, _) = lane.shape {
                if firstLane == nil { firstLane = lane }
                else if lane.id != firstLane?.id && secondLane == nil { secondLane = lane }
                let heading = Vector2(x: end.x - start.x, y: end.y - start.y)
                let side = heading.x * (snapshot.playerPosition.y - start.y) - heading.y * (snapshot.playerPosition.x - start.x)
                if abs(side) < 70 * hypot(heading.x, heading.y) {
                    let sign = side >= 0 ? 1.0 : -1.0
                    movement = Vector2(x: -heading.y * sign, y: heading.x * sign)
                }
            } else if let boss = snapshot.enemies.first(where: { $0.boss == .hammer }),
                      distance(boss.position, snapshot.playerPosition) < 90 {
                movement = Vector2(x: snapshot.playerPosition.x - boss.position.x, y: snapshot.playerPosition.y - boss.position.y)
            }
            battle.step(seconds: frame, movement: movement)
        }

        guard case .lane(let firstStart, let firstEnd, _) = try XCTUnwrap(firstLane?.shape),
              case .lane(let secondStart, let secondEnd, _) = try XCTUnwrap(secondLane?.shape) else {
            return XCTFail("The upgraded Hammer did not show both charge lanes")
        }
        XCTAssertLessThan(distance(firstEnd, secondStart), 1e-8)
        XCTAssertGreaterThan(abs(firstEnd.y - firstStart.y - secondEnd.y + secondStart.y), 50)
        XCTAssertGreaterThan(longestTrail, 3)
        XCTAssertTrue(sawBays)
        XCTAssertEqual(firstFissures.count, 3)
        let impacts = firstFissures.compactMap { impactTimes[$0.id] }
        XCTAssertEqual(impacts.count, 3)
        if impacts.count == 3 {
            XCTAssertEqual(impacts[1] - impacts[0], 0.24, accuracy: frame)
            XCTAssertEqual(impacts[2] - impacts[1], 0.24, accuracy: frame)
        }
    }

    private func advance(_ battle: Battle, for seconds: Double) {
        let frames = Int((seconds / frame + 1e-8).rounded(.down))
        for _ in 0..<frames {
            battle.step(seconds: frame, movement: .zero)
        }
        let remaining = seconds - Double(frames) * frame
        if remaining > 1e-8 { battle.step(seconds: remaining, movement: .zero) }
    }

    private func distance(_ a: Vector2, _ b: Vector2) -> Double { hypot(a.x - b.x, a.y - b.y) }
}
