import XCTest
@testable import IskraCore

final class CampaignRouteTests: XCTestCase {
    private let frame = 1.0 / 60

    func testAllCampaignRoutesUseTheirAuthoredGroundAndAwardOneScaledCache() throws {
        let layouts: [(map: MapID, firstTurn: Vector2, height: Double, cacheY: Double, scrap: Int)] = [
            (.rust, Vector2(x: -65, y: 62), 422, 201, 12),
            (.cryo, Vector2(x: 79, y: 45), 392, 166, 24),
            (.neon, Vector2(x: 91, y: 46), 434, 233, 19),
            (.orbit, Vector2(x: -85, y: 42), 425, 183, 34),
            (.hive, Vector2(x: -92, y: 41), 431, 208, 29),
        ]
        for layout in layouts {
            let battle = fixture(on: layout.map)
            let initial = try XCTUnwrap(battle.snapshot.campaignRoute)
            XCTAssertEqual(initial.sector, layout.map)
            XCTAssertEqual(initial.safePath.count, 6)
            XCTAssertEqual(initial.safePath.first, .zero)
            XCTAssertEqual(initial.safePath.dropFirst().first, layout.firstTurn)
            XCTAssertEqual(initial.safePath.last, Vector2(y: layout.height))
            XCTAssertEqual(initial.shortcuts, [[.zero, Vector2(y: layout.height)]])
            XCTAssertEqual(initial.cache, Vector2(y: layout.cacheY))
            XCTAssertEqual(initial.hazardPosition, battle.snapshot.hazards.first?.position)
            XCTAssertEqual(initial.showsGuidance, layout.map != .rust)
            XCTAssertEqual(initial.showsBeaconObjective, layout.map != .rust)
            XCTAssertEqual(initial.showsCacheObjective, layout.map != .rust)
            XCTAssertFalse(initial.beaconReached)
            XCTAssertNil(initial.bossEntry)

            battle.position = BattlePoint(x: initial.cache.x + 20.01, y: initial.cache.y)
            battle.step(seconds: frame, movement: .zero)
            XCTAssertEqual(battle.snapshot.hud.scrap, 0)
            battle.position = BattlePoint(x: initial.cache.x + 20, y: initial.cache.y)
            battle.step(seconds: frame, movement: .zero)
            let collected = try XCTUnwrap(battle.snapshot.campaignRoute)
            XCTAssertEqual(battle.snapshot.hud.scrap, layout.scrap)
            XCTAssertTrue(collected.cacheTaken)
            XCTAssertEqual(collected.cacheCollectedAt, battle.snapshot.visualTime)
            XCTAssertFalse(collected.showsCacheObjective)
            XCTAssertFalse(collected.beaconReached)
            battle.step(seconds: frame, movement: .zero)
            XCTAssertEqual(battle.snapshot.hud.scrap, layout.scrap)
            XCTAssertEqual(battle.snapshot.campaignRoute?.cacheCollectedAt, collected.cacheCollectedAt)
        }
    }

    func testNeonSheltersAndBillboardStayInTheirSeparateAuthoredPositions() throws {
        let snapshot = fixture(on: .neon).snapshot
        let route = try XCTUnwrap(snapshot.campaignRoute)
        XCTAssertEqual(route.pockets.map(\.position), [Vector2(y: 157), Vector2(y: 251)])
        XCTAssertEqual(route.pockets.map(\.radius), [22, 22])
        XCTAssertEqual(route.safeLabelPosition, Vector2(x: 110, y: 74))
        XCTAssertEqual(route.shortcutLabelPosition, Vector2(x: -28, y: 52))
        XCTAssertEqual(snapshot.obstacles.first { $0.kind == .billboard }?.position, Vector2(x: 264, y: 250))
    }

