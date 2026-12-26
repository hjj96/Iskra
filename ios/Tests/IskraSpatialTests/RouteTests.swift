import XCTest
import IskraCore
@testable import IskraSpatial

final class RouteTests: XCTestCase {
    func testFoundryHatchesStayOnTheDangerousSideOfTheSeam() throws {
        var clock = SupplementalArenaHazards(sector: .foundry)
        var directions = Set<Int>()
        for time in [1.12, 1.9, 8.62, 9.4] {
            guard case .inductionPlate(let field) = clock.advance(to: time).snapshot else {
                return XCTFail("No foundry plate")
            }
            XCTAssertNotEqual(field.phase, .idle)
            let mesh = SpatialMesh()
            let deck = Deck(mesh: mesh)
            deck.induction(field, reduced: false)
            let marks = mesh.edges.filter { $0.start.w == 1.22 }
            XCTAssertGreaterThan(marks.count, 6)
            directions.insert(Int(field.unsafeNormal.y))
            for line in marks {
                for p in [line.a, line.b] {
                    let at = Vector2(x: Double(p.x), y: Double(p.y / SpatialAxes.stretch))
                    XCTAssertTrue(field.marksUnsafeHalf(at: at), "\(time) / \(at)")
                    XCTAssertEqual(p.z, deck.point(field.center).z)
                }
            }
        }
        XCTAssertEqual(directions, [-1, 1])
    }

    @MainActor func testRouteBriefingsShowMechanismsAndBothGoalsAtPhoneSize() async throws {
        for sector in SupplementalSectorID.allCases {
            let briefing = SpatialRouteBriefing(sector)
            await briefing.prepare()
            let route = sector.definition.route
            func signature(_ mesh: SpatialMesh) -> Int {
                var hash = Hasher()
                for v in mesh.solids { hash.combine(v.p) }
                for v in mesh.edges { hash.combine(v.start) }
                return hash.finalize()
            }
            for size in [CGSize(width: 282, height: 212), CGSize(width: 540, height: 212)] {
                let frame = briefing.pose(size: size, elapsed: 0, quiet: true)
                XCTAssertGreaterThan(frame.mesh.solids.count, 300)
                XCTAssertFalse(frame.transparent)
                let still = signature(frame.mesh)
                for p in route.obstacles.map(\.position) + [route.beacon, route.cache, .zero] {
                    let point = SpatialAxes.screen(SpatialAxes.floor(p))
                    XCTAssertLessThan(abs(point.x - frame.focus.x), frame.span.width * 0.49)
                    XCTAssertLessThan(abs(point.y - frame.focus.y), frame.span.height * 0.49)
                }
                XCTAssertEqual(signature(briefing.pose(size: size, elapsed: 18, quiet: true).mesh), still)
                let first = signature(briefing.pose(size: size, elapsed: 0, quiet: false).mesh)
                let next = signature(briefing.pose(size: size, elapsed: 1.25, quiet: false).mesh)
                XCTAssertNotEqual(first, next, sector.rawValue)
            }
        }
    }
}
