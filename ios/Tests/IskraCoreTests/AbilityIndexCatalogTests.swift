import XCTest
@testable import IskraCore

final class AbilityIndexCatalogTests: XCTestCase {
    func testIndexIncludesEveryWeaponEvolutionModuleBranchAndPrototypeOverdrive() {
        let all = AbilityIndexCatalog.entries
        let weapons = AbilityIndexCatalog.search("", in: .weapons)
        let paths = AbilityIndexCatalog.search("", in: .evolutions)
        XCTAssertEqual(weapons.count, 18)
        XCTAssertEqual(paths.count, 35)
        XCTAssertEqual(Set(weapons.map(\.id)), Set(WeaponID.allCases.map { "weapon/\($0.rawValue)" }))
        XCTAssertEqual(Set(paths.map(\.id)), Set(EvolutionID.allCases.map { "evolution/\($0.rawValue)" }))

        let chassis = AbilityIndexCatalog.search("", in: .chassis)
        let moduleIDs = ChassisPart.allCases.map { "module/\($0.rawValue)" }
        let branchIDs = ChassisPart.allCases.flatMap { part in
            part.chassisDefinition.branches.map { "branch/\(part.rawValue)/\($0.id.rawValue)" }
        }
        XCTAssertEqual(Set(chassis.map(\.id)), Set(moduleIDs + branchIDs))
        let overdriveIDs = RobotID.allCases.map { "overdrive/\($0.prototype.overdrive.id.rawValue)" }
        XCTAssertTrue(Set(overdriveIDs).isSubset(of: Set(all.map(\.id))))
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertTrue(all.allSatisfy { !$0.title.isEmpty && !$0.summary.isEmpty })
    }

    func testSlowFieldTechniqueUsesTheCurrentWeaponAndMatchesItsCombatRecipe() throws {
        let arc = try XCTUnwrap(AbilityIndexCatalog.entries.first { $0.id == "technique/returnCut" })
        let technique = try XCTUnwrap(ProgressionMap.techniques.first { $0.technique == .returnCut })
        XCTAssertEqual(arc.summary, technique.summary)
        XCTAssertTrue(arc.context?.contains(technique.weapon.displayName) == true)
        XCTAssertEqual(AbilityIndexCatalog.search("Вольт тормозное", in: .links).map(\.id), [arc.id])
    }

    func testSearchUsesDiacriticsAndMatchesRelatedEquipmentAndUpgradeText() throws {
        let edition = try XCTUnwrap(AbilityIndexCatalog.search("БЛАСТЕР тяжелое ядро", in: .editions).only)
        XCTAssertEqual(edition.id, "edition/blaster/heavy-kernel")
        XCTAssertEqual(edition.title, "Тяжёлое ядро")
        let branch = try XCTUnwrap(AbilityIndexCatalog.search("Бастион цитадель", in: .chassis).only)
        XCTAssertEqual(branch.id, "branch/core/A")
        XCTAssertTrue(AbilityIndexCatalog.search("тяжелое ядро", in: .evolutions).isEmpty)
        XCTAssertEqual(AbilityIndexCatalog.search("  \n  "), AbilityIndexCatalog.entries)
    }

    func testIndexIncludesAllEditionsAndUsesSourceUpgradeSummaries() {
        XCTAssertEqual(AbilityIndexCatalog.search("", in: .editions).count, 54)
        for id in PermanentUpgradeID.allCases {
            let entry = AbilityIndexCatalog.entries.first { $0.id == "upgrade/\(id.rawValue)" }
            XCTAssertEqual(entry?.title, id.data.name)
            XCTAssertEqual(entry?.summary, "\(id.data.summary) за ранг")
        }
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