    func testBeaconCanActivateBeforeCacheAndNeedsEveryFirstBossRangeGate() throws {
        var route = try XCTUnwrap(CampaignRoute(sector: .rust))
        let beacon = BattlePoint(x: 0, y: 422)
        let entry = Vector2(x: 16, y: 562)
        XCTAssertNil(route.bossEntry(at: beacon, firstBossPending: true))
        XCTAssertEqual(route.visit(at: beacon + BattlePoint(x: 34.01, y: 0), visualTime: 1), 0)
        XCTAssertFalse(route.snapshot(at: beacon, firstBossPending: true).beaconReached)
        XCTAssertEqual(route.visit(at: beacon + BattlePoint(x: 34, y: 0), visualTime: 2), 0)
        XCTAssertEqual(route.visit(at: BattlePoint(x: 0, y: 201), visualTime: 3), 12)
        XCTAssertEqual(route.visit(at: beacon, visualTime: 4), 0)
        let reached = route.snapshot(at: beacon, firstBossPending: true)
        XCTAssertEqual(reached.beaconActivatedAt, 2)
        XCTAssertEqual(reached.cacheCollectedAt, 3)
        XCTAssertEqual(reached.bossEntry, entry)
        XCTAssertNil(route.bossEntry(at: beacon, firstBossPending: false))

        XCTAssertEqual(route.bossEntry(at: BattlePoint(x: 16, y: 457), firstBossPending: true), entry)
        XCTAssertNil(route.bossEntry(at: BattlePoint(x: 16, y: 457.01), firstBossPending: true))
        XCTAssertEqual(route.bossEntry(at: BattlePoint(x: 16, y: 307), firstBossPending: true), entry)
        XCTAssertNil(route.bossEntry(at: BattlePoint(x: 16, y: 306.99), firstBossPending: true))
        XCTAssertEqual(route.bossEntry(at: BattlePoint(x: 175, y: 422), firstBossPending: true), entry)
        XCTAssertNil(route.bossEntry(at: BattlePoint(x: 175.01, y: 422), firstBossPending: true))
    }

    func testFirstBossUsesPriorPositionAndExistingBeaconWithoutChangingSeededRandomness() throws {
        let entry = Vector2(x: 16, y: 562)
        let routed = fixture(on: .rust, bossScale: 0.1)
        let unlinked = fixture(on: .rust, bossScale: 0.1)
        let tooCloseBeforeMoving = fixture(on: .rust, bossScale: 0.1)
        for battle in [routed, tooCloseBeforeMoving] {
            battle.position = BattlePoint(x: 0, y: 422)
            battle.step(seconds: frame, movement: .zero)
            XCTAssertTrue(battle.snapshot.campaignRoute?.beaconReached == true)
        }
        unlinked.step(seconds: frame, movement: .zero)
        for battle in [routed, unlinked, tooCloseBeforeMoving] { battle.time = 18 - frame }
        routed.position = BattlePoint(x: 16, y: 456.5)
        unlinked.position = routed.position
        tooCloseBeforeMoving.position = BattlePoint(x: 16, y: 457.5)

        routed.step(seconds: frame, movement: Vector2(y: 1))
        unlinked.step(seconds: frame, movement: Vector2(y: 1))
        tooCloseBeforeMoving.step(seconds: frame, movement: Vector2(y: -1))
        XCTAssertGreaterThan(routed.snapshot.playerPosition.y, 457)
        XCTAssertLessThan(tooCloseBeforeMoving.snapshot.playerPosition.y, 457)
        XCTAssertEqual(routed.snapshot.enemies.first { $0.boss == .hammer }?.position, entry)
        XCTAssertNotEqual(unlinked.snapshot.enemies.first { $0.boss == .hammer }?.position, entry)
        XCTAssertNotEqual(tooCloseBeforeMoving.snapshot.enemies.first { $0.boss == .hammer }?.position, entry)
        XCTAssertNil(routed.snapshot.campaignRoute?.bossEntry)
        XCTAssertEqual(routed.random.next(), unlinked.random.next())

        let arrivesAtBeaconOnBossTick = fixture(on: .rust, bossScale: 0.1)
        arrivesAtBeaconOnBossTick.time = 18 - frame
        arrivesAtBeaconOnBossTick.position = BattlePoint(x: 0, y: 387)
        arrivesAtBeaconOnBossTick.step(seconds: frame, movement: Vector2(y: 1))
        XCTAssertTrue(arrivesAtBeaconOnBossTick.snapshot.campaignRoute?.beaconReached == true)
        XCTAssertNotEqual(arrivesAtBeaconOnBossTick.snapshot.enemies.first { $0.boss == .hammer }?.position, entry)
    }

    func testCampaignMarkersAreSeparateFromOperationWorkshopAndSupplementalRoutes() {
        XCTAssertNil(Battle(map: .rust, seed: 39, sandbox: true).snapshot.campaignRoute)
        XCTAssertNil(Battle(seed: 39, startingOperation: .beacon).snapshot.campaignRoute)
        XCTAssertNil(Battle(seed: 39, startingSupplementalArena: .foundry).snapshot.campaignRoute)
        XCTAssertNil(Battle(seed: 39, startingSupplementalExpedition: .foundry).snapshot.campaignRoute)
    }

    private func fixture(on map: MapID, bossScale: Double = 1000) -> Battle {
        Battle(map: map, seed: 39, configuration: BattleConfiguration(bossTimeScale: bossScale, waveIntervalScale: 1000),
               armoryEnabled: true)
    }
}
