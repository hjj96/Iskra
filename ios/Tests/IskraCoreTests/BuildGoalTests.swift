import XCTest
@testable import IskraCore

final class BuildGoalTests: XCTestCase {
    func testIdentifiersUseSourceKeysAndCatalogExcludesArchivedBranches() throws {
        let goal = BuildGoal.part(.arms, .c)
        XCTAssertEqual(goal.id, "part:arms:C")
        XCTAssertEqual(BuildGoal(id: goal.id), goal)
        XCTAssertEqual(BuildGoal(id: "weapon:needleline"), .weapon(.blaster))
        XCTAssertEqual(BuildGoal(id: "part:arms:F"), .weapon(.grenadeLauncher))
        XCTAssertNil(BuildGoal(id: "part:back:D"))
        XCTAssertNil(BuildGoal(id: "weapon:arc:extra"))
        XCTAssertFalse(BuildGoal.catalog.contains(.part(.back, .d)))
        XCTAssertEqual(BuildGoal.catalog.filter { if case .weapon = $0 { return true }; return false }.count, WeaponID.allCases.count)
        XCTAssertEqual(try JSONDecoder().decode(BuildGoal.self, from: JSONEncoder().encode(goal)), goal)
    }

    func testGoalCountsGenuineMissesAndHoldsTheFourthLevelGuaranteeThroughRerolls() {
        var director = BuildGoalDirector()
        director.select(.weapon(.cannon))
        for level in 2...4 {
            XCTAssertTrue(director.beginOffer(level: level, hasTarget: true))
            XCTAssertFalse(director.isGuaranteed)
            director.finishOffer(hasTarget: true, includedTarget: false, isNewLevel: true)
            XCTAssertEqual(director.misses, level - 1)
            let newLevel = director.beginOffer(level: level, hasTarget: true)
            XCTAssertFalse(newLevel)
            director.finishOffer(hasTarget: true, includedTarget: false, isNewLevel: newLevel)
            XCTAssertEqual(director.misses, level - 1)
        }
        XCTAssertTrue(director.beginOffer(level: 5, hasTarget: true))
        XCTAssertTrue(director.isGuaranteed)
        director.finishOffer(hasTarget: true, includedTarget: true, isNewLevel: true)
        XCTAssertEqual(director.misses, 0)
        XCTAssertFalse(director.beginOffer(level: 5, hasTarget: true))
        XCTAssertTrue(director.isGuaranteed)
        director.select(.part(.arms, .c))
        XCTAssertEqual(director.misses, 0)
        XCTAssertFalse(director.isGuaranteed)
        XCTAssertFalse(director.beginOffer(level: 5, hasTarget: true))
    }

    func testUnavailableOffersCannotCountAsMissesAndRerolledMatchesResetTheStreak() {
        var director = BuildGoalDirector()
        director.select(.weapon(.arc))
        let missing = director.beginOffer(level: 2, hasTarget: false)
        director.finishOffer(hasTarget: false, includedTarget: false, isNewLevel: missing)
        XCTAssertEqual(director.misses, 0)
        let opened = director.beginOffer(level: 3, hasTarget: true)
        director.finishOffer(hasTarget: true, includedTarget: false, isNewLevel: opened)
        XCTAssertEqual(director.misses, 1)
        let rerolled = director.beginOffer(level: 3, hasTarget: true)
        director.finishOffer(hasTarget: true, includedTarget: true, isNewLevel: rerolled)
        XCTAssertEqual(director.misses, 0)
    }

