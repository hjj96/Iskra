import XCTest
@testable import IskraCore

final class SortieOpeningTests: XCTestCase {
    private func start(_ seed: UInt64, goal: BuildGoal? = nil,
                       rules: BattleConfiguration = SharedSortie.configuration) -> Battle {
        let game = Battle(robot: .iskra, seed: seed, configuration: rules,
                          armoryEnabled: true, permanentUpgrades: .init(upgrades: [.reroll:1, .banish:1]),
                          startingBuildGoal: goal)
        game.drop(.experience, at: .zero, value: 10)
        for _ in 0..<4 where game.snapshot.armoryChoices.isEmpty {
            game.step(seconds: 1.0/60, movement: .zero)
        }
        return game
    }

    func testOpeningContainsDifferentRoutesAndPhysicalParts() throws {
        var seen = Set<ChassisPart>(), combinations = Set<String>()
        for seed in 0..<72 {
            let game = start(UInt64(seed))
            let snapshot = game.snapshot
            let cards = snapshot.armoryChoices
            let parts = cards.compactMap(\.chassisPart)
            let guide = try XCTUnwrap(game.currentEvolutionGuide)
            let chassis = try XCTUnwrap(snapshot.chassis)
            XCTAssertEqual(cards.count, 3)
            XCTAssertEqual(Set(parts).count, 3)
            XCTAssertTrue(cards.contains { guide.recommends($0, in: chassis) })
            XCTAssertTrue(parts.contains { [.legs, .head, .arms].contains($0) })
            seen.formUnion(parts)
            combinations.insert(parts.map(\.rawValue).sorted().joined(separator:","))
        }
        XCTAssertEqual(seen, Set(ChassisPart.allCases))
        XCTAssertGreaterThanOrEqual(combinations.count, 6)
    }

    func testRerollIsRepeatableAndNeverSpendsOnReordering() {
        for seed in 0..<12 {
            let game = start(UInt64(seed))
            let replay = start(UInt64(seed))
            let first = game.snapshot.armoryChoices
            XCTAssertEqual(replay.snapshot.armoryChoices, first)
            XCTAssertTrue(game.rerollArmoryChoices())
            XCTAssertTrue(replay.rerollArmoryChoices())
            let next = game.snapshot.armoryChoices
            XCTAssertEqual(next, replay.snapshot.armoryChoices)
            XCTAssertEqual(Set(first.map(\.id)).intersection(next.map(\.id)).count,1)
        }
    }

    func testPriorityAndBanRemainAuthoritative() throws {
        for part in ChassisPart.allCases {
            let goal = try XCTUnwrap(BuildGoal.catalog.first { item in
                guard case .part(let p,_) = item else { return false }
                return p == part && item.isAvailable(achievements: [])
            })
            let game = start(751, goal:goal)
            let priority = try XCTUnwrap(game.snapshot.armoryChoices.first)
            XCTAssertEqual(priority.chassisPart, part)
            let other = try XCTUnwrap(game.snapshot.banishableArmoryChoices.first { $0.chassisPart != part })
            XCTAssertTrue(game.banish(other))
            XCTAssertFalse(game.snapshot.armoryChoices.contains(other))
            XCTAssertEqual(game.snapshot.armoryChoices.count,3)
            _ = game.rerollArmoryChoices()
            XCTAssertFalse(game.snapshot.armoryChoices.contains(other))
        }
    }

    func testEarlierQuickRulesKeepTheirOriginalOpening() {
        for seed in [1,22,840] {
            let game = start(UInt64(seed),rules:.init(quickSortie:true))
            XCTAssertEqual(game.snapshot.armoryChoices.compactMap(\.chassisPart),[.legs,.arms,.head])
        }
    }
}
