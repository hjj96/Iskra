import XCTest
@testable import IskraCore

final class EvolutionStepTests: XCTestCase {
    private func raised(_ part: ChassisPart, to target: Int) throws -> ChassisBuild {
        var frame = ChassisBuild()
        while frame[part].rank < target {
            let branch = frame[part].rank == 2 ? try XCTUnwrap(frame.availableBranches(for:part).first?.id) : nil
            guard frame.rankUp(part,branch:branch) else {
                XCTFail("Could not assemble \(part) at \(target)")
                break
            }
        }
        return frame
    }

    func testEveryOfferMatchesTheRecipeOfTheMountedWeaponInAllModes() throws {
        for progression in [ArmoryProgression.campaign,.operation,.expedition] {
            for id in WeaponID.allCases {
                guard let recipe = ProgressionMap.weapon(id).recipe(progression:progression) else { continue }
                for slot in id.preferredSlots {
                    var weapons = RobotLoadout()
                    XCTAssertTrue(weapons.equip(id,in:slot,level:recipe.weaponLevel-1))
                    let final = ArmoryChoice(kind:.rankUp(id),level:recipe.weaponLevel)
                    for catalyst in recipe.catalysts {
                        let frame = try raised(catalyst,to:recipe.catalystRank)
                        let offer = ArmoryChoicePreview(choice:final,loadout:weapons,chassis:frame)
                        let readout = try XCTUnwrap(offer.evolutionStep(chassis:frame,loadout:weapons,guide:nil,
                                                                       progression:progression,trophies:1))
                        XCTAssertEqual(readout.slot,slot)
                        XCTAssertEqual(readout.level,recipe.weaponLevel)
                        XCTAssertEqual(readout.catalyst,catalyst)
                        XCTAssertTrue(readout.assembled)
                        XCTAssertTrue(readout.opensEvolution)
                        XCTAssertFalse(readout.suppliesPart)
                        var result = weapons
                        XCTAssertTrue(result.rankUp(id,at:slot,progression:progression))
                        XCTAssertFalse(result.eligibleEvolutions(of:id,at:slot,catalystRanks:frame.ranks,
                                                               progression:progression).isEmpty)
                        XCTAssertNil(offer.evolutionStep(chassis:frame,loadout:result,guide:nil,progression:progression))
                    }
                }
            }
        }
    }

    func testBranchDoesNotClaimTrophyAndEitherChillerPartQualifies() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.cryo,in:.armL,level:12))
        for item in [ChassisPart.arms,.back] {
            let frame = try raised(item,to:2)
            for branch in frame.availableBranches(for:item) {
                let choice = ArmoryChoice(kind:.branch(item,branch.id),level:3)
                let card = ArmoryChoicePreview(choice:choice,loadout:kit,chassis:frame)
                let step = try XCTUnwrap(card.evolutionStep(chassis:frame,loadout:kit,guide:nil,
                                                            progression:.campaign))
                XCTAssertEqual(step.catalyst,item)
                XCTAssertEqual(step.rank,3)
                XCTAssertTrue(step.assembled)
                XCTAssertFalse(step.opensEvolution)
                XCTAssertTrue(step.suppliesPart)
            }
        }
        let armed = try raised(.arms,to:3)
        let other = ArmoryChoicePreview(choice:.init(kind:.module(.back),level:1),loadout:kit,chassis:armed)
        XCTAssertNil(other.evolutionStep(chassis:armed,loadout:kit,guide:nil,progression:.campaign))
    }

    func testRecipeTargetsCorrectDuplicateAndRespectsPlansBonusAndBans() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.flamer,in:.armR,level:12))
        XCTAssertTrue(kit.equip(.flamer,in:.armL,level:10))
        let frame = try raised(.back,to:3)
        XCTAssertTrue(kit.evolve(.flamer,at:.armR,into:.supernova,catalystRanks:frame.ranks,progression:.campaign))
        let offer = ArmoryChoice(kind:.rankUp(.flamer),level:12,addressedSlot:.armL)
        let card = ArmoryChoicePreview(choice:offer,loadout:kit,chassis:frame)
        let route = try XCTUnwrap(card.evolutionStep(chassis:frame,loadout:kit,guide:nil,progression:.campaign,
                                                     plans:[.armR:.supernova,.armL:.forgejet],trophies:1))
        XCTAssertTrue(card.usesPatrolBonus)
        XCTAssertTrue(route.opensEvolution)
        XCTAssertEqual(route.slot,.armL)
        XCTAssertEqual(route.plan,.forgejet)

        let before = try raised(.back,to:2)
        let part = ArmoryChoicePreview(choice:.init(kind:.module(.back),level:3),loadout:kit,chassis:before)
        XCTAssertEqual(part.evolutionStep(chassis:before,loadout:kit,guide:nil,progression:.campaign)?.slot,.armL)
        XCTAssertNil(part.evolutionStep(chassis:before,loadout:kit,guide:nil,progression:.campaign,
                                        banished:["rank/flamer"]))
        XCTAssertNil(card.evolutionStep(chassis:before,loadout:kit,guide:nil,progression:.campaign,
                                        banished:["module/back"]))
        let consumable = ArmoryChoicePreview(choice:.init(kind:.upgrade(.repair),level:1),loadout:kit,chassis:frame)
        XCTAssertNil(consumable.evolutionStep(chassis:frame,loadout:kit,guide:nil,progression:.campaign))
    }
}
