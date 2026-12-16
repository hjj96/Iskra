import XCTest
@testable import IskraCore

final class ArmoryBattleTests: XCTestCase {
    func testNativeLevelOffersCompatibleWeaponsAndSupportsPermanentChoiceActions() throws {
        let battle = Battle(seed: 91, configuration: idleConfiguration, armoryEnabled: true,
                            permanentUpgrades: PermanentBonuses(upgrades: [.hp: 2, .od: 1, .reroll: 1, .banish: 1]))
        XCTAssertEqual(battle.snapshot.loadout?.weapons.map(\.weapon), [.blaster])
        XCTAssertEqual(battle.snapshot.hud.maxHealth, 120)
        XCTAssertEqual(battle.snapshot.hud.overdriveProgress, 0.25)

        battle.drop(.experience, at: .zero, value: 10)
        advance(battle, seconds: 0.1)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertTrue(battle.snapshot.upgradeChoices.isEmpty)

        let original = Set(battle.snapshot.armoryChoices.map(\.id))
        XCTAssertTrue(battle.rerollArmoryChoices())
        XCTAssertNotEqual(original, Set(battle.snapshot.armoryChoices.map(\.id)))
        XCTAssertEqual(battle.snapshot.rerollsRemaining, 0)
        let rejected = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.slot != nil })
        XCTAssertTrue(battle.banish(rejected))
        XCTAssertFalse(battle.snapshot.armoryChoices.contains(rejected))
        XCTAssertEqual(battle.snapshot.banishesRemaining, 0)

        let install = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.slot != nil })
        let weapon = try XCTUnwrap(install.weapon)
        let slot = try XCTUnwrap(install.slot)
        battle.choose(install)
        XCTAssertEqual(battle.snapshot.loadout?[slot]?.weapon, weapon)
        XCTAssertTrue(weapon.canMount(in: slot))
        XCTAssertEqual(battle.snapshot.loadout?.weapons.count, 2)
        XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)
        battle.choose(install)
        XCTAssertEqual(battle.snapshot.loadout?.weapons.count, 2)
    }

    func testGoldTrophyBanksUntilMatchingModuleAndConsumesExactlyOnce() throws {
        var starting = RobotLoadout()
        XCTAssertTrue(starting.equip(.blaster, level: 12))
        let battle = Battle(seed: 72, configuration: idleConfiguration, startingLoadout: starting)
        battle.drop(.trophy, at: .zero, value: 1)
        advance(battle, seconds: 0.1)
        XCTAssertEqual(battle.snapshot.goldTrophies, 1)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)

        var build = try XCTUnwrap(battle.snapshot.chassis)
        build.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 3, branch: .a)))
        battle.applyChassis(build)
        advance(battle, seconds: 0.1)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        build.fit(try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a)))
        battle.applyChassis(build)
        advance(battle, seconds: 0.1)
        XCTAssertEqual(battle.snapshot.phase, .choosingUpgrade)
        XCTAssertEqual(battle.snapshot.armoryChoices.map(\.isEvolution), [true, true])
        let branch = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .evolve(.blaster, .needleline) })
        battle.choose(branch)
        XCTAssertEqual(battle.snapshot.loadout?[.blaster]?.evolution, .needleline)
        XCTAssertEqual(battle.snapshot.goldTrophies, 0)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)
    }

    func testChassisBranchCanBePreviewedAndCancelledBeforeSpendingTheLevel() throws {
        var weapons = RobotLoadout()
        XCTAssertTrue(weapons.equip(.blaster, level: 8))
        let arms = try XCTUnwrap(ChassisModule(part: .arms, rank: 2))
        let finished = try ChassisPart.allCases.filter { $0 != .arms }.map { part in
            try XCTUnwrap(ChassisModule(part: part, rank: ChassisBuild.maxRank, branch: .a))
        }
        let chassis = try XCTUnwrap(ChassisBuild(modules: [arms] + finished))
        let battle = Battle(seed: 72, configuration: idleConfiguration, startingLoadout: weapons, startingChassis: chassis)
        battle.drop(.experience, at: .zero, value: 10)
        advance(battle, seconds: 0.1)

        let offers = battle.snapshot.armoryChoices
        let module = try XCTUnwrap(offers.first { $0.kind == .module(.arms) })
        battle.choose(module)
        XCTAssertEqual(battle.snapshot.choosingChassisPart, .arms)
        XCTAssertEqual(battle.snapshot.chassis, chassis)
        XCTAssertFalse(battle.rerollArmoryChoices())

        battle.cancelChassisBranchChoice()
        XCTAssertNil(battle.snapshot.choosingChassisPart)
        XCTAssertEqual(battle.snapshot.armoryChoices, offers)
        battle.choose(module)
        let miniguns = try XCTUnwrap(battle.snapshot.armoryChoices.first { $0.kind == .branch(.arms, .c) })
        battle.choose(miniguns)
        XCTAssertEqual(battle.snapshot.chassis?[.arms].branch, .c)
        XCTAssertEqual(battle.snapshot.chassis?[.arms].rank, 3)
        XCTAssertEqual(battle.snapshot.phase, .playing)
        XCTAssertTrue(battle.snapshot.armoryChoices.isEmpty)
    }

    func testEveryBaseFamilyDamagesOrInterceptsWithMountMetadata() throws {
        for weapon in WeaponID.allCases {
            try exercise(weapon: weapon)
        }
    }

    func testEveryEvolutionProducesCombatFromFittedMount() throws {
        for path in EvolutionID.allCases {
            try exercise(weapon: path.definition.weapon, evolution: path)
        }
    }

    func testClusterWarningsFlyFromParentAndDetonateAtTheirTimedTargets() throws {
        let slot = try XCTUnwrap(WeaponID.mines.preferredSlots.first)
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .mines, slot: slot, level: 12, evolution: .cluster))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let battle = Battle(seed: 42, configuration: idleConfiguration, startingLoadout: loadout, sandbox: true)
        let origin = BattlePoint(x: 300, y: -32)
        let blastRadius = 60.0
        let damage = 34.0
        let count = 5
        battle.armory.weapons[mount.slot] = MountedWeaponRuntime(cooldown: 30)
        battle.units = [origin, origin + BattlePoint(x: 77, y: 0)].enumerated().map { index, point in
            Unit(id: 1_000 + index, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 10,
                 damage: 0, position: point, health: 100, shotCooldown: 60)
        }
        battle.addField(WeaponField(id: 900, mount: mount, behavior: .mine, center: origin, duration: 3,
                                    radius: blastRadius, damage: damage, trigger: 12, submunitions: count))
        battle.runArmory(0.01, walked: 0, walkingDirection: .zero)

        let flights = battle.snapshot.weaponEffects.filter { $0.evolution == .cluster && $0.kind == .warning }
        XCTAssertEqual(flights.count, count)
        for (index, flight) in flights.enumerated() {
            let direction = BattlePoint(angle: Double(index) * 2 * .pi / Double(count))
            XCTAssertEqual(flight.position, origin.vector)
            XCTAssertEqual(flight.target, (origin + direction * (blastRadius * 0.83)).vector)
            XCTAssertEqual(flight.radius, blastRadius * 0.50)
            XCTAssertEqual(flight.duration, 0.28 + Double(index) * 0.04, accuracy: 1e-8)
            let landing = try XCTUnwrap(battle.armory.fields.first { $0.id == flight.id })
            XCTAssertEqual(landing.center.vector, flight.target)
            XCTAssertEqual(landing.damage, damage * 0.48, accuracy: 1e-8)
        }

        let first = try XCTUnwrap(flights.first)
        battle.runArmory(0.27, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(battle.units[1].health, 100)
        XCTAssertTrue(battle.snapshot.weaponEffects.contains { $0.id == first.id })
        battle.runArmory(0.02, walked: 0, walkingDirection: .zero)
        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertFalse(battle.snapshot.weaponEffects.contains { $0.id == first.id })
        XCTAssertTrue(battle.snapshot.weaponEffects.contains { $0.kind == .blast && $0.position == first.target })
        XCTAssertEqual(battle.snapshot.weaponEffects.filter { $0.kind == .warning }.count, count - 1)
    }

    func testRepairSwarmShowsOneMountedLinkPerEffectiveTransferAndOnePulse() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .nanites, slot: .chest, level: 12, evolution: .repairSwarm))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let sites = [BattlePoint(x: 28, y: 0), BattlePoint(x: 0, y: 39),
                     BattlePoint(x: -48, y: 0), BattlePoint(x: 0, y: -59)]
        let cases: [(missing: Double, links: Int)] = [(10, 3), (0.5, 1), (0, 0)]
        for scenario in cases {
            let battle = Battle(seed: 42, configuration: idleConfiguration, startingLoadout: loadout, sandbox: true)
            battle.health = battle.maxHealth - scenario.missing
            battle.units = sites.enumerated().map { index, point in
                Unit(id: 1_000 + index, kind: .brute, boss: nil, maxHealth: 100, speed: 0, radius: 10,
                     damage: 0, position: point, health: 100, shotCooldown: 60)
            }
            let before = battle.health
            let origin = battle.muzzle(for: mount, direction: battle.facing).vector
            battle.runArmory(1.0 / 60, walked: 0, walkingDirection: .zero)

            let effects = battle.snapshot.weaponEffects.filter { $0.evolution == .repairSwarm }
            let links = effects.filter { $0.kind == .beam }
            let pulses = effects.filter { $0.kind == .impact }
            XCTAssertEqual(links.map(\.target), sites.prefix(scenario.links).map(\.vector))
            XCTAssertTrue(links.allSatisfy {
                $0.slot == mount.slot && $0.usesMountedOrigin && $0.position == origin
                    && $0.targetAltitude > 0 && $0.duration == 0.13
            })
            XCTAssertEqual(pulses.count, scenario.links > 0 ? 1 : 0)
            XCTAssertTrue(pulses.allSatisfy { $0.usesMountedOrigin && $0.position == origin && $0.duration == 0.19 })
            XCTAssertEqual(battle.health - before, min(scenario.missing, mount.stats.number("repair") * 3), accuracy: 1e-8)
            XCTAssertTrue(battle.units.allSatisfy { $0.health < 100 })
        }
    }

    private var idleConfiguration: BattleConfiguration {
        BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)
    }

    private func advance(_ battle: Battle, seconds: Double, movement: Vector2 = .init()) {
        for _ in 0 ..< Int((seconds * 60).rounded()) {
            battle.step(seconds: 1.0 / 60, movement: movement)
        }
    }

    private func exercise(weapon: WeaponID, evolution: EvolutionID? = nil) throws {
        let slot = try XCTUnwrap(weapon.preferredSlots.first)
        let fitted = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: evolution == nil ? 1 : 12, evolution: evolution))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [fitted]))
        let battle = Battle(seed: 42, configuration: idleConfiguration, startingLoadout: loadout, sandbox: true)
        let name = evolution?.rawValue ?? weapon.rawValue
        let targetHealth = 10_000.0
        let sites = [
            BattlePoint(x: 0, y: -38),
            BattlePoint(x: 14, y: 29),
            BattlePoint(x: 67, y: 0),
            BattlePoint(x: 105, y: 12),
            BattlePoint(x: 185, y: -18),
        ]
        for (index, point) in sites.enumerated() {
            battle.units.append(Unit(id: 1_000 + index, kind: .brute, boss: nil, maxHealth: targetHealth, speed: 0,
                                     radius: 13, damage: 0, position: point, health: targetHealth, shotCooldown: 60))
        }
        if weapon == .deflector {
            battle.addShot(side: .hostile, from: BattlePoint(x: 0, y: -120), direction: BattlePoint(x: 0, y: 1),
                           speed: 200, damage: 80, life: 3, radius: 4, guardable: true)
        }
        var shown = false
        var disrupted = false
        for frame in 0 ..< 330 {
            let movement = evolution == .trailmine && frame < 60 ? Vector2(x: 1) : .init()
            battle.step(seconds: 1.0 / 60, movement: movement)
            let snapshot = battle.snapshot
            shown = shown || snapshot.weaponEffects.contains { $0.weapon == weapon && $0.slot == slot }
                || snapshot.projectiles.contains { $0.weapon == weapon && $0.slot == slot && $0.evolution == evolution }
            disrupted = disrupted || snapshot.enemies.contains { $0.health > 0 && $0.health < targetHealth }
                || snapshot.weaponEffects.contains { $0.kind == .shield }
        }
        XCTAssertEqual(battle.snapshot.phase, .playing, name)
        XCTAssertEqual(battle.snapshot.loadout, loadout, name)
        XCTAssertTrue(shown, name)
        XCTAssertTrue(disrupted, name)
    }
}
