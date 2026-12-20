import Foundation
import XCTest
@testable import IskraCore

final class ChassisTests: XCTestCase {
    func testFinishesSurviveMixedFittingSavesAndChassisRankChanges() throws {
        let sand = try XCTUnwrap(ChassisModule(part: .core, rank: 0, finish: .tank))
        let green = try XCTUnwrap(ChassisModule(part: .legs, rank: 0, finish: .snake))
        var build = try XCTUnwrap(ChassisBuild(modules: [sand, green]))
        XCTAssertEqual(build.totalRanks, 0)
        XCTAssertEqual(build.stats, ChassisBuild().stats)
        XCTAssertEqual(try JSONDecoder().decode(ChassisBuild.self, from: JSONEncoder().encode(build)), build)

        XCTAssertTrue(build.rankUp(.core))
        XCTAssertTrue(build.rankUp(.core))
        XCTAssertTrue(build.rankUp(.core, branch: .a))
        XCTAssertEqual(build[.core].finish, .tank)
        XCTAssertEqual(build[.legs].finish, .snake)
        XCTAssertTrue(build.setWorkshopForm(.prototype))
        XCTAssertEqual(build[.core], sand)
        XCTAssertEqual(build[.legs], green)

        let olderSave = #"{"modules":[{"part":"core","rank":0},{"part":"legs","rank":2,"finish":"laterFinish"}]}"#
        let decoded = try JSONDecoder().decode(ChassisBuild.self, from: Data(olderSave.utf8))
        XCTAssertNil(decoded[.core].finish)
        XCTAssertNil(decoded[.legs].finish)
        XCTAssertEqual(decoded[.legs].rank, 2)
    }

    func testV34ChassisCatalogKeepsActiveAndArchivedBranches() {
        XCTAssertEqual(ChassisPart.allCases, [.core, .legs, .arms, .head, .back])
        XCTAssertEqual(ChassisPart.core.chassisDefinition.activeBranches.map(\.id), [.a, .b, .c, .e])
        XCTAssertEqual(ChassisPart.legs.chassisDefinition.activeBranches.map(\.id), [.a, .c, .e, .f, .g])
        XCTAssertEqual(ChassisPart.legs.chassisDefinition.campaignBranches.map(\.id), [.a, .c, .e, .f])
        XCTAssertEqual(ChassisPart.arms.chassisDefinition.activeBranches.map(\.id), [.a, .b, .c, .e])
        XCTAssertEqual(ChassisPart.head.chassisDefinition.activeBranches.map(\.id), [.a, .b, .c, .e])
        XCTAssertEqual(ChassisPart.back.chassisDefinition.activeBranches.map(\.id), [.c, .g, .h, .j])
        let branches = ChassisPart.allCases.flatMap { $0.chassisDefinition.branches }
        XCTAssertEqual(branches.count, 32)
        XCTAssertEqual(branches.filter(\.isActive).count, 21)
        XCTAssertEqual(branches.filter(\.isWorkshopOnly).count, 1)
        XCTAssertEqual(branches.flatMap(\.variants).count, 30)
        XCTAssertTrue(branches.allSatisfy { $0.ranks.map(\.rank) == [3, 4, 5] && $0.modelStages.count == 3 })
        XCTAssertEqual(ChassisFamily.allCases.count, 11)
        XCTAssertEqual(ChassisFamily.allCases.filter { $0.definition.isActive }, [.carousel, .fort, .trapper, .lighthouse, .lancet, .interceptor])
    }

    func testWorkshopArchiveBranchesRoundTripAndCannotBeSelectedInCampaign() throws {
        let archived = try XCTUnwrap(ChassisModule(part: .legs, rank: 4, branch: .d))
        let build = try XCTUnwrap(ChassisBuild(modules: [archived]))
        XCTAssertEqual(try JSONDecoder().decode(ChassisBuild.self, from: JSONEncoder().encode(build)), build)

        let prior = #"{"modules":[{"part":"back","rank":5,"branch":"E"}]}"#
        let migrated = try JSONDecoder().decode(ChassisBuild.self, from: Data(prior.utf8))
        XCTAssertEqual(migrated[.back].branch, .b)
        XCTAssertEqual(migrated[.back].rank, 5)
        XCTAssertEqual(migrated[.back].rankDefinition?.name, "Сингулярность")

        var campaign = ChassisBuild()
        XCTAssertTrue(campaign.rankUp(.legs))
        XCTAssertTrue(campaign.rankUp(.legs))
        XCTAssertFalse(campaign.rankUp(.legs, branch: .d))
        XCTAssertFalse(campaign.rankUp(.legs))
        XCTAssertTrue(campaign.rankUp(.legs, branch: .c))
        XCTAssertFalse(campaign.rankUp(.legs, branch: .e))
        XCTAssertTrue(campaign.rankUp(.legs))
        XCTAssertTrue(campaign.rankUp(.legs))
        XCTAssertFalse(campaign.rankUp(.legs))
    }

