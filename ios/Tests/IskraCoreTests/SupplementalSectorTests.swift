import Foundation
import XCTest
@testable import IskraCore

final class SupplementalSectorTests: XCTestCase {
    func testExpeditionIDsAndStandardBossSchedulesStayOutsideTheNativeCampaign() throws {
        XCTAssertEqual(MapID.campaignCases, [.rust, .cryo, .neon, .orbit, .hive])
        XCTAssertEqual(SupplementalSectorID.allCases, [.foundry, .dock])
        XCTAssertNil(MapID(rawValue: SupplementalSectorID.foundry.rawValue))
        XCTAssertNil(MapID(rawValue: SupplementalSectorID.dock.rawValue))

        let encoded = try JSONEncoder().encode(SupplementalSectorID.allCases)
        XCTAssertEqual(String(decoding: encoded, as: UTF8.self), "[\"foundry\",\"dock\"]")
        XCTAssertEqual(try JSONDecoder().decode([SupplementalSectorID].self, from: encoded), [.foundry, .dock])

        let foundry = SupplementalSectorID.foundry.definition
        let dock = SupplementalSectorID.dock.definition
        XCTAssertEqual(foundry.bossSchedule.map(\.id), [.warden, .reaper, .hammer, .core])
        XCTAssertEqual(dock.bossSchedule.map(\.id), [.dockkeeper, .warden, .hammer, .core])
        XCTAssertEqual(foundry.bossSchedule.first?.name, "СТРАЖ РЕЛЕ")
        XCTAssertEqual(dock.bossSchedule.first?.name, "КРАНОВЩИК")
        for sector in [foundry, dock] {
            XCTAssertEqual(sector.bossSchedule.map(\.appearsAt), [300, 600, 900, 1_200])
            XCTAssertEqual(sector.bossSchedule.map(\.isFinal), [false, false, false, true])
        }
    }

    func testFoundryRouteAndAlternatingInductionPlateUseAuthoredGeometry() {
        let foundry = SupplementalSectorID.foundry.definition
        XCTAssertEqual(foundry.code, "С-6")
        XCTAssertEqual(foundry.hazard.center, Vector2(x: 0, y: 184))
        XCTAssertEqual(foundry.hazard.phaseOffset, 5)
        XCTAssertEqual(foundry.hazard.geometry, .inductionPlate(radius: 74, period: 7.5, warningAt: 5.6, impactAt: 6.7,
                                                               heading: 0, enemyDamageFraction: 0.65))
        XCTAssertEqual(foundry.hazard.proceduralPlacement?.seed, 686)
        XCTAssertEqual(foundry.route.shortcutPaths, [[.zero, Vector2(x: 0, y: 436)]])
        XCTAssertEqual(foundry.route.safePath.last, foundry.route.beacon)
        XCTAssertEqual(foundry.route.cache, Vector2(x: 0, y: 168))
        XCTAssertEqual(foundry.route.bossEntry, Vector2(x: 18, y: 576))
        XCTAssertEqual(foundry.route.obstacles.map(\.kind), [.pipes, .silo, .console, .crate, .tank, .reactor])
        XCTAssertEqual(foundry.route.obstacles.first?.shape, .rectangle(halfWidth: 9, halfDepth: 53.44))
        XCTAssertEqual(foundry.route.obstacles.last?.shape, .circle(radius: 22.48))
    }

    func testDockHasTwoCrossingsAndAlwaysOpenBypass() {
        let dock = SupplementalSectorID.dock.definition
        XCTAssertEqual(dock.code, "С-8")
        XCTAssertEqual(dock.hazard.center, Vector2(x: 0, y: 204))
        XCTAssertEqual(dock.hazard.geometry, .dockShutters(offset: 64, halfWidth: 52, halfDepth: 16,
                                                          halfPeriod: 3.2, warningDuration: 1.1))
        XCTAssertNil(dock.hazard.proceduralPlacement)
        XCTAssertEqual(dock.route.shortcutPaths.map { $0[1].x }, [-64, 64])
        XCTAssertEqual(dock.route.shortcutPaths.compactMap(\.last), [dock.route.beacon, dock.route.beacon])
        XCTAssertEqual(dock.route.safePath[2...3].map(\.x), [-194, -194])
        XCTAssertEqual(dock.route.obstacles.prefix(3).map(\.position.x), [-129, 0, 129])
        XCTAssertEqual(dock.route.obstacles[4].shape, .rectangle(halfWidth: 14, halfDepth: 47.44))
        XCTAssertEqual(dock.route.cache, Vector2(x: 0, y: 328))
        XCTAssertEqual(dock.route.beacon, Vector2(x: 0, y: 448))
        XCTAssertEqual(dock.route.bossEntry, Vector2(x: 14, y: 588))
    }

    func testSectorPoolsPreserveAuthoredOrderAndUseBaseTiming() {
        let foundry = SupplementalSectorID.foundry
        let dock = SupplementalSectorID.dock
        XCTAssertEqual(foundry.standardWave(atMinute: 2),
                       CampaignWaveDefinition(rate: 3.8, capacity: 100, pool: [.init(.bug, 9), .init(.tank, 2), .init(.charger, 2)]))
        XCTAssertEqual(foundry.standardWave(atMinute: 3).pool, [.init(.bug, 8), .init(.tank, 3), .init(.splitter, 2), .init(.charger, 1)])
        XCTAssertEqual(foundry.standardWave(atMinute: 4).pool.suffix(2), [.init(.charger, 1), .init(.shielder, 1)])
        XCTAssertEqual(foundry.standardWave(atMinute: 7).pool, [.init(.bug, 4), .init(.tank, 4), .init(.charger, 2),
                                                                .init(.gunner, 2), .init(.shielder, 3), .init(.kami, 2)])
        XCTAssertEqual(dock.standardWave(atMinute: 1).pool, [.init(.bug, 9), .init(.tank, 2)])
        XCTAssertEqual(dock.standardWave(atMinute: 2).pool, [.init(.bug, 8), .init(.tank, 2), .init(.charger, 1), .init(.shielder, 1)])
        XCTAssertEqual(dock.standardWave(atMinute: 3).pool, [.init(.bug, 6), .init(.tank, 5), .init(.kami, 2), .init(.splitter, 2), .init(.shielder, 1)])
        for sector in [foundry, dock] {
            XCTAssertEqual(sector.standardWave(atMinute: 20), CampaignWaves.wave(on: .rust, minute: 20, mode: .standard))
        }
    }
}
