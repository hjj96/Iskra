import Foundation
import XCTest
@testable import IskraCore

final class PairedMountTests: XCTestCase {
    private func battle(_ rig: RobotLoadout) -> Battle {
        let battle = Battle(seed: 249, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                            startingLoadout: rig, sandbox: true)
        battle.units = (0..<4).map { index in
            Unit(id: 1_000 + index, kind: .brute, boss: nil, maxHealth: 200_000, speed: 0, radius: 11,
                 damage: 0, position: BattlePoint(x: 91, y: Double(index - 2) * 24), health: 200_000, shotCooldown: 60)
        }
        return battle
    }

    func testPairedCuttersFollowTorsoEveryFrameEvenWhileRetreatingAndTurning() throws {
        for slots: [MountSlot] in [[.armL, .armR], [.armL, .armR, .shL, .shR]] {
            let rig = try XCTUnwrap(RobotLoadout(weapons: slots.map { slot in
                try XCTUnwrap(EquippedWeapon(weapon: .flamer, slot: slot, level: 8, evolution: .forgejet))
            }))
            let game = battle(rig)
            game.units = [game.units[2]]
            let originalHP = game.units[0].health
            var pairedFrames = 0, carried = 0
            var prior = [Int: Double]()
            for frame in 0..<76 {
                if frame == 36 { game.units[0].position = BattlePoint(x: -62, y: 121) }
                game.step(seconds: 1.0 / 60, movement: Vector2(x: -0.5, y: 0))
                let state = game.snapshot
                let beams = state.weaponEffects.filter { $0.evolution == .forgejet && $0.kind == .beam }
                if Set(beams.map(\.slot)) == Set(slots) { pairedFrames += 1 }
                for jet in beams {
                    let torso = state.playerOrientation.torsoHeading
                    let side = jet.slot == .shL ? 1.0 : jet.slot == .shR ? -1.0 : 0
                    let expected = torso + side * 0.145
                    let ray = BattlePoint(x: jet.target.x - jet.position.x, y: jet.target.y - jet.position.y)
                    XCTAssertEqual(cos(jet.heading - expected), 1, accuracy: 1e-8)
                    XCTAssertEqual(cos(ray.direction - expected), 1, accuracy: 1e-8)
                    XCTAssertEqual(ray.length, 247, accuracy: 0.01)
                    let origin = game.muzzle(for: try XCTUnwrap(rig[jet.slot]), direction: BattlePoint(angle: expected))
                    XCTAssertEqual(jet.position.x, origin.x, accuracy: 0.001)
                    XCTAssertEqual(jet.position.y, origin.y, accuracy: 0.001)
                    if let angle = prior[jet.id], abs(angle - jet.heading) > 0.012 { carried += 1 }
                    prior[jet.id] = jet.heading
                }
                if frame == 31 {
                    XCTAssertTrue(state.playerOrientation.isBackpedaling)
                    XCTAssertLessThan(game.units[0].health, originalHP)
                }
            }
            XCTAssertGreaterThan(pairedFrames, 30)
            XCTAssertGreaterThan(carried, 10)
        }
    }

    func testShoulderShotsLeaveTheRackAndMeetTheHitWithoutChangingCollisionSpace() throws {
        for trial in [WorkshopAbilityTrial.fireworks, .twinVolt, .cyclone, .prism] {
            let game = Battle(seed: 82, startingAbilityTrial: trial)
            var seen = Set<MountSlot>()
            for _ in 0..<76 {
                game.step(seconds: 1.0 / 60, movement: .zero)
                for shot in game.snapshot.projectiles where shot.side == .player {
                    guard shot.age <= 0.035, let slot = shot.slot, !seen.contains(slot), let aim = shot.projectedAim
                    else { continue }
                    seen.insert(slot)
                    let launch = try XCTUnwrap(shot.launchOrigin)
                    let rocket = shot.style == .rocket
                    let muzzle = CGPoint(x: 8, y: rocket ? 66 : 48)
                    let path = ShotCorrection(originDelta: muzzle, projectileOrigin: launch, duration: 0.1,
                                              holdsElevation: !rocket, aim: aim)
                    XCTAssertEqual(path.offset(at: 0), muzzle)
                    XCTAssertEqual(path.offset(at: aim.duration).x, 0, accuracy: 1e-8)
                    XCTAssertEqual(path.offset(at: aim.duration + 1).y, aim.height, accuracy: 1e-8)
                    XCTAssertEqual(path.heading(shot.heading, at: aim.duration, floor: 0.74), shot.heading, accuracy: 1e-8)
                    let last = path.heading(shot.heading, at: aim.duration - 1e-6, floor: 0.74)
                    XCTAssertEqual(cos(last - shot.heading), 1, accuracy: 1e-5)
                    if rocket {
                        XCTAssertEqual(aim.height, 0)
                        let first = path.heading(shot.heading, at: 0, floor: 0.74)
                        XCTAssertGreaterThan(sin(first), 0.75)
                        XCTAssertEqual(path.offset(at: aim.duration), .zero)
                    } else {
                        XCTAssertGreaterThan(aim.height, 0)
                        XCTAssertLessThan(path.offset(at: aim.duration / 2).y, muzzle.y)
                    }
                }
            }
            XCTAssertEqual(seen, Set(trial.blueprint.loadout.weapons.map(\.slot)), trial.rawValue)
        }
    }