    func testStartingRanksAndFormThresholds() {
        XCTAssertEqual(ChassisBuild(robot: .iskra)[.head].rank, 1)
        XCTAssertEqual(ChassisBuild(robot: .razryad)[.back].rank, 1)
        XCTAssertEqual(ChassisBuild(robot: .goliath)[.core].rank, 1)
        XCTAssertEqual(ChassisBuild(robot: .osa)[.legs].rank, 1)
        XCTAssertEqual(ChassisBuild(robot: .pepel)[.arms].rank, 1)
        XCTAssertEqual(ChassisBuild(robot: .omega).modules.map(\.rank), [1, 1, 1, 1, 1])
        XCTAssertEqual(ChassisBuild(robot: .omega).form, .combatUnit)
        XCTAssertEqual(ChassisForm.allCases.map(\.threshold), [0, 4, 9, 15, 22])
        XCTAssertEqual(ChassisForm.allCases.map(\.scale), [1, 1.07, 1.14, 1.22, 1.3])
        for form in ChassisForm.allCases {
            XCTAssertEqual(ChassisForm.forTotalRanks(form.threshold), form)
        }
        XCTAssertEqual(ChassisForm.forTotalRanks(8), .combatUnit)
        XCTAssertEqual(ChassisForm.forTotalRanks(14), .assault)
        XCTAssertEqual(ChassisForm.forTotalRanks(21), .colossus)
    }

    func testBuildAccumulatesRanksEditionsAndOnlyTheCurrentForm() throws {
        let build = try XCTUnwrap(ChassisBuild(modules: try [
            XCTUnwrap(ChassisModule(part: .core, rank: 5, branch: .a, variant: "counterplate")),
            XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .c, variant: "grip-feet")),
            XCTUnwrap(ChassisModule(part: .arms, rank: 5, branch: .c, variant: "through-array")),
            XCTUnwrap(ChassisModule(part: .head, rank: 4, branch: .c)),
            XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .c)),
        ]))
        XCTAssertEqual(build.totalRanks, 22)
        XCTAssertEqual(build.form, .omega)
        XCTAssertEqual(build.stats[.maxHp], 210, accuracy: 1e-8)
        XCTAssertEqual(build.stats[.armor], 8, accuracy: 1e-8)
        XCTAssertEqual(build.stats[.might], 0.62, accuracy: 1e-8)
        XCTAssertEqual(build.stats[.speed], 0.41, accuracy: 1e-8)
        XCTAssertEqual(build.stats[.cdr], 0.19, accuracy: 1e-8)
        XCTAssertEqual(build.stats[.dashCharges], 1, accuracy: 1e-8)
        XCTAssertTrue(build.hovers)
        XCTAssertTrue(build.spiderIgnoresSlow)
        XCTAssertEqual(build.dashDuration, 0.36)
        XCTAssertEqual(build.dashSpeedMultiplier, 0.62)
    }

    func testBodySpecialtiesBecomeAvailableAtTheCorrectRanks() throws {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .c)))
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 4, branch: .c)))
        build.fit(try XCTUnwrap(ChassisModule(part: .arms, rank: 5, branch: .c, variant: "through-array")))

        XCTAssertEqual(build.parameters(for: .visor)?["damage"], 14)
        XCTAssertEqual(build.parameters(for: .visor)?["reach"], 175)
        XCTAssertEqual(build.parameters(for: .spiderSting)?["count"], 3)
        XCTAssertNil(build.parameters(for: .spiderLeap))
        XCTAssertTrue(build.rankUp(.legs))
        XCTAssertEqual(build.parameters(for: .spiderLeap)?["webLife"], 3.2)
        let guns = try XCTUnwrap(build.parameters(for: .miniGuns))
        XCTAssertEqual(guns["count"], 6)
        XCTAssertEqual(guns["pierce"], 4)
        XCTAssertEqual(guns.number("cooldown"), 0.42 * 1.18, accuracy: 1e-8)

        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .e, variant: "step")))
        XCTAssertEqual(build.dashDuration, 0.15)
        XCTAssertEqual(build.dashRecoveryMultiplier, 0.75)
        XCTAssertNil(build.parameters(for: .spiderSting))
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .e, variant: "reverse")))
        XCTAssertEqual(build.moveSpeedMultiplier, 0.92)
        XCTAssertEqual(build.parameters(for: .turbineReversal)?["knockback"], 180)
    }

    func testLockedStabilizerAndModelFamiliesUseSourceRequirements() throws {
        var build = ChassisBuild()
        XCTAssertTrue(build.rankUp(.core))
        XCTAssertTrue(build.rankUp(.core))
        XCTAssertFalse(build.rankUp(.core, branch: .e))
        XCTAssertTrue(build.rankUp(.core, branch: .e, achievements: ["spillwaySluice"]))
        build.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 5, branch: .e, variant: "fast-brace")))
        let stabilizer = try XCTUnwrap(build.parameters(for: .stabilizer))
        XCTAssertEqual(stabilizer.number("settle"), 0.42 * 0.75, accuracy: 1e-8)
        XCTAssertEqual(stabilizer.number("damageScale"), 0.79, accuracy: 1e-8)
        XCTAssertEqual(stabilizer["knockback"], 210)

        build.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 3, branch: .c)))
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .b)))
        XCTAssertEqual(build.eligibleFamilies(), [.lighthouse])
        build.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .d)))
        build.fit(try XCTUnwrap(ChassisModule(part: .back, rank: 3, branch: .a)))
        XCTAssertEqual(build.eligibleFamilies(), [.lighthouse])
        XCTAssertEqual(build.eligibleFamilies(includeArchived: true), [.lighthouse, .heron])
    }

    func testInvalidSavedChassisFailsValidation() throws {
        let duplicate = #"{"modules":[{"part":"head","rank":2},{"part":"head","rank":1}]}"#
        let noBranch = #"{"modules":[{"part":"legs","rank":3}]}"#
        let wrongEdition = #"{"modules":[{"part":"head","rank":3,"branch":"C","variant":"false-command"}]}"#
        for invalid in [duplicate, noBranch, wrongEdition] {
            XCTAssertThrowsError(try JSONDecoder().decode(ChassisBuild.self, from: Data(invalid.utf8)))
        }
    }
}
