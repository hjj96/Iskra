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

    func testOpeningPairIsAnOfferedFreeMountAndKeepsTheOriginalTool() throws {
        for weapon in WeaponID.allCases {
            for origin in weapon.preferredSlots {
                var kit = RobotLoadout()
                XCTAssertTrue(kit.equip(weapon, in: origin, level: 2))
                let original = kit
                let alternatives = weapon.preferredSlots.filter { $0 != origin }
                let copies = alternatives.map { ArmoryChoice(kind: .equip(weapon, $0), level: 1, addressedSlot: $0) }
                let candidate = ArmoryChoicePreview.openingPair(in: kit, offers: copies.reversed())
                if alternatives.isEmpty {
                    XCTAssertNil(candidate)
                    continue
                }
                let pair = try XCTUnwrap(candidate)
                XCTAssertEqual(pair.first, kit[origin])
                XCTAssertEqual(pair.loadout[origin], kit[origin])
                XCTAssertEqual(pair.loadout.weapons.count, 2)
                XCTAssertTrue(alternatives.contains(pair.second.slot))
                XCTAssertEqual(pair.second.level, 1)
                XCTAssertEqual(pair.second.weapon, weapon)
                XCTAssertEqual(pair.loadout[pair.second.slot], pair.second)
                XCTAssertEqual(kit, original)
                XCTAssertNil(ArmoryChoicePreview.openingPair(in: pair.loadout, offers: copies))
                let fitting = try XCTUnwrap(WeaponFitting.preview(before: kit, after: pair.loadout, at: pair.second.slot))
                XCTAssertEqual(fitting.wakeSequence, [pair.second.slot, origin])
                let mirror: [MountSlot: MountSlot] = [.armL: .armR, .armR: .armL, .shL: .shR, .shR: .shL]
                if let slot = mirror[origin], alternatives.contains(slot) { XCTAssertEqual(slot, pair.second.slot) }
            }
        }
    }

    func testFirstQuickSortiePreviewMatchesTheActualChoiceAndChangesNothingUntilConfirmed() throws {
        for robot in RobotID.allCases {
            let game = Battle(robot: robot, seed: 7, configuration: SharedSortie.configuration, armoryEnabled: true)
            for step in 0..<2_400 {
                let t = Double(step) / 80
                let move = robot == .iskra ? Vector2.zero : Vector2(x: cos(t), y: sin(t))
                game.step(seconds: 1 / 60, movement: move)
                if game.snapshot.phase == .choosingUpgrade { break }
            }
            let opening = game.snapshot
            XCTAssertEqual(opening.phase, .choosingUpgrade, robot.rawValue)
            XCTAssertLessThanOrEqual(opening.hud.level, 2)
            let current = try XCTUnwrap(opening.loadout)
            let copies = game.additionalMountChoices
            let pair = ArmoryChoicePreview.openingPair(in: current, offers: copies)
            XCTAssertEqual(game.snapshot.loadout, current)
            XCTAssertEqual(game.snapshot.armoryChoices, opening.armoryChoices)
            XCTAssertEqual(game.snapshot.hud, opening.hud)
            if robot == .iskra {
                XCTAssertEqual(pair?.second.slot, .armL)
                XCTAssertEqual(pair?.second.weapon, .blaster)
            }
            if copies.isEmpty {
                XCTAssertNil(pair)
                continue
            }
            let preview = try XCTUnwrap(pair, robot.rawValue)
            let choice = try XCTUnwrap(copies.first { $0.slot == preview.second.slot })
            game.choose(choice)
            XCTAssertEqual(game.snapshot.loadout, preview.loadout)
            XCTAssertTrue(game.additionalMountChoices.isEmpty)
        }
    }

    func testOpeningPairDoesNotInventASocketOrTurnARegularChoiceIntoACopy() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.blaster, in: .armR))
        let invalid: [ArmoryChoice] = [
            .init(kind: .equip(.blaster, .armL), level: 1),
            .init(kind: .equip(.blaster, .armL), level: 1, addressedSlot: .shR),
            .init(kind: .equip(.blaster, .armR), level: 1, addressedSlot: .armR),
            .init(kind: .equip(.blaster, .armL), level: 2, addressedSlot: .armL),
            .init(kind: .equip(.flamer, .armL), level: 1, addressedSlot: .armL),
            .init(kind: .rankUp(.blaster), level: 2, addressedSlot: .armL)
        ]
        XCTAssertNil(ArmoryChoicePreview.openingPair(in: kit, offers: []))
        XCTAssertNil(ArmoryChoicePreview.openingPair(in: kit, offers: invalid))
        let shoulder = ArmoryChoice(kind: .equip(.blaster, .shR), level: 1, addressedSlot: .shR)
        XCTAssertEqual(ArmoryChoicePreview.openingPair(in: kit, offers: invalid + [shoulder])?.second.slot, .shR)
    }
}