    func testVoltBridgesTheCasingsAndTheNextHopStartsAtTheSameHeight() throws {
        let trial = Battle(seed: 27, startingAbilityTrial: .twinVolt)
        var arcs = [WeaponEffectState]()
        for _ in 0..<38 {
            trial.step(seconds: 1.0 / 60, movement: .zero)
            let visible = trial.snapshot.weaponEffects.filter { $0.kind == .arc && $0.evolution == .triad }
            if visible.count > arcs.count { arcs = visible }
        }
        XCTAssertGreaterThanOrEqual(arcs.count, 2)
        XCTAssertTrue(arcs.allSatisfy { $0.altitude > 0 && $0.targetAltitude > 0 })
        let first = try XCTUnwrap(arcs.first)
        let next = try XCTUnwrap(arcs.dropFirst().first { $0.position == first.target })
        XCTAssertEqual(first.targetAltitude, next.altitude, accuracy: 0.001)
    }

    func testEveryFamilyFitsAtLeastTwoSocketsAndSurvivesBothFormats() throws {
        for weapon in WeaponID.allCases {
            var rig = RobotLoadout()
            XCTAssertGreaterThanOrEqual(weapon.preferredSlots.count, 2, weapon.rawValue)
            for slot in weapon.preferredSlots {
                XCTAssertTrue(rig.equip(weapon, in: slot, level: rig.weapons.count + 1))
                XCTAssertFalse(rig.equip(weapon, in: slot))
            }
            XCTAssertNil(rig.firstAvailableSlot(for: weapon))
            XCTAssertEqual(Set(rig.weapons.map(\.id)).count, rig.weapons.count)
            XCTAssertEqual(try JSONDecoder().decode(RobotLoadout.self, from: JSONEncoder().encode(rig)), rig)
            let code = try WorkshopBlueprintExchange.code(robot: .iskra, loadout: rig, chassis: ChassisBuild())
            XCTAssertEqual(try WorkshopBlueprintExchange.decode(code).loadout, rig)
            // A stale or address-free command must not modify the other gun.
            let before = rig
            XCTAssertFalse(rig.rankUp(weapon))
            XCTAssertFalse(rig.remove(weapon))
            XCTAssertEqual(rig, before)
            let last = try XCTUnwrap(rig.weapons.last)
            XCTAssertTrue(rig.rankUp(weapon, at: last.slot, progression: .campaign))
            XCTAssertEqual(rig[last.slot]?.level, last.level + 1)
            XCTAssertEqual(rig.weapons.first, before.weapons.first)
            XCTAssertTrue(rig.remove(at: last.slot))
            XCTAssertEqual(rig.weapons, Array(before.weapons.dropLast()))
        }
    }