    func testCatalystGuidanceStartsAtSevenAndMovesToTheHighestViableCompatiblePart() throws {
        let director = BuildGoalDirector()
        let goal = BuildGoal.weapon(.cryo)
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.cryo, level: 6))
        let back = try XCTUnwrap(ChassisModule(part: .back, rank: 2))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [back]))
        func progress(banished: Set<String> = []) -> BuildGoalProgress {
            director.progress(for: goal, loadout: loadout, chassis: chassis, achievements: [],
                              banished: banished, showingChoices: false)
        }
        XCTAssertNil(progress().catalyst)
        XCTAssertTrue(loadout.rankUp(.cryo))
        XCTAssertEqual(progress().catalyst, .back)
        XCTAssertEqual(progress().catalystRank, 2)
        XCTAssertTrue(progress().matches(ArmoryChoice(kind: .module(.back), level: 3)))
        XCTAssertFalse(progress().matches(ArmoryChoice(kind: .rankUp(.cryo), level: 8)))
        XCTAssertEqual(progress(banished: ["module/back"]).catalyst, .arms)
        for _ in 7..<12 { XCTAssertTrue(loadout.rankUp(.cryo)) }
        XCTAssertEqual(progress(banished: ["module/back", "module/arms"]).status, .unavailable)
    }

    func testCampaignPreviewReportsLockedBranchesAndWrongFits() throws {
        let locked = try XCTUnwrap(BuildGoal.catalog.first { !$0.isAvailable(achievements: []) })
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [arms]))
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.shock, in: .chest))
        XCTAssertTrue(loadout.equip(.arc, in: .shR))
        XCTAssertTrue(loadout.equip(.missiles, in: .shL))
        XCTAssertTrue(loadout.equip(.rail, in: .back))
        let battle = Battle(seed: 20, startingLoadout: loadout, startingChassis: chassis)
        XCTAssertEqual(battle.buildGoalProgress(for: locked)?.status, .locked)
        XCTAssertFalse(battle.setBuildGoal(locked))
        XCTAssertEqual(battle.buildGoalProgress(for: .part(.arms, .c))?.status, .unavailable)
        XCTAssertEqual(battle.buildGoalProgress(for: .part(.arms, .a))?.status, .complete)
        XCTAssertEqual(battle.buildGoalProgress(for: .weapon(.deflector))?.status, .unavailable)
    }

    func testBattleExposesCampaignGoalAndMatchingStackedLevelChoices() throws {
        let goal = BuildGoal.weapon(.blaster)
        let battle = Battle(seed: 21, startingBuildGoal: goal)
        XCTAssertEqual(battle.snapshot.buildGoal?.goal, goal)
        battle.drop(.experience, at: .zero, value: 40)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let offered = try XCTUnwrap(battle.snapshot.armoryChoices.first { battle.snapshot.buildGoal?.matches($0) == true })
        XCTAssertEqual(offered.kind, .rankUp(.blaster))
        battle.choose(offered)
        XCTAssertEqual(battle.snapshot.buildGoal?.rank, 2)
        XCTAssertNotNil(battle.snapshot.armoryChoices.first { battle.snapshot.buildGoal?.matches($0) == true })
        XCTAssertTrue(battle.setBuildGoal(nil))
        XCTAssertNil(battle.snapshot.buildGoal)

        let operation = Battle(seed: 21, startingOperation: .beacon, startingBuildGoal: goal)
        XCTAssertNil(operation.buildGoalProgress(for: goal))
        XCTAssertNil(operation.snapshot.buildGoal)
        XCTAssertFalse(operation.setBuildGoal(goal))
        let practice = Battle(seed: 21, sandbox: true, startingBuildGoal: goal)
        XCTAssertNil(practice.snapshot.buildGoal)
        XCTAssertFalse(practice.setBuildGoal(goal))
    }

    func testStackedLevelsGuaranteeTheGoalAfterThreeMissedOffers() throws {
        let battle = Battle(seed: 1, startingBuildGoal: .weapon(.deflector))
        battle.drop(.experience, at: .zero, value: 200)
        battle.step(seconds: 1.0 / 60, movement: .zero)

        for miss in 1...3 {
            let progress = try XCTUnwrap(battle.snapshot.buildGoal)
            XCTAssertEqual(progress.misses, miss)
            XCTAssertFalse(progress.isGuaranteed)
            let rank = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .rankUp(.blaster) })
            battle.choose(rank)
        }

        let guaranteed = try XCTUnwrap(battle.snapshot.buildGoal)
        XCTAssertTrue(guaranteed.isGuaranteed)
        XCTAssertEqual(guaranteed.misses, 0)
        XCTAssertTrue(battle.snapshot.armoryChoices.contains(where: guaranteed.matches))
    }

    func testGoldTrophyOffersTheGoalWeaponFirstWhenBothWeaponsAreEligible() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, in: .armR, level: 12))
        XCTAssertTrue(loadout.equip(.beltgun, in: .armL, level: 12))
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [arms]))
        let battle = Battle(seed: 20, startingLoadout: loadout, startingChassis: chassis, startingBuildGoal: .weapon(.beltgun))
        XCTAssertEqual(battle.snapshot.buildGoal?.status, .complete)
        XCTAssertEqual(battle.snapshot.buildGoal?.trophyReady, true)
        battle.drop(.trophy, at: .zero, value: 1)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.armoryChoices.compactMap(\.weapon), [.beltgun, .beltgun, .blaster, .blaster])
    }
}

