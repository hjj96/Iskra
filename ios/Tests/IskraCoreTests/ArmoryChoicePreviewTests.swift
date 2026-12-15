import XCTest
@testable import IskraCore

final class ArmoryChoicePreviewTests: XCTestCase {
    func testEveryWeaponPreviewMatchesTheActualMountedModelAndLevel() throws {
        for weapon in WeaponID.allCases {
            for slot in weapon.preferredSlots {
                var loadout = RobotLoadout()
                let first = ArmoryChoice(kind: .equip(weapon, slot), level: 1)
                let preview = ArmoryChoicePreview(choice: first, loadout: loadout, chassis: nil)
                XCTAssertNil(preview.previousWeapon)
                XCTAssertTrue(loadout.equip(weapon, in: slot))
                XCTAssertEqual(preview.weapon, loadout[slot])
                for level in 2...Armory.campaignLevelLimit {
                    let choice = ArmoryChoice(kind: .rankUp(weapon), level: level)
                    let card = ArmoryChoicePreview(choice: choice, loadout: loadout, chassis: nil)
                    XCTAssertEqual(card.previousWeapon, loadout[slot])
                    XCTAssertEqual(card.title, weapon.displayName)
                    XCTAssertTrue(loadout.rankUp(weapon))
                    XCTAssertEqual(card.weapon, loadout[slot])
                    XCTAssertFalse(card.summary.isEmpty)
                }
                let ranks = Dictionary(uniqueKeysWithValues: ChassisPart.allCases.map { ($0, Armory.catalystRank) })
                var descriptions = Set<String>()
                for path in weapon.evolutions {
                    let choice = ArmoryChoice(kind: .evolve(weapon, path), level: Armory.campaignLevelLimit)
                    let card = ArmoryChoicePreview(choice: choice, loadout: loadout, chassis: nil)
                    var installed = loadout
                    XCTAssertTrue(installed.evolve(weapon, into: path, catalystRanks: ranks))
                    XCTAssertEqual(card.weapon, installed[slot])
                    XCTAssertEqual(card.previousWeapon, loadout[slot])
                    XCTAssertTrue(descriptions.insert(try XCTUnwrap(card.highlight)).inserted)
                }
            }
        }
    }

    func testBranchPickerPreviewsOnlyTheSelectedBranchAndKeepsLaterRanks() throws {
        for part in ChassisPart.allCases {
            var chassis = ChassisBuild()
            for rank in 1..<ChassisBuild.branchRank {
                let choice = ArmoryChoice(kind: .module(part), level: rank)
                let card = ArmoryChoicePreview(choice: choice, loadout: nil, chassis: chassis)
                XCTAssertEqual(card.previousModule, chassis[part])
                XCTAssertTrue(chassis.rankUp(part))
                XCTAssertEqual(card.module, chassis[part])
                XCTAssertFalse(card.opensBranch)
            }
            let gateway = ArmoryChoice(kind: .module(part), level: ChassisBuild.branchRank)
            let picker = ArmoryChoicePreview(choice: gateway, loadout: nil, chassis: chassis)
            XCTAssertTrue(picker.opensBranch)
            XCTAssertNil(picker.module)
            XCTAssertEqual(picker.previousModule, chassis[part])

            for branch in chassis.availableBranches(for: part) {
                var installed = chassis
                let choice = ArmoryChoice(kind: .branch(part, branch.id), level: ChassisBuild.branchRank)
                let preview = ArmoryChoicePreview(choice: choice, loadout: nil, chassis: installed)
                XCTAssertFalse(preview.opensBranch)
                XCTAssertTrue(installed.rankUp(part, branch: branch.id))
                XCTAssertEqual(preview.module, installed[part])
                XCTAssertFalse(preview.summary.isEmpty)
                for rank in (ChassisBuild.branchRank + 1)...ChassisBuild.maxRank {
                    let step = ArmoryChoice(kind: .module(part), level: rank)
                    let card = ArmoryChoicePreview(choice: step, loadout: nil, chassis: installed)
                    XCTAssertEqual(card.previousModule, installed[part])
                    XCTAssertTrue(installed.rankUp(part))
                    XCTAssertEqual(card.module, installed[part])
                    XCTAssertEqual(card.summary, installed[part].rankDefinition?.summary)
                }
            }
        }
    }

    func testConsumablesDoNotPromiseAnAttachment() {
        let kinds = Upgrade.allCases.map(ArmoryChoice.Kind.upgrade) +
            SupplementalExpeditionFiller.allCases.map(ArmoryChoice.Kind.expeditionFiller)
        for kind in kinds {
            let choice = ArmoryChoice(kind: kind, level: 0)
            let preview = ArmoryChoicePreview(choice: choice, loadout: RobotLoadout(), chassis: ChassisBuild())
            XCTAssertNil(preview.weapon)
            XCTAssertNil(preview.module)
            XCTAssertFalse(preview.opensBranch)
            XCTAssertEqual(preview.summary, choice.summary)
        }
    }
}
