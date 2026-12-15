import Foundation
import XCTest
@testable import IskraCore

final class BeaconCollisionTests: XCTestCase {
    private let quiet = BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)
    private let frame = 1.0 / 60
    private let up = Vector2(y: 1)

    func testEveryCampaignMastStaysSolidAndCanBeActivatedExactlyOnce() throws {
        for sector in MapID.campaignCases {
            let battle = Battle(map: sector, seed: 11, configuration: quiet)
            let beacon = try XCTUnwrap(battle.snapshot.campaignRoute?.beacon)
            let base = BattlePoint(x: beacon.x, y: beacon.y)
            battle.position = base + BattlePoint(x: 0, y: -56)
            battle.step(seconds: 0.4, movement: up)
            let contact = battle.position
            let linked = try XCTUnwrap(battle.snapshot.campaignRoute?.beaconActivatedAt)
            XCTAssertLessThanOrEqual((contact - base).length, CampaignRouteSnapshot.beaconRadius)
            XCTAssertLessThanOrEqual(contact.y, base.y - 30)
            battle.step(seconds: 0.3, movement: up)
            XCTAssertEqual(battle.position, contact)
            XCTAssertEqual(battle.snapshot.campaignRoute?.beaconActivatedAt, linked)
            XCTAssertNotNil(battle.snapshot.campaignRoute?.bossEntry)
            battle.step(seconds: 0.25, movement: Vector2(x: 1, y: 1))
            XCTAssertGreaterThan(battle.position.x, contact.x + 14)
            XCTAssertGreaterThan((battle.position - base).length, 30)
            battle.step(seconds: 0.25, movement: Vector2(x: 1))
            battle.step(seconds: 0.50, movement: up)
            XCTAssertGreaterThan(battle.position.y, base.y)
        }
    }

    func testDashBlinkPushAndTracksStopAtNearSideWithoutLosingObjective() throws {
        for branch in [ChassisBranchID.a, .b, .c, .e] {
            var chassis = ChassisBuild(robot: .goliath)
            chassis.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: branch)))
            let battle = Battle(robot: .goliath, seed: 12, configuration: quiet, startingChassis: chassis)
            battle.position = BattlePoint(x: 0, y: 345)
            let forced = battle.resolvePlayerGround(BattlePoint(x: 0, y: 580))
            XCTAssertLessThanOrEqual(forced.y, 392)
            XCTAssertGreaterThanOrEqual(forced.y, 388)
            battle.step(seconds: 0.5, movement: up, dash: true)
            XCTAssertLessThanOrEqual(battle.position.y, 392, branch.rawValue)
            XCTAssertGreaterThanOrEqual(battle.position.y, 388, branch.rawValue)
            XCTAssertEqual(battle.snapshot.campaignRoute?.beaconReached, true)
            // Exact tangents and outward steps must not get stuck on the rim.
            let retreat = battle.resolvePlayerGround(battle.position + BattlePoint(x: 3, y: -10))
            XCTAssertEqual(retreat.y, battle.position.y - 10, accuracy: 1e-8)
            XCTAssertEqual(retreat.x, 3, accuracy: 1e-8)
        }
    }

    func testTemporaryRelayOnlyBlocksItsBaseAndReleasesItAfterFading() throws {
        let battle = Battle(seed: 30, configuration: quiet)
        let center = BattlePoint(x: 0, y: 62)
        battle.campaignRelay.station = .init(id: 20, position: center, reward: .surge)
        battle.step(seconds: 0.4, movement: up, dash: true)
        XCTAssertLessThanOrEqual(battle.position.y, center.y - 30)
        XCTAssertEqual(battle.snapshot.relay?.phase, .capturing)
        battle.advanceCampaignRelay(CampaignRelay.holdDuration)
        XCTAssertEqual(battle.campaignRelay.capturedCount, 1)
        XCTAssertEqual(battle.snapshot.relay?.phase, .captured)
        XCTAssertEqual(battle.snapshot.relaySurgeRemaining, 30, accuracy: 1e-8)
        let beyond = center + BattlePoint(x: 0, y: 62)
        XCTAssertEqual(battle.resolvePlayerGround(beyond), battle.position)
        battle.advanceCampaignRelay(3.1)
        XCTAssertNil(battle.snapshot.relay)
        XCTAssertEqual(battle.resolvePlayerGround(beyond), beyond)
        XCTAssertEqual(battle.campaignRelay.capturedCount, 1)
    }

    func testMastFollowsActualModeAndNeverCreatesAnInvisibleObstacle() throws {
        let operation = Battle(seed: 34, configuration: quiet, startingOperation: .beacon)
        operation.position = BattlePoint(x: 0, y: 350)
        operation.step(seconds: 0.5, movement: up, dash: true)
        XCTAssertLessThanOrEqual(operation.position.y, 392)
        XCTAssertEqual(operation.snapshot.operation?.goals[1].isComplete, true)

        for id in SupplementalSectorID.allCases {
            let beacon = id.definition.route.beacon
            let center = BattlePoint(x: beacon.x, y: beacon.y)
            for battle in [Battle(seed: 34, configuration: quiet, startingSupplementalArena: id),
                           Battle(seed: 34, configuration: quiet, startingSupplementalExpedition: id)] {
                battle.position = center + BattlePoint(x: 0, y: -55)
                battle.step(seconds: 0.35, movement: up, dash: true)
                XCTAssertLessThanOrEqual(battle.position.y, center.y - 30)
                XCTAssertGreaterThanOrEqual(battle.position.y, center.y - id.definition.route.beaconReach)
            }
        }
        let noMast = Battle(seed: 34, configuration: quiet, sandbox: true)
        noMast.position = BattlePoint(x: 0, y: 350)
        noMast.step(seconds: 0.5, movement: up, dash: true)
        XCTAssertGreaterThan(noMast.position.y, 422)
        XCTAssertLessThanOrEqual(noMast.resolvePlayerGround(BattlePoint(x: 0, y: 50_000)).y, Battle.halfArena - Battle.playerRadius)
    }

    func testCheckpointRetainsOriginalMovementRulesAcrossLoadAndResave() throws {
        XCTAssertNil(BattleConfiguration.friendChallenge.uses074Rules)
        XCTAssertEqual(quiet.uses074Rules, true)
        let data = try JSONEncoder().encode(quiet)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "uses074Rules")
        let legacy = try JSONDecoder().decode(BattleConfiguration.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(legacy.uses074Rules)
        for config in [quiet, legacy] {
            let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 9, configuration: config)
            let battle = setup.makeBattle(runID: UUID())
            for _ in 0..<190 { battle.step(seconds: frame, movement: up) }
            if config.uses074Rules == true { XCTAssertLessThanOrEqual(battle.position.y, 392) }
            else { XCTAssertGreaterThan(battle.position.y, 422) }
            XCTAssertEqual(battle.snapshot.campaignRoute?.beaconReached, true)
            var reloaded = battle
            for _ in 0..<2 {
                let checkpoint = try XCTUnwrap(reloaded.makeCheckpoint())
                let encoded = try JSONEncoder().encode(checkpoint)
                reloaded = try JSONDecoder().decode(BattleCheckpoint.self, from: encoded).restore()
                XCTAssertEqual(reloaded.snapshot, battle.snapshot)
                XCTAssertEqual(reloaded.uses074Rules, battle.uses074Rules)
            }
        }
    }
}
