import XCTest
@testable import IskraCore

final class SerpentineTailTests: XCTestCase {
    func testWorkshopFittingKeepsTheDriveOutOfCampaignOffers() throws {
        var build = ChassisBuild()
        let leg = try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .g))
        let workshop = build.availableBranches(for: .legs, includeWorkshopOnly: true)
        XCTAssertEqual(workshop.first { $0.id == .g }?.name, "Змеиный привод")
        XCTAssertFalse(build.availableBranches(for: .legs).contains { $0.id == .g })
        XCTAssertFalse(BuildGoal.catalog.contains(.part(.legs, .g)))
        XCTAssertFalse(BuildGoal.part(.legs, .g).isAvailable(achievements: []))

        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 2)))
        XCTAssertFalse(build.rankUp(.legs, branch: .g))
        build.fit(leg)
        XCTAssertTrue(build.hasBranch(.legs, .g))
        XCTAssertTrue(build.rankUp(.legs))
        XCTAssertEqual(build[.legs].rank, 4)
        XCTAssertFalse(build.hovers)
        build.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .c)))
        XCTAssertTrue(build.hovers)
        XCTAssertTrue(build.hasBranch(.legs, .g))
    }

    func testRigidLinksFollowTheResolvedTurnAndKeepTheirPoseAtRest() {
        var tail = SerpentineTail()
        tail.reset(at: .zero, heading: 0)
        for x in 1...23 { tail.advance(to: Vector2(x: Double(x)), heading: 0) }
        for y in 1...13 { tail.advance(to: Vector2(x: 23, y: Double(y)), heading: .pi / 2) }

        let pose = tail.joints(heading: .pi / 2, scale: 1)
        XCTAssertEqual(pose.count, SerpentineTail.linkCount + 1)
        XCTAssertEqual(pose[1].x, 0, accuracy: 1e-8)
        XCTAssertLessThan(pose[1].y, 0)
        XCTAssertLessThan(pose[4].x, -5)
        let rest = SerpentineTail.rest(heading: 0, scale: 1)
        for index in 0..<SerpentineTail.linkCount {
            let actual = hypot(pose[index + 1].x - pose[index].x, pose[index + 1].y - pose[index].y)
            let expected = hypot(rest[index + 1].x - rest[index].x, rest[index + 1].y - rest[index].y)
            XCTAssertEqual(actual, expected, accuracy: 1e-8)
        }
        tail.advance(to: Vector2(x: 23, y: 13), heading: .pi / 2)
        XCTAssertEqual(tail.joints(heading: .pi / 2, scale: 1), pose)
    }

    func testTeleportDropsOldTravelInsteadOfStretchingTheTail() {
        var tail = SerpentineTail()
        tail.advance(to: .zero, heading: 0)
        tail.advance(to: Vector2(x: 25), heading: 0)
        let destination = Vector2(x: 250, y: 180)
        tail.advance(to: destination, heading: .pi / 2)

        var fresh = SerpentineTail()
        fresh.reset(at: destination, heading: .pi / 2)
        XCTAssertEqual(tail.joints(heading: .pi / 2, scale: 1), fresh.joints(heading: .pi / 2, scale: 1))
    }
}
