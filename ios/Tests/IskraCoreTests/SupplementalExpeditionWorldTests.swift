import XCTest
@testable import IskraCore

final class SupplementalExpeditionWorldTests: XCTestCase {
    func testFoundryUsesOriginalInductionCellsAndSeamGeometry() throws {
        let world = SupplementalExpeditionWorld(sector: .foundry)
        let hazards = world.snapshot.hazards
        XCTAssertEqual(hazards.count, 6)
        XCTAssertEqual(hazards.first?.id, 0)
        XCTAssertEqual(Set(hazards.map(\.id)).count, hazards.count)
        XCTAssertTrue(world.snapshot.obstacles.allSatisfy { $0.sourceCell == nil })

        let seam = try plate(centerNear: Vector2(x: -1_004, y: 1_072), in: hazards)
        XCTAssertEqual(seam.center.x, -1004.2915651142598, accuracy: 1e-8)
        XCTAssertEqual(seam.center.y, 1071.9006451755763, accuracy: 1e-8)
        XCTAssertEqual(seam.seamHeading, -1.0877418076466674, accuracy: 1e-8)
        XCTAssertEqual(seam.radius, 74)
        XCTAssertEqual(seam.phase, .active)
        XCTAssertEqual(seam.progress, (7.022634306340478 - 6.7) / 0.8, accuracy: 1e-8)
    }

    func testGeneratedPulseAlreadyActiveOnDiscoveryDoesNotReapplyUntilNextCycle() throws {
        var world = SupplementalExpeditionWorld(sector: .foundry)
        let initialPulse = try XCTUnwrap(world.snapshot.hazards.first { fixture in
            guard case .inductionPlate(let plate) = fixture.snapshot else { return false }
            return plate.phase == .active
        })
        let initialFrames = world.advance(to: 0.1, playerPosition: .zero, playerRadius: 14)
        XCTAssertFalse(initialFrames.contains { $0.id == initialPulse.id && $0.frame.startsImpact })

        let unseen = world.advance(to: 3, playerPosition: Vector2(x: 1_900, y: -1_900), playerRadius: 14)
        XCTAssertFalse(unseen.contains { $0.id == initialPulse.id })
        let returnFrames = world.advance(to: 7.5, playerPosition: .zero, playerRadius: 14)
        XCTAssertTrue(returnFrames.contains { $0.id == initialPulse.id && $0.frame.startsImpact })
        let repeated = world.advance(to: 7.6, playerPosition: .zero, playerRadius: 14)
        XCTAssertFalse(repeated.contains { $0.id == initialPulse.id && $0.frame.startsImpact })
    }

    func testDockMatchesOriginalFixtureCellsAndOnlyOneAuthoredHazard() throws {
        var world = SupplementalExpeditionWorld(sector: .dock)
        let samples = [-1_920.0, -960, 0, 960, 1_920]
        var fixtures: [Int: SupplementalSectorObstacle] = [:]
        var elapsed = 0.0
        for y in samples {
            for x in samples {
                elapsed += 0.1
                let frames = world.advance(to: elapsed, playerPosition: Vector2(x: x, y: y), playerRadius: 14)
                XCTAssertTrue(frames.allSatisfy { $0.id == 0 })
                for structure in world.snapshot.obstacles { fixtures[structure.id] = structure }
            }
        }

        XCTAssertEqual(fixtures.values.filter { $0.sourceCell == nil }.count, 6)
        let cells = fixtures.values.compactMap(\.sourceCell)
        // Verified against structuresAround() in the original v34 files clipped to a 1,920-unit half extent.
        XCTAssertEqual(Set(cells), Set([
            .init(x: -3, y: -2), .init(x: -2, y: -2), .init(x: -2, y: 1), .init(x: -1, y: -3), .init(x: -1, y: 2),
            .init(x: 0, y: -3), .init(x: 0, y: 0), .init(x: 0, y: 1), .init(x: 1, y: 1), .init(x: 2, y: 1), .init(x: 2, y: 2),
        ]))
        let pipes = try XCTUnwrap(fixtures.values.first { $0.sourceCell == .init(x: 0, y: 0) })
        XCTAssertEqual(pipes.kind, .pipes)
        XCTAssertTrue(pipes.rotated)
        XCTAssertEqual(pipes.position.x, 418.201325699687, accuracy: 1e-8)
        XCTAssertEqual(pipes.position.y, -459.1553852520883, accuracy: 1e-8)
        XCTAssertEqual(pipes.shape, .rectangle(halfWidth: 9, halfDepth: 49.18909051083028))
        XCTAssertEqual(pipes.height, 30)

        _ = world.advance(to: elapsed + 0.1, playerPosition: pipes.position, playerRadius: 14)
        let pushed = world.resolveStructures(at: pipes.position, radius: 10)
        XCTAssertEqual(pushed.x, pipes.position.x + 19, accuracy: 1e-8)
        XCTAssertEqual(pushed.y, pipes.position.y, accuracy: 1e-8)
    }

    func testBoundedWorldExcludesProceduralFootprintsOutsideThePlayfield() {
        let bound = 440.0
        var dock = SupplementalExpeditionWorld(sector: .dock, halfExtent: bound)
        XCTAssertEqual(dock.snapshot.halfExtent, bound)
        XCTAssertEqual(dock.snapshot.obstacles.count, 6)
        _ = dock.advance(to: 0.1, playerPosition: Vector2(x: 430, y: -430), playerRadius: 14)
        XCTAssertTrue(dock.snapshot.obstacles.allSatisfy { $0.sourceCell == nil })

        let foundry = SupplementalExpeditionWorld(sector: .foundry, halfExtent: bound)
        XCTAssertEqual(foundry.snapshot.hazards.map(\.id), [0])
    }

    func testRouteEventsAreIndependentAndFirstBossEntryNeedsBeaconProximity() {
        for sector in SupplementalSectorID.allCases {
            let route = sector.definition.route
            var world = SupplementalExpeditionWorld(sector: sector)
            XCTAssertNil(world.firstBossEntry(from: route.beacon))
            let beacon = world.visitRoute(at: route.beacon)
            XCTAssertTrue(beacon.reachedBeacon)
            XCTAssertEqual(beacon.cacheScrap, 0)
            XCTAssertFalse(world.snapshot.cacheTaken)
            XCTAssertEqual(world.firstBossEntry(from: route.beacon), route.bossEntry)
            XCTAssertNil(world.firstBossEntry(from: .zero))
            XCTAssertNil(world.firstBossEntry(from: route.bossEntry))
            XCTAssertNil(world.firstBossEntry(from: Vector2(x: route.beacon.x, y: route.beacon.y - 171)))
            XCTAssertFalse(world.visitRoute(at: route.beacon).reachedBeacon)

            XCTAssertEqual(world.visitRoute(at: route.cache).cacheScrap, 12)
            XCTAssertEqual(world.visitRoute(at: route.cache).cacheScrap, 0)
            XCTAssertTrue(world.snapshot.cacheTaken && world.snapshot.beaconReached)
        }
    }

    private func plate(centerNear reference: Vector2, in states: [SupplementalExpeditionHazardState]) throws -> SupplementalInductionPlateState {
        try XCTUnwrap(states.compactMap { state in
            guard case .inductionPlate(let plate) = state.snapshot,
                  abs(plate.center.x - reference.x) < 1, abs(plate.center.y - reference.y) < 1 else { return nil }
            return plate
        }.first)
    }
}