    func testEverySocketActuallyParticipatesForAllWeaponsAndEvolutions() throws {
        for weapon in WeaponID.allCases {
            for path in [EvolutionID?.none] + weapon.evolutions.map(Optional.some) {
                let name = path?.displayName ?? weapon.displayName
                let mounts = try weapon.preferredSlots.map { slot in
                    try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: path == nil ? 1 : 12, evolution: path))
                }
                let rig = try XCTUnwrap(RobotLoadout(weapons: mounts))
                let game = battle(rig)
                for n in 0..<12 {
                    let center = BattlePoint(angle: Double(n)*0.51) * (n.isMultiple(of: 2) ? 61 : 119)
                    game.units.append(Unit(id: 1_020 + n, kind: .skitter, boss: nil, maxHealth: 200_000,
                                           speed: 0, radius: 8, damage: 0, position: center,
                                           health: 200_000, shotCooldown: 60))
                }
                if weapon == .deflector {
                    for _ in mounts {
                        game.addShot(side: .hostile, from: game.facing * 120, direction: game.facing * -1,
                                     speed: 200, damage: 10, life: 3, radius: 4, guardable: true)
                    }
                }
                var participated = Set<MountSlot>()
                let allSlots = Set(weapon.preferredSlots)
                for tick in 0..<230 {
                    let move = path == .trailmine && tick < 90 ? Vector2(x: 1, y: 0) : .zero
                    game.step(seconds: 1.0 / 60, movement: move)
                    let frame = game.snapshot
                    for event in frame.weaponEffects where event.weapon == weapon && event.evolution == path {
                        participated.insert(event.slot)
                    }
                    for shot in frame.projectiles where shot.weapon == weapon && shot.evolution == path {
                        if let slot = shot.slot { participated.insert(slot) }
                    }
                    if weapon == .nanites { participated.formUnion(frame.naniteSwarms.map(\.slot)) }
                    if participated == allSlots { break }
                }
                XCTAssertEqual(participated, allSlots, name)
                XCTAssertEqual(Set(game.armory.weapons.keys), allSlots, name)
                XCTAssertEqual(game.snapshot.loadout, rig, name)
            }
        }
    }

    func testPairedMineCassettesHaveIndependentCapacityAndSeparateDropLanes() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.mines, in: .back))
        XCTAssertTrue(rig.equip(.mines, in: .chest))
        let game = battle(rig)
        game.units = []
        game.runArmory(0.12, walked: 0, walkingDirection: .zero)
        let first = game.armory.fields.filter { $0.behavior == .mine }
        XCTAssertEqual(first.count, 2)
        if let one = first.first, let two = first.last {
            XCTAssertGreaterThan((one.center - two.center).length, 18)
        }
        for _ in 0..<8 { game.runArmory(1.61, walked: 0, walkingDirection: .zero) }
        for mount in rig.weapons {
            let atSlot = game.armory.fields.filter { $0.behavior == .mine && $0.mount.slot == mount.slot }
            XCTAssertEqual(atSlot.count, Int(mount.stats.number("max")))
        }
    }

    func testTwoGravityEmittersPreferDifferentPacksButConvergeOnOneTarget() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.gravity, in: .back))
        XCTAssertTrue(rig.equip(.gravity, in: .chest))
        for separate in [false, true] {
            let game = battle(rig)
            game.units = Array(game.units.prefix(separate ? 2 : 1))
            game.units[0].position = BattlePoint(x: 97, y: 32)
            if separate { game.units[1].position = BattlePoint(x: 103, y: -76) }
            game.runArmory(0.12, walked: 0, walkingDirection: .zero)
            let fields = game.armory.fields.filter { $0.behavior == .gravity }
            XCTAssertEqual(Set(fields.map { $0.mount.slot }), [.back, .chest])
            if let one = fields.first, let two = fields.last {
                XCTAssertEqual(one.center == two.center, !separate)
            }
        }
    }

    func testTwinStreamsHaveIndependentClockOriginDamageAndPose() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.flamer, in: .armL))
        XCTAssertTrue(rig.equip(.flamer, in: .armR))
        let twins = battle(rig)
        XCTAssertTrue(rig.remove(at: .armR))
        let single = battle(rig)
        for _ in 0..<18 {
            twins.step(seconds: 1.0 / 60, movement: .zero)
            single.step(seconds: 1.0 / 60, movement: .zero)
        }
        let emissions = twins.snapshot.weaponEffects.filter { $0.flameEmission != nil }
        XCTAssertEqual(Set(emissions.map(\.slot)), [.armR, .armL])
        let left = try XCTUnwrap(emissions.first { $0.slot == .armL })
        let right = try XCTUnwrap(emissions.first { $0.slot == .armR })
        XCTAssertNotEqual(left.position, right.position)
        XCTAssertNotEqual(left.time, right.time)
        XCTAssertEqual(Set(twins.snapshot.weaponCycles.map(\.id)), [.armL, .armR])
        XCTAssertLessThan(twins.units.map(\.health).reduce(0,+), single.units.map(\.health).reduce(0,+))
    }

    func testIndependentEvolutionPreviewAndInstallOnSecondWrist() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.blaster, in: .armL, level: 2))
        XCTAssertTrue(rig.equip(.blaster, in: .armR, level: 12))
        XCTAssertTrue(rig.setVariant("far-lens", for: .blaster, at: .armR))
        XCTAssertNil(rig[.armL]?.variant)
        let before = rig
        let catalyst = try XCTUnwrap(WeaponID.blaster.catalysts(campaign: true).first)
        let ranks = [catalyst: Armory.catalystRank]
        XCTAssertTrue(rig.eligibleEvolutions(of: .blaster, at: .armL, catalystRanks: ranks, progression: .campaign).isEmpty)
        let choice = ArmoryChoice(kind: .evolve(.blaster, .needleline), level: 12, addressedSlot: .armR)
        let preview = ArmoryChoicePreview(choice: choice, loadout: rig, chassis: nil)
        XCTAssertTrue(rig.evolve(.blaster, at: .armR, into: .needleline, catalystRanks: ranks, progression: .campaign))
        XCTAssertEqual(preview.weapon, rig[.armR])
        XCTAssertEqual(rig[.armL], before[.armL])
        let stage = try XCTUnwrap(WeaponFitting(before: before, after: rig, weapon: .blaster, slot: .armR, quiet: false))
        XCTAssertEqual(stage.mount, rig[.armR])
        XCTAssertTrue(stage.replacesPayload)
        XCTAssertTrue(rig.move(from: .armR, to: .armL))
        XCTAssertEqual(rig[.armL]?.evolution, .needleline)
        XCTAssertEqual(rig[.armR]?.level, 2)
    }

    func testAdditionalMountUsesOneOrdinaryLevelAndStartsUnmodified() throws {
        var original = RobotLoadout()
        XCTAssertTrue(original.equip(.flamer, in: .armL, level: 7))
        let match = Battle(seed: 11, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000), startingLoadout: original)
        XCTAssertTrue(match.additionalMountChoices.isEmpty)
        match.drop(.experience, at: .zero, value: 10)
        for _ in 0..<6 { match.step(seconds: 1.0 / 60, movement: .zero) }
        let choice = try XCTUnwrap(match.additionalMountChoices.first { $0.slot == .armR })
        XCTAssertTrue(choice.isCopy)
        let preview = ArmoryChoicePreview(choice: choice, loadout: original, chassis: nil)
        XCTAssertNil(preview.previousWeapon)
        let offered = match.snapshot.armoryChoices
        match.choose(.init(kind: .equip(.flamer, .armR), level: 7, addressedSlot: .armR))
        XCTAssertEqual(match.snapshot.armoryChoices, offered)
        match.choose(choice)
        let updated = try XCTUnwrap(match.snapshot.loadout)
        XCTAssertEqual(updated[.armR], preview.weapon)
        XCTAssertEqual(updated[.armL], original[.armL])
        XCTAssertEqual(updated[.armR]?.level, 1)
        XCTAssertEqual(match.snapshot.phase, .playing)
        XCTAssertTrue(match.additionalMountChoices.isEmpty)
        match.choose(choice)
        XCTAssertEqual(match.snapshot.loadout, updated)
    }

    func testSingleRankCardLetsPlayerChooseAnyEligibleSocketAndIgnoresFabricatedLevels() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.blaster, in: .armL, level: 2))
        XCTAssertTrue(rig.equip(.blaster, in: .armR, level: 7))
        XCTAssertTrue(rig.equip(.blaster, in: .shL, level: 12))
        XCTAssertTrue(rig.equip(.blaster, in: .shR, level: 3))
        let game = Battle(seed: 11, startingLoadout: rig)
        game.drop(.experience, at: .zero, value: 10)
        game.step(seconds: 1.0 / 60, movement: .zero)
        let cards = game.snapshot.armoryChoices
        let ranks = cards.filter { $0.kind == .rankUp(.blaster) }
        XCTAssertEqual(ranks.count, 1)
        let primary = try XCTUnwrap(ranks.first)
        let targets = game.rankOptions(for: primary)
        XCTAssertEqual(targets.map(\.slot), [.armR, .shR, .armL])
        XCTAssertEqual(targets.map(\.level), [8, 4, 3])
        XCTAssertEqual(game.alternateRankChoices, Array(targets.dropFirst()))
        XCTAssertEqual(game.rankOptions(for: primary), targets)
        XCTAssertEqual(game.snapshot.armoryChoices, cards)
        game.choose(.init(kind: .rankUp(.blaster), level: 9, addressedSlot: .armL))
        XCTAssertEqual(game.snapshot.loadout, rig)
        XCTAssertEqual(game.snapshot.armoryChoices, cards)
        let alternative = try XCTUnwrap(targets.last)
        let view = ArmoryChoicePreview(choice: alternative, loadout: rig, chassis: nil)
        game.choose(alternative)
        let upgraded = try XCTUnwrap(game.snapshot.loadout)
        XCTAssertEqual(upgraded[.armL], view.weapon)
        XCTAssertEqual(upgraded[.armL]?.level, 3)
        for slot in [MountSlot.armR, .shR, .shL] { XCTAssertEqual(upgraded[slot], rig[slot]) }
        XCTAssertTrue(game.rankOptions(for: primary).isEmpty)
        XCTAssertTrue(game.alternateRankChoices.isEmpty)
        XCTAssertEqual(game.snapshot.phase, .playing)
    }

    func testNonDefaultSocketSelectionReplaysFromACampaignJournal() throws {
        let run = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 259).makeBattle(runID: UUID())
        var chosen: ArmoryChoice?
        for frame in 0..<9000 {
            run.step(seconds: 1.0 / 60, movement: Vector2(x: cos(Double(frame) / 80), y: sin(Double(frame) / 80)))
            guard !run.snapshot.armoryChoices.isEmpty else { continue }
            if let other = run.alternateRankChoices.first {
                chosen = other
                run.choose(other)
                break
            } else if let copy = run.additionalMountChoices.first(where: { $0.slot == .armL }) {
                run.choose(copy)
            } else if let pick = run.snapshot.armoryChoices.first {
                run.choose(pick)
            }
        }
        let upgraded = try XCTUnwrap(chosen)
        let slot = try XCTUnwrap(upgraded.slot)
        XCTAssertEqual(run.snapshot.loadout?[slot]?.level, 2)
        let save = try XCTUnwrap(run.makeCheckpoint())
        let replay = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(save)).restore()
        XCTAssertEqual(replay.snapshot.loadout, run.snapshot.loadout)
        XCTAssertEqual(replay.snapshot.weaponCycles, run.snapshot.weaponCycles)
    }

    func testTwoDroneRingsHaveUniqueProjectileIdentitiesAndPositions() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.drones, in: .shL))
        XCTAssertTrue(rig.equip(.drones, in: .shR))
        let drones = battle(rig).armoryOrbitals()
        XCTAssertEqual(Set(drones.compactMap(\.slot)), [.shL, .shR])
        XCTAssertEqual(Set(drones.map(\.id)).count, drones.count)
        for drone in drones {
            XCTAssertFalse(drones.contains { $0.id != drone.id && $0.position == drone.position })
        }
    }

    func testBlueprintSelectsTheCorrectCopyAndPlansCanDiverge() throws {
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.blaster, in: .armL, level: 2))
        XCTAssertTrue(rig.equip(.blaster, in: .armR, level: 12))
        let build = try XCTUnwrap(ChassisBuild(modules: [
            try XCTUnwrap(ChassisModule(part: .core, rank: 5, branch: .c)),
            try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a))
        ]))
        let battle = Battle(seed: 91, startingLoadout: rig, startingChassis: build)
        XCTAssertTrue(battle.setEvolutionPlan(.needleline, at: .armL))
        XCTAssertTrue(battle.setEvolutionPlan(.annihilator, at: .armR))
        XCTAssertFalse(battle.setEvolutionPlan(.crossbelt, at: .armR))
        XCTAssertFalse(battle.setEvolutionPlan(.needleline, at: .back))
        let map = RunBlueprint(snapshot: battle.snapshot)
        let left = try XCTUnwrap(map.slots.first { $0.id == .armL }?.installed)
        let right = try XCTUnwrap(map.slots.first { $0.id == .armR }?.installed)
        XCTAssertEqual(left.plan, .needleline)
        XCTAssertEqual(right.plan, .annihilator)
        XCTAssertEqual(left.progress.rank, 2)
        XCTAssertEqual(right.progress.rank, 12)
        XCTAssertEqual(left.nextLevel, 3)
        XCTAssertTrue(right.recipeReady)
        XCTAssertFalse(left.recipeReady)
        XCTAssertEqual(DevelopmentProgress(snapshot: battle.snapshot).nextEvolution?.evolution, .annihilator)
        XCTAssertTrue(battle.repositionChassisWeapon(from: .armL, to: .armR))
        XCTAssertEqual(battle.snapshot.mountEvolutionPlans, [.armR: .needleline, .armL: .annihilator])
        battle.drop(.trophy, at: .zero, value: 1)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let first = try XCTUnwrap(battle.snapshot.armoryChoices.first)
        XCTAssertEqual(first.slot, .armL)
        XCTAssertEqual(first.kind, .evolve(.blaster, .annihilator))
        battle.choose(first)
        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.loadout?[.armL]?.evolution, .annihilator)
        XCTAssertEqual(snapshot.mountEvolutionPlans, [.armR: .needleline])
        XCTAssertEqual(snapshot.evolutionPlans, [.blaster: .needleline])
        let updated = RunBlueprint(snapshot: snapshot)
        XCTAssertEqual(updated.weapons.first(where: { $0.id == .blaster })?.nextLevel, 3)
        XCTAssertEqual(DevelopmentProgress(snapshot: snapshot).nextEvolution?.evolution, .needleline)
        XCTAssertFalse(battle.setEvolutionPlan(.needleline, at: .armL))
        XCTAssertTrue(battle.setEvolutionPlan(.annihilator, at: .armR))
    }

    func testOpenFrameSwapCarriesLiveProjectilesPendingSalvosAndFieldsWithoutTeleporting() throws {
        let chassis = try XCTUnwrap(ChassisBuild(modules: [
            try XCTUnwrap(ChassisModule(part: .core, rank: 5, branch: .c))
        ]))
        for id in [WeaponID.saw, .missiles, .mines] {
            let a = try XCTUnwrap(id.preferredSlots.first)
            let b = try XCTUnwrap(id.preferredSlots.last)
            var rig = RobotLoadout()
            XCTAssertTrue(rig.equip(id, in: a, level: 8))
            XCTAssertTrue(rig.equip(id, in: b))
            let run = Battle(seed: 249, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                             startingLoadout: rig, startingChassis: chassis)
            run.units = battle(rig).units
            run.runArmory(0.13, walked: 0, walkingDirection: .zero)
            if id == .missiles {
                for mount in rig.weapons {
                    run.armory.pendingRockets.append(.init(mount: mount, salvo: mount.level, center: .zero,
                                                          radius: 34, blast: 22, damage: 6, due: 0.1))
                }
            }
            let effects = run.snapshot.weaponEffects
            let shots = run.snapshot.projectiles.filter { $0.weapon == id }
            let fields = run.armory.fields
            let queued = run.armory.pendingRockets
            if id == .mines {
                XCTAssertEqual(Set(fields.map { $0.mount.slot }), [a, b])
                let expected = rig.weapons.reduce(0) { $0 + Int(run.combatStats(for: $1).number("amount")) }
                XCTAssertEqual(fields.count, expected)
            } else {
                XCTAssertEqual(Set(shots.compactMap(\.slot)), [a, b])
            }
            XCTAssertTrue(run.repositionChassisWeapon(from: a, to: b))
            let frame = run.snapshot
            for shot in shots {
                let after = try XCTUnwrap(frame.projectiles.first { $0.id == shot.id })
                XCTAssertEqual(after.position, shot.position)
                XCTAssertEqual(after.slot, shot.slot == a ? b : a)
                XCTAssertEqual(after.age, shot.age)
            }
            for event in effects {
                let after = try XCTUnwrap(frame.weaponEffects.first { $0.id == event.id })
                XCTAssertEqual(after.slot, event.slot == a ? b : a)
            }
            for field in fields {
                let after = try XCTUnwrap(run.armory.fields.first { $0.id == field.id })
                XCTAssertEqual(after.center, field.center)
                XCTAssertEqual(after.mount.slot, field.mount.slot == a ? b : a)
                XCTAssertEqual(after.mount.level, field.mount.level)
            }
            for salvo in queued {
                let after = try XCTUnwrap(run.armory.pendingRockets.first { $0.salvo == salvo.salvo })
                XCTAssertEqual(after.mount.slot, salvo.mount.slot == a ? b : a)
                XCTAssertEqual(after.mount.level, salvo.mount.level)
            }
        }
    }

    func testTwoTrophiesInstallDistinctEvolutionsOnIdenticalGuns() throws {
        var rig = RobotLoadout()
        for slot in [MountSlot.armL, .armR] { XCTAssertTrue(rig.equip(.blaster, in: slot, level: 12)) }
        let chassis = try XCTUnwrap(ChassisBuild(modules: [
            try XCTUnwrap(ChassisModule(part: .arms, rank: 3, branch: .a))
        ]))
        let battle = Battle(seed: 99, startingLoadout: rig, startingChassis: chassis)
        XCTAssertTrue(battle.setEvolutionPlan(.annihilator, at: .armL))
        XCTAssertTrue(battle.setEvolutionPlan(.needleline, at: .armR))
        battle.drop(.trophy, at: .zero, value: 2)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let choices = battle.snapshot.armoryChoices
        XCTAssertEqual(Set(choices.map(\.id)).count, 4)
        guard choices.count == 4 else { return XCTFail("Missing path") }
        XCTAssertEqual(choices[0].kind, .evolve(.blaster, .annihilator))
        XCTAssertEqual(choices[2].kind, .evolve(.blaster, .needleline))
        battle.choose(choices[2])
        let second = try XCTUnwrap(battle.snapshot.armoryChoices.first)
        XCTAssertEqual(second.slot, .armL)
        battle.choose(second)
        let snapshot = battle.snapshot
        XCTAssertEqual(snapshot.loadout?[.armL]?.evolution, .annihilator)
        XCTAssertEqual(snapshot.loadout?[.armR]?.evolution, .needleline)
        XCTAssertTrue(snapshot.mountEvolutionPlans.isEmpty)
        let progress = DevelopmentProgress(snapshot: snapshot)
        XCTAssertEqual(progress.status(for: .evolution(.needleline)).state, .installed)
        XCTAssertEqual(progress.status(for: .evolution(.annihilator)).state, .installed)
        XCTAssertNil(progress.nextEvolution)
    }

    func testSwivelsTrackShortArcKeepClearAndEaseHomeWhenTheTargetDies() {
        var swivel = MountSwivel()
        swivel.track(BattlePoint(angle: -.pi + 0.22))
        swivel.advance(slot: .armL, torso: .pi - 0.10, dt: 1.0 / 60)
        XCTAssertGreaterThan(swivel.turn, 0)
        XCTAssertLessThan(swivel.turn, 0.15)
        swivel.track(BattlePoint(angle: -0.75))
        for _ in 0..<12 {
            swivel.advance(slot: .armL, torso: 0, dt: 1.0 / 60)
            XCTAssertTrue((-0.24...0.40).contains(swivel.turn))
        }
        XCTAssertLessThan(swivel.turn, -0.20)
        let active = swivel.turn
        swivel.advance(slot: .armL, torso: 0, dt: 0)
        XCTAssertEqual(swivel.turn, active)
        for _ in 0..<42 { swivel.advance(slot: .armL, torso: 0, dt: 1.0 / 60) }
        XCTAssertEqual(swivel.turn, 0)
    }

    func testFourBarrelsSpreadOnlyWithinNearbyClusterAndCanFocusOneTarget() throws {
        var rig = RobotLoadout()
        for slot in [MountSlot.armL, .armR, .shL, .shR] { XCTAssertTrue(rig.equip(.beltgun, in: slot)) }
        let game = battle(rig)
        game.units.append(Unit(id: 2001, kind: .brute, boss: nil, maxHealth: 200_000, speed: 0, radius: 11,
                               damage: 0, position: .zero, health: 200_000, shotCooldown: 60))
        for (i,y) in [0, -31, 31, -13, 13].enumerated() {
            game.units[i].position = BattlePoint(x: 96, y: Double(y))
        }
        for (slot, expected) in [(MountSlot.armL, 2), (.armR, 1), (.shL, 4), (.shR, 3)] {
            let mount = try XCTUnwrap(rig[slot])
            var candidates = [0, 3, 4, 1, 2]
            game.spreadPairedFire(mount, among: &candidates)
            XCTAssertEqual(candidates.first, expected)
            candidates = [0]
            game.spreadPairedFire(mount, among: &candidates)
            XCTAssertEqual(candidates, [0])
        }
        game.units[0] = Unit(id: 2002, kind: nil, boss: .hammer, maxHealth: 200_000, speed: 0, radius: 26,
                             damage: 0, position: BattlePoint(x: 96, y: 0), health: 200_000, shotCooldown: 60)
        for mount in rig.weapons {
            var candidates = [0, 3, 4, 1, 2]
            game.spreadPairedFire(mount, among: &candidates)
            XCTAssertEqual(candidates.first, 0)
        }
    }

    func testDualHeavyGunsAimChargeAndLockFromTheirOwnSockets() throws {
        let fitted = try [MountSlot.armL, .armR].map {
            try XCTUnwrap(EquippedWeapon(weapon: .cannon, slot: $0, level: 12, evolution: .siegeSlug))
        }
        let game = battle(try XCTUnwrap(RobotLoadout(weapons: fitted)))
        var locked = Set<MountSlot>()
        var overlapped = false
        for _ in 0..<90 {
            game.step(seconds: 1.0 / 60, movement: .zero)
            let live = game.snapshot
            for cue in live.siegeAims where cue.isLocked { locked.insert(cue.slot) }
            guard live.siegeAims.count == 2 else { continue }
            overlapped = true
            XCTAssertNotEqual(live.siegeAims[0].origin, live.siegeAims[1].origin)
            XCTAssertNotEqual(live.siegeAims[0].progress, live.siegeAims[1].progress)
            XCTAssertEqual(Set(live.weaponMountSignals.map(\.slot)), [.armL, .armR])
        }
        XCTAssertTrue(overlapped)
        XCTAssertEqual(locked, [.armL, .armR])
    }

    func testPairedSwarmsUseSeparateOrbitsAndASharedBudget() throws {
        var rig = RobotLoadout()
        for slot in [MountSlot.chest, .back] { XCTAssertTrue(rig.equip(.nanites, in: slot, level: 12)) }
        let game = battle(rig)
        let swarms = game.snapshot.naniteSwarms
        XCTAssertEqual(swarms.map(\.slot), [.chest, .back])
        XCTAssertEqual(swarms.map(\.paired), [true, true])
        for quiet in [true, false] {
            let count = swarms.reduce(0) { $0 + $1.count(reduceMotion: quiet) }
            XCTAssertLessThanOrEqual(count, quiet ? 16 : 56)
            let orbits = swarms.map { $0.particle(0, at: 1, groundScale: 0.74, reduceMotion: quiet) }
            XCTAssertEqual(Set(orbits.map { $0.offset.x }).count, 2)
        }
    }

    func testActualCampaignReplayRestoresBothGunsAndTheirNextFrames() throws {
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 259)
        let game = setup.makeBattle(runID: UUID())
        var copied = false
        for frame in 0..<7200 {
            game.step(seconds: 1.0 / 60, movement: Vector2(x: cos(Double(frame) / 80), y: sin(Double(frame) / 80)))
            if let choice = game.additionalMountChoices.first(where: { $0.slot == .armL }) {
                game.choose(choice)
                copied = true
                break
            }
        }
        XCTAssertTrue(copied)
        XCTAssertTrue(game.setEvolutionPlan(.needleline, at: .armL))
        XCTAssertTrue(game.setEvolutionPlan(.annihilator, at: .armR))
        let save = try XCTUnwrap(game.makeCheckpoint())
        let restored = try JSONDecoder().decode(BattleCheckpoint.self, from: JSONEncoder().encode(save)).restore()
        XCTAssertEqual(restored.snapshot.loadout, game.snapshot.loadout)
        XCTAssertEqual(restored.snapshot.mountEvolutionPlans, [.armL: .needleline, .armR: .annihilator])
        XCTAssertEqual(restored.snapshot.loadout?[.armL]?.weapon, .blaster)
        for _ in 0..<90 {
            for run in [game, restored] { run.step(seconds: 1.0 / 60, movement: .zero) }
        }
        XCTAssertEqual(restored.snapshot.weaponCycles, game.snapshot.weaponCycles)
        XCTAssertEqual(restored.snapshot.hud, game.snapshot.hud)
    }
}
