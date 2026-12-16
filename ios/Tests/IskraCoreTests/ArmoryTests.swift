import Foundation
import XCTest
@testable import IskraCore

final class ArmoryTests: XCTestCase {
    func testV34CatalogCoversEveryFamilyAndEvolution() {
        XCTAssertEqual(WeaponID.allCases, [
            .blaster, .drones, .arc, .missiles, .flamer, .mines, .gravity, .cryo, .rail,
            .saw, .nanites, .shock, .magnet, .volt, .beltgun, .cannon, .grenadeLauncher, .deflector,
        ])
        XCTAssertEqual(MountSlot.allCases, [.armR, .armL, .shR, .shL, .back, .chest])
        let evolutions = WeaponID.allCases.flatMap(\.evolutions)
        XCTAssertEqual(evolutions.count, 35)
        XCTAssertEqual(Set(evolutions), Set(EvolutionID.allCases))
        XCTAssertEqual(WeaponID.allCases.flatMap(\.variants).count, 24)
        XCTAssertEqual(WeaponID.allCases.filter { $0.definition.campaignOnly }, [.grenadeLauncher, .deflector])

        for weapon in WeaponID.allCases {
            XCTAssertEqual(weapon.definition.levels.map(\.level), Array(2 ... 12))
            XCTAssertEqual(weapon.definition.stages.count, 4)
            XCTAssertFalse(weapon.preferredSlots.isEmpty)
            XCTAssertTrue(weapon.evolutions.allSatisfy { $0.definition.weapon == weapon })
            XCTAssertFalse(weapon.definition.summary.isEmpty)
        }
        XCTAssertEqual(WeaponID.grenadeLauncher.preferredSlots, [.armL, .armR, .shL, .shR])
        XCTAssertEqual(WeaponID.deflector.preferredSlots, [.chest, .shL, .shR, .back])
        XCTAssertEqual(WeaponID.missiles.variants.first { $0.id == "second" }?.unlock?.boss, "hive")
        XCTAssertEqual(WeaponID.cryo.catalysts(campaign: true), [.arms, .back])
        XCTAssertEqual(WeaponID.volt.catalysts(campaign: true), [.legs, .head])
        XCTAssertEqual(WeaponID.grenadeLauncher.catalysts(campaign: true), [.arms, .legs])
    }

