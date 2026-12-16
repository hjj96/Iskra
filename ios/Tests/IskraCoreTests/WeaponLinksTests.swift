import Foundation
import XCTest
@testable import IskraCore

final class WeaponLinksTests: XCTestCase {
    func testRadarGuidesMissilesTowardSeparatedTargets() throws {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.missiles, level: 2))
        let radar = try XCTUnwrap(ChassisModule(part: .head, rank: 4, branch: .b))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [radar]))
        XCTAssertTrue(WeaponTechnique.radarGuidance.isAvailable(in: loadout, chassis: chassis))
        let earlyRadar = try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .b))
        let earlyChassis = try XCTUnwrap(ChassisBuild(modules: [earlyRadar]))
        XCTAssertFalse(WeaponTechnique.radarGuidance.isAvailable(in: loadout, chassis: earlyChassis))
        let configuration = BattleConfiguration(hybridTechniques: true)
        let battle = Battle(seed: 55, configuration: configuration,
                            startingLoadout: loadout, sandbox: true, startingChassis: chassis)
        let above = BattlePoint(x: 0, y: 120)
        let below = BattlePoint(x: 0, y: -140)
        var topTarget = enemy(603, x: 0)
        var bottomTarget = enemy(604, x: 0)
        topTarget.position = above
        bottomTarget.position = below
        let targets = [enemy(601, x: 100), enemy(602, x: 112), topTarget, bottomTarget]
        battle.units = targets
        battle.runArmory(0.08, walked: 0, walkingDirection: .zero)
        battle.runArmory(0.08, walked: 0, walkingDirection: .zero)
        let marks = battle.snapshot.weaponEffects.filter { $0.kind == .guidance }
        XCTAssertEqual(marks.map(\.position), [targets[0].position.vector, above.vector, below.vector])
        let rockets = battle.snapshot.projectiles.filter { $0.weapon == .missiles }
        XCTAssertEqual(rockets.count, 2)
        XCTAssertEqual(try XCTUnwrap(rockets.first).heading, -0.108, accuracy: 1e-8)
        XCTAssertGreaterThan(try XCTUnwrap(rockets.last).heading, 1)
        XCTAssertEqual(battle.snapshot.weaponLinkPulses.compactMap(\.technique), [.radarGuidance])

        var olderSetup = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any])
        olderSetup.removeValue(forKey: "hybridTechniques")
        let legacy = try JSONDecoder().decode(BattleConfiguration.self, from: JSONSerialization.data(withJSONObject: olderSetup))
        let restored = Battle(seed: 55, configuration: legacy, startingLoadout: loadout, sandbox: true, startingChassis: chassis)
        XCTAssertFalse(restored.enablesHybridTechniques)
        restored.units = targets
        restored.runArmory(0.08, walked: 0, walkingDirection: .zero)
        XCTAssertFalse(restored.snapshot.weaponEffects.contains { $0.kind == .guidance })
        XCTAssertEqual(try XCTUnwrap(restored.snapshot.projectiles.first { $0.weapon == .missiles }).heading, -0.24, accuracy: 1e-8)
    }

    func testEverySourcePairRequiresBothWeaponsAndUsesTheWeakerCappedRank() {
        XCTAssertEqual(WeaponLink.allCases.count, 6)
        for link in WeaponLink.allCases {
            var loadout = RobotLoadout()
            XCTAssertTrue(loadout.equip(link.weapons[0], level: 11))
            XCTAssertEqual(loadout.activeWeaponLinks, [])
            XCTAssertTrue(WeaponLink.hasEquippedPartner(for: link.weapons[1], in: loadout))
            XCTAssertTrue(loadout.equip(link.weapons[1], level: 3))
            XCTAssertEqual(loadout.activeWeaponLinks, [link])
            XCTAssertEqual(link.strength(in: loadout), 0.75, accuracy: 1e-8)
            for _ in 0..<6 { XCTAssertTrue(loadout.rankUp(link.weapons[1])) }
            XCTAssertEqual(link.strength(in: loadout), 1, accuracy: 1e-8)
        }
    }

    func testBlasterFiresAdditionalRealBoltsAndAnnouncesSupportOnce() {
        let battle = fixture(.support, secondLevel: 11)
        battle.units = [enemy(601, x: 180)]
        battle.runArmory(1.0 / 60, walked: 0, walkingDirection: .zero)
        let shots = battle.snapshot.projectiles.filter { $0.weaponLink == .support }
        XCTAssertEqual(shots.count, 4)
        XCTAssertTrue(shots.allSatisfy { $0.weapon == .drones && $0.style == .bolt && $0.radius == 3 })
        XCTAssertTrue(battle.snapshot.projectiles.contains { $0.weapon == .blaster && $0.style == .bolt })
        XCTAssertEqual(battle.snapshot.weaponLinkPulses.map(\.link), [.support])
        battle.runArmory(1.0 / 60, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(battle.snapshot.weaponLinkPulses.count, 1)
    }

    func testFocusPrefersTheWellAndExpandsRocketBlastButExcludesAirLock() throws {
        let battle = fixture(.focus)
        let gravity = try XCTUnwrap(battle.armoryLoadout?[.gravity])
        let missiles = try XCTUnwrap(battle.armoryLoadout?[.missiles])
        let center = BattlePoint(x: 150, y: 0)
        battle.units = [enemy(601, x: 150), enemy(602, x: 183), enemy(603, x: 50)]
        battle.addField(WeaponField(id: 190, mount: gravity, behavior: .gravity, center: center,
                                    duration: 2, radius: 25, damage: 0))
        XCTAssertEqual(battle.focusedRocketTarget(from: .zero, within: 600, groundOnly: false), 0)
        var flight = WeaponFlight(mount: missiles, style: .rocket, splash: 20, splashDamage: 20)
        XCTAssertEqual(battle.focusedRocketStrength(at: center, flight: flight), 0.65, accuracy: 1e-8)
        flight.interceptorAirLock = true
        XCTAssertEqual(battle.focusedRocketStrength(at: center, flight: flight), 0)
        flight.interceptorAirLock = false
        var rocket = Shot(id: 901, side: .player, velocity: BattlePoint(x: 100, y: 0), radius: 5,
                          damage: 20, position: center, remaining: 1, hitsLeft: 0, struck: [601], armory: flight)
        _ = battle.resolveWeaponImpact(&rocket, at: center, enemy: 0)
        XCTAssertLessThanOrEqual(battle.units[0].health, 67 + 1e-8)
        XCTAssertLessThanOrEqual(battle.units[1].health, 67 + 1e-8)
        XCTAssertEqual(battle.units[2].health, 100)
        let blast = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.link == .focus && $0.kind == .blast })
        XCTAssertEqual(blast.radius, 28, accuracy: 1e-8)
    }

    func testIcebreakerSelectsFrozenTargetAddsSeparateDamageAndChillsNeighbors() throws {
        let battle = fixture(.icebreak)
        let rail = try XCTUnwrap(battle.armoryLoadout?[.rail])
        battle.units = [enemy(601, x: 70), enemy(602, x: 180), enemy(603, x: 216)]
        battle.units[1].freezeUntil = 2
        battle.noteWeaponChill(at: 0)
        XCTAssertEqual(battle.preferredIcebreakerTarget(in: [0, 1, 2]), 1)
        var state = MountedWeaponRuntime()
        battle.fireHeavy(rail, battle.combatStats(for: rail), &state)
        XCTAssertEqual(state.targetID, 602)
        battle.hitWithIcebreaker(rail, damage: 20, at: 1, strength: 0.65)
        XCTAssertLessThanOrEqual(battle.units[1].health, 41 + 1e-8)
        XCTAssertEqual(battle.units[2].health, 94.8, accuracy: 1e-8)
        XCTAssertEqual(battle.units[2].frost, 30)
        XCTAssertEqual(battle.units[0].health, 100)
        XCTAssertTrue(battle.snapshot.weaponEffects.contains { $0.link == .icebreak && $0.kind == .blast })
    }

    func testCryoZeroVulnerabilityDoesNotMultiplyIcebreakersAddedDamage() {
        let battle = fixture(.icebreak)
        battle.units = [enemy(601, x: 90)]
        battle.units[0].freezeUntil = 2
        battle.units[0].brittle = true
        battle.applyWeaponDamage(20, to: 0, critical: false, source: .weapon(.rail))
        XCTAssertEqual(battle.units[0].health, 70, accuracy: 1e-8)
        battle.applyWeaponDamage(39, to: 0, critical: false, source: .link(.icebreak))
        XCTAssertEqual(battle.units[0].health, 31, accuracy: 1e-8)
    }

    func testDetonatorConsumesAnUnarmedMineThroughTheExpandingWave() throws {
        let battle = fixture(.detonator)
        let mines = try XCTUnwrap(battle.armoryLoadout?[.mines])
        let shock = try XCTUnwrap(battle.armoryLoadout?[.shock])
        battle.units = [enemy(601, x: 60)]
        battle.armory.weapons[mines.slot] = MountedWeaponRuntime(cooldown: 30)
        battle.armory.weapons[shock.slot] = MountedWeaponRuntime(cooldown: 30)
        battle.addField(WeaponField(id: 192, mount: mines, behavior: .mine, center: BattlePoint(x: 28, y: 0),
                                    duration: 3, radius: 20, damage: 20, delay: 2, trigger: 3))
        battle.addField(WeaponField(id: 193, mount: shock, behavior: .shock, center: .zero,
                                    duration: 0.5, radius: 80, damage: 0))
        battle.runArmory(0.1, walked: 0, walkingDirection: .zero)
        XCTAssertFalse(battle.armory.fields.contains { $0.id == 192 })
        XCTAssertLessThanOrEqual(battle.units[0].health, 73.5 + 1e-8)
        let flash = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.link == .detonator && $0.kind == .blast })
        XCTAssertEqual(flash.radius, 26.5, accuracy: 1e-8)
        battle.runArmory(0.1, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(battle.snapshot.weaponEffects.filter { $0.link == .detonator && $0.kind == .blast }.count, 1)
    }

    func testMagnetLandingCreatesBurningMeteorAndCapsPools() throws {
        let battle = fixture(.meteor)
        let magnet = try XCTUnwrap(battle.armoryLoadout?[.magnet])
        battle.units = [enemy(601, x: 0), enemy(602, x: 36)]
        let flight = WeaponFlight(mount: magnet, style: .thrown, throwID: 601)
        let shot = Shot(id: 902, side: .player, velocity: .zero, radius: 8, damage: 30,
                        position: .zero, remaining: 0, hitsLeft: 0, armory: flight)
        battle.finishWeaponFlight(shot)
        XCTAssertEqual(battle.units[0].health, 100)
        XCTAssertLessThanOrEqual(battle.units[1].health, 76.6 + 1e-8)
        XCTAssertNotNil(battle.units[1].burn)
        let pool = try XCTUnwrap(battle.armory.fields.first { $0.link == .meteor })
        XCTAssertEqual(pool.radius, 32 * battle.armoryArea, accuracy: 1e-8)
        XCTAssertEqual(pool.duration, 1.4)
        for _ in 0..<12 { battle.landMeteor(at: BattlePoint(x: 600, y: 0), excluding: 601, flight: flight, damage: 30) }
        XCTAssertEqual(battle.armory.fields.filter { $0.link == .meteor }.count, 8)
    }

    func testSawContactAddsCorrosionDamageAndCapsNaniteClouds() throws {
        let battle = fixture(.rustsaw)
        let saw = try XCTUnwrap(battle.armoryLoadout?[.saw])
        battle.units = [enemy(601, x: 100)]
        battle.units[0].corrosionUntil = 2
        let contact = battle.units[0].position
        var shot = Shot(id: 902, side: .player, velocity: BattlePoint(x: 100, y: 0), radius: 8, damage: 10,
                        position: contact, remaining: 1, hitsLeft: 0, armory: WeaponFlight(mount: saw, style: .disc))
        _ = battle.resolveWeaponImpact(&shot, at: contact, enemy: 0)
        XCTAssertLessThanOrEqual(battle.units[0].health, 86.1 + 1e-8)
        battle.rustSawHit(at: 0, mount: saw, damage: 0)
        XCTAssertEqual(battle.armory.fields.filter { $0.link == .rustsaw }.count, 1)
        for id in 602...615 {
            battle.units.append(enemy(id, x: Double(id)))
            battle.rustSawHit(at: battle.units.count - 1, mount: saw, damage: 0)
        }
        XCTAssertEqual(battle.armory.fields.filter { $0.link == .rustsaw }.count, 10)
    }

    func testTechniqueBonusesRequireTheirCombatConditions() throws {
        let battle = Battle(seed: 55)
        let grenade = try XCTUnwrap(EquippedWeapon(weapon: .grenadeLauncher, slot: .shR))
        battle.units = [enemy(601, x: 24), enemy(602, x: 28), enemy(603, x: 110)]
        battle.chassisCombat.exposure[601] = 1.15
        battle.explodeWeapon(grenade, at: .zero, radius: 30, damage: 20, groundOnly: true)
        XCTAssertEqual(battle.units[0].health, 75, accuracy: 1e-8)
        XCTAssertEqual(battle.units[1].health, 80, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.weaponLinkPulses.compactMap(\.technique), [.grenadeInterrupt])
        battle.addChassisField(ChassisCombatField(id: 401, mechanic: .slowField, behavior: .slow,
                                                  center: .zero, radius: 50, duration: 3))
        XCTAssertEqual(battle.techniqueMultiplier(.returnCut, for: battle.units[0]), 1.35)
        XCTAssertEqual(battle.techniqueMultiplier(.returnCut, for: battle.units[2]), 1)
    }

    private func fixture(_ link: WeaponLink, secondLevel: Int = 1) -> Battle {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(link.weapons[0]))
        XCTAssertTrue(loadout.equip(link.weapons[1], level: secondLevel))
        return Battle(seed: 55, startingLoadout: loadout, sandbox: true)
    }

    private func enemy(_ id: Int, x: Double) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 10, damage: 2,
                       position: BattlePoint(x: x, y: 0), health: 100, shotCooldown: 30)
    }
}
