import XCTest
@testable import IskraCore

final class SerpentEntranceTests: XCTestCase {
    private func open(map: MapID, at point: BattlePoint, player: BattlePoint = .zero,
                      rules: BattleConfiguration = .init()) -> Battle {
        let b = Battle(map: map, seed: 997, configuration: rules, armoryEnabled: true)
        b.position = player
        b.deployBoss(.serpent, campaignEntry: point)
        return b
    }

    private func check(_ battle: Battle, file: StaticString = #filePath, line: UInt = #line) throws {
        let head = try XCTUnwrap(battle.units.first { $0.boss == .serpent })
        let links = battle.units.filter { $0.serpentJoint != nil }
        XCTAssertEqual(links.count, 16, file: file, line: line)
        var prior = head
        var assigned: [BattlePoint] = [head.position]
        for (index, link) in links.enumerated() {
            let tag = "\(battle.map) / \(index) at \(link.position)"
            let distance = (prior.position - link.position).length
            XCTAssertLessThanOrEqual(distance, SerpentJoint.reach + 0.001, tag, file: file, line: line)
            XCTAssertGreaterThan(distance, 19.5, tag, file: file, line: line)
            XCTAssertGreaterThan((link.position - battle.position).length, Battle.playerRadius + link.radius, tag,
                                 file: file, line: line)
            for other in assigned.dropLast() {
                XCTAssertGreaterThan((link.position - other).length, SerpentJoint.radius * 1.65, tag, file: file, line: line)
            }
            XCTAssertEqual(link.serpentJoint?.previous, prior.id, tag, file: file, line: line)
            XCTAssertLessThanOrEqual(max(abs(link.position.x), abs(link.position.y)),
                                     Battle.halfArena - link.radius + 0.0001, tag, file: file, line: line)
            assigned.append(link.position)
            prior = link
        }
    }

    func testPhysicalArcAndTurretsRemainSeatedAtMaterialisation() throws {
        for map in MapID.allCases where map.data.bosses.contains(.serpent) {
            let b = open(map: map, at: .init(x: 42, y: 140))
            try check(b)
            let points = b.units.map(\.position)
            for _ in 0..<90 {
                b.step(seconds: 1.0 / 60, movement: .zero)
            }
            XCTAssertTrue(b.snapshot.projectiles.filter { $0.isSerpentVenom }.isEmpty)
            let links = b.units.filter { $0.serpentJoint != nil }
            XCTAssertEqual(links.count, 16)
            for (i, link) in links.enumerated() {
                XCTAssertLessThan((link.position - points[i+1]).length, 0.0001, "\(map) / \(i)")
            }
        }
    }

    func testBothWindingsNearArenaCornersAndEdges() throws {
        for ax in [-1.0, 0.0, 1.0] {
            for ay in [-1.0, 0.0, 1.0] where ax != 0 || ay != 0 {
                let b = open(map: .rust, at: BattlePoint(x: ax * 942, y: ay * 942),
                             player: BattlePoint(x: ax * 726, y: ay * 726))
                try check(b)
            }
        }
    }

    func testEntrancesFromAllBearingsUseConnectedSections() throws {
        for map in MapID.allCases where map.data.bosses.contains(.serpent) {
            for i in 0..<24 {
                let b = open(map: map, at: BattlePoint(angle: Double(i) * .pi / 12) * 238)
                try check(b)
                for unit in b.units {
                    let p = b.resolveWorldPosition(unit.position, radius: unit.radius, arenaRadius: unit.radius)
                    XCTAssertLessThan((unit.position - p).length, 0.001, "\(map) / \(i) / \(unit.position)")
                }
            }
        }
    }

    func testSerializedRulesKeepPreMetalReplaysAndFixedTrialsUnchanged() throws {
        let current = BattleConfiguration()
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(current)
        let old = try current.beforeCoiledSerpent()
        let resaved = try decoder.decode(BattleConfiguration.self, from: encoder.encode(old))
        let entry = BattlePoint(x: -57, y: 220)
        for config in [old, resaved, .friendChallenge] {
            XCTAssertNil(config.coiledSerpent)
            let b = open(map: .rust, at: entry, rules: config)
            XCTAssertTrue(b.units.allSatisfy { $0.position == entry })
        }
        let fromSave = try decoder.decode(BattleConfiguration.self, from: data)
        let before = open(map: .rust, at: entry, rules: current)
        let after = open(map: .rust, at: entry, rules: fromSave)
        try check(after)
        XCTAssertEqual(before.snapshot.enemies, after.snapshot.enemies)
    }
}

extension BattleConfiguration {
    func beforeCoiledSerpent() throws -> Self {
        let data = try JSONEncoder().encode(self)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(legacy.removeValue(forKey: "coiledSerpent"))
        return try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: legacy))
    }
}