    func testLevelsAndEvolutionsRetainSourceStagesAndStats() throws {
        let stages = try (1 ... 12).map { level in
            try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: level)).stage
        }
        XCTAssertEqual(stages, [1, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 3])
        XCTAssertEqual(Armory.workshopPreviewLevels, [1, 4, 8, 8])

        let veteran = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 12))
        XCTAssertEqual(veteran.stats["dmg"], 39)
        XCTAssertEqual(veteran.stats["amount"], 4)
        XCTAssertEqual(veteran.stats["pierce"], 4)
        XCTAssertEqual(veteran.stats.number("cd"), 0.64, accuracy: 1e-8)
        XCTAssertEqual(veteran.iconName, "armory-icon-blaster-3")

        let primary = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 8, evolution: .annihilator))
        let alternate = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armL, level: 12, evolution: .needleline))
        XCTAssertEqual(primary.stage, 4)
        XCTAssertEqual(primary.iconName, "armory-icon-blaster-4")
        XCTAssertEqual(alternate.iconName, "armory-icon-blaster-4-needleline")
        XCTAssertEqual(alternate.stats["dmg"], 28)
        XCTAssertEqual(alternate.stats["amount"], 5)
        XCTAssertEqual(alternate.displayName, "Пробойная линия")
        XCTAssertEqual(alternate.colorHex, "#86f4ff")
        XCTAssertNil(EquippedWeapon(weapon: .blaster, slot: .armR, level: 7, evolution: .needleline))
    }

    func testVariantsValidateMinimumLevelAndPreserveMechanicalTradeoffs() throws {
        XCTAssertNil(EquippedWeapon(weapon: .blaster, slot: .armR, level: 3, variant: "far-lens"))
        XCTAssertNil(EquippedWeapon(weapon: .cannon, slot: .armL, level: 8, variant: "far-lens"))

        let heavy = try XCTUnwrap(EquippedWeapon(weapon: .blaster, slot: .armR, level: 4, variant: "heavy-kernel"))
        XCTAssertEqual(heavy.variantDefinition?.rarity, .legendary)
        XCTAssertEqual(heavy.stats.number("dmg"), 19.95, accuracy: 1e-8)
        XCTAssertEqual(heavy.stats.number("speed"), 385.4, accuracy: 1e-8)
        XCTAssertEqual(heavy.stats.number("cd"), 1.045, accuracy: 1e-8)

        let arc = try XCTUnwrap(EquippedWeapon(weapon: .arc, slot: .shR, level: 12, evolution: .stormdome, variant: "death-cascade"))
        XCTAssertTrue(arc.stats.flag("deathCascade"))
        XCTAssertEqual(arc.stats.number("big"), 62.4, accuracy: 1e-8)

        let belt = try XCTUnwrap(EquippedWeapon(weapon: .beltgun, slot: .armL, level: 8, evolution: .crossbelt, variant: "long-box"))
        XCTAssertEqual(belt.stats["rounds"], 13)
        XCTAssertEqual(belt.stats.number("cd"), 1.875, accuracy: 1e-8)
    }

    func testLoadoutPlacementUsesPreferencesAndSwapsOnlyCompatibleMounts() {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, level: 4))
        XCTAssertTrue(loadout.setVariant("far-lens", for: .blaster))
        XCTAssertTrue(loadout.equip(.cryo))
        XCTAssertTrue(loadout.equip(.rail))
        XCTAssertTrue(loadout.equip(.drones))
        XCTAssertTrue(loadout.equip(.arc, in: .shR))
        XCTAssertTrue(loadout.equip(.deflector))
        XCTAssertEqual(loadout.weapons.count, 6)
        XCTAssertEqual(loadout[.armR]?.weapon, .blaster)
        XCTAssertEqual(loadout[.armL]?.weapon, .cryo)
        XCTAssertEqual(loadout[.chest]?.weapon, .deflector)

        let before = loadout
        XCTAssertFalse(loadout.equip(.cannon, in: .armL))
        XCTAssertFalse(loadout.equip(.blaster))
        XCTAssertFalse(loadout.move(.rail, to: .shL))
        XCTAssertFalse(loadout.move(.blaster, to: .back))
        XCTAssertEqual(loadout, before)

        XCTAssertTrue(loadout.move(.blaster, to: .armL))
        XCTAssertEqual(loadout[.armR]?.weapon, .cryo)
        XCTAssertEqual(loadout[.armL]?.variant, "far-lens")
        XCTAssertTrue(loadout.remove(.rail))
        XCTAssertFalse(loadout.equip(.cryo, in: .back))
        XCTAssertTrue(loadout.equip(.mines, in: .back))
        XCTAssertEqual(loadout[.back]?.weapon, .mines)
    }

    func testEvolutionAvailabilityUsesModeLevelAndCatalystRules() {
        var campaign = RobotLoadout()
        XCTAssertTrue(campaign.equip(.cryo, level: 11))
        XCTAssertTrue(campaign.setVariant("frost-latch", for: .cryo))
        XCTAssertTrue(campaign.eligibleEvolutions(of: .cryo, catalystRanks: [.back: 5]).isEmpty)
        XCTAssertTrue(campaign.rankUp(.cryo))
        XCTAssertFalse(campaign.rankUp(.cryo))
        XCTAssertTrue(campaign.eligibleEvolutions(of: .cryo, catalystRanks: [.back: 2]).isEmpty)
        XCTAssertEqual(campaign.eligibleEvolutions(of: .cryo, catalystRanks: [.back: 3]), [.zero, .cryofork])
        XCTAssertTrue(campaign.evolve(.cryo, into: .cryofork, catalystRanks: [.back: 3]))
        XCTAssertFalse(campaign.evolve(.cryo, into: .zero, catalystRanks: [.arms: 5]))
        XCTAssertEqual(campaign[.cryo]?.variant, "frost-latch")

        var operation = RobotLoadout()
        XCTAssertTrue(operation.equip(.cryo, level: 7))
        XCTAssertTrue(operation.rankUp(.cryo, campaign: false))
        XCTAssertFalse(operation.rankUp(.cryo, campaign: false))
        XCTAssertTrue(operation.eligibleEvolutions(of: .cryo, catalystRanks: [.back: 5], campaign: false).isEmpty)
        XCTAssertEqual(operation.eligibleEvolutions(of: .cryo, catalystRanks: [.arms: 3], campaign: false), [.zero])
        XCTAssertFalse(operation.evolve(.cryo, into: .cryofork, catalystRanks: [.arms: 5], campaign: false))
        XCTAssertTrue(operation.evolve(.cryo, into: .zero, catalystRanks: [.arms: 3], campaign: false))

        var imported = RobotLoadout()
        XCTAssertTrue(imported.equip(.cryo, level: 10))
        XCTAssertTrue(imported.evolve(.cryo, into: .zero, catalystRanks: [.arms: 3], campaign: false))
        XCTAssertEqual(imported[.cryo]?.level, 8)
    }

    func testLoadoutDecodingProtectsWeaponAndMountInvariants() throws {
        let launcher = try XCTUnwrap(EquippedWeapon(weapon: .grenadeLauncher, slot: .shL, level: 12, evolution: .pinpoint, variant: "kick-ring"))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [launcher]))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(loadout)
        XCTAssertEqual(try decoder.decode(RobotLoadout.self, from: data), loadout)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("grenadeLauncher"))

        let duplicateFamily = #"{"weapons":[{"weapon":"cryo","slot":"armL","level":1},{"weapon":"cryo","slot":"armR","level":2}]}"#
        let duplicateMount = #"{"weapons":[{"weapon":"cryo","slot":"armL","level":1},{"weapon":"blaster","slot":"armL","level":2}]}"#
        let badMount = #"{"weapons":[{"weapon":"cryo","slot":"back","level":1}]}"#
        let badEvolution = #"{"weapons":[{"weapon":"cryo","slot":"armL","level":12,"evolution":"twinchamber"}]}"#
        let pair = try decoder.decode(RobotLoadout.self, from: Data(duplicateFamily.utf8))
        XCTAssertEqual(pair[.armL]?.level, 1)
        XCTAssertEqual(pair[.armR]?.level, 2)
        for invalid in [duplicateMount, badMount, badEvolution] {
            XCTAssertThrowsError(try decoder.decode(RobotLoadout.self, from: Data(invalid.utf8)))
        }
    }
}