final class WeightedLevelChoicesTests: XCTestCase {
    private let rank = ArmoryChoice(kind: .rankUp(.blaster), level: 2)
    private let module = ArmoryChoice(kind: .module(.arms), level: 2)
    private let equip = ArmoryChoice(kind: .equip(.arc, .shR), level: 1)
    private let other = ArmoryChoice(kind: .rankUp(.shock), level: 2)

    func testFourthCardUsesExactLuckThresholdAndSourceCategoryReserves() {
        XCTAssertEqual(LevelChoices.fourthCardChance(luck: 1), 0.08, accuracy: 1e-10)
        XCTAssertEqual(LevelChoices.fourthCardChance(luck: 1.25), 0.23, accuracy: 1e-10)
        XCTAssertEqual(LevelChoices.fourthCardChance(luck: 0.5), 0)
        XCTAssertEqual(LevelChoices.fourthCardChance(luck: 5), 0.7)
        let pool = candidates([rank, module, equip, other])
        func choices(_ first: Double, equipped: Int) -> [ArmoryChoice] {
            var draws = [first, 0, 0, 0]
            return LevelChoices.roll(pool: pool, fallback: [], campaign: true, equippedCount: equipped, luck: 1,
                                     target: nil, forceTarget: false, random: { draws.isEmpty ? 0 : draws.removeFirst() })
        }
        XCTAssertEqual(choices(0.079, equipped: 2).count, 4)
        let reserved = choices(0.08, equipped: 2)
        XCTAssertEqual(Set(reserved.map(\.id)), Set([rank, module, equip].map(\.id)))
        XCTAssertEqual(Set(choices(0.08, equipped: 3).map(\.id)), Set([rank, module, equip].map(\.id)))

        let ranksFirst = candidates([rank, other, equip, module])
        let keepEquippingOptional = LevelChoices.roll(pool: ranksFirst, fallback: [], campaign: true, equippedCount: 3,
                                                       luck: 1, target: nil, forceTarget: false, random: { 0.08 })
        XCTAssertFalse(keepEquippingOptional.contains(equip))
    }

    func testForcedGoalDisplacesItsOwnCategoryAndPreservesTheModuleOffer() {
        let targeted = ArmoryChoice(kind: .equip(.cannon, .armR), level: 1)
        let pool = candidates([rank, other, equip, targeted, module])
        let forced = LevelChoices.roll(pool: pool, fallback: [], campaign: true, equippedCount: 2, luck: 1,
                                       target: targeted, forceTarget: true, random: { 0.1 })
        XCTAssertEqual(Set(forced.map(\.id)), Set([rank, module, targeted].map(\.id)))
    }

    func testWeightedReserveUsesTheLinkedRankWeight() {
        let pool = [LevelChoices.Candidate(choice: rank, weight: 10), .init(choice: other, weight: 11),
                    .init(choice: module, weight: 9), .init(choice: equip, weight: 6)]
        let weighted = LevelChoices.roll(pool: pool, fallback: [], campaign: true, equippedCount: 2, luck: 1,
                                         target: nil, forceTarget: false, random: { 0.48 })
        XCTAssertTrue(weighted.contains(other))
        XCTAssertFalse(weighted.contains(rank))
    }

    func testOperationsKeepBothCategoriesAndUsePerksOnlyForEmptySeats() {
        let repair = ArmoryChoice(kind: .upgrade(.repair), level: 0)
        let additional = ArmoryChoice(kind: .rankUp(.arc), level: 2)
        let pool = candidates([rank, other, additional, module])
        let operation = LevelChoices.roll(pool: pool, fallback: [repair], campaign: false, equippedCount: 3, luck: 1,
                                          target: nil, forceTarget: false, random: { 0.1 })
        XCTAssertEqual(operation, [rank, other, module])
        let short = LevelChoices.roll(pool: candidates([rank, module]), fallback: [repair], campaign: true, equippedCount: 3,
                                      luck: 1, target: nil, forceTarget: false, random: { 0 })
        XCTAssertEqual(Set(short.map(\.id)), Set([rank, module, repair].map(\.id)))
    }

    private func candidates(_ choices: [ArmoryChoice]) -> [LevelChoices.Candidate] {
        choices.map { LevelChoices.Candidate(choice: $0, weight: 10) }
    }
}
