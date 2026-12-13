import XCTest
@testable import IskraCore

final class HiveCampaignTests: XCTestCase {
    private let frame = 1.0 / 60

    func testCoreShieldNodesRemoveTheirOwnRaysAndExposeTheCoreAfterTheLastBreak() throws {
        let battle = encounter(.core, health: 240)
        battle.position = BattlePoint(x: 120, y: 100)
        battle.step(seconds: frame, movement: .zero)
        let core = try XCTUnwrap(battle.units.firstIndex { $0.boss == .core })
        XCTAssertTrue(battle.snapshot.enemies.first(where: { $0.boss == .core })?.isGuarded == true)
        let nodes = battle.snapshot.enemies.filter { $0.kind == .coreNode }
        XCTAssertEqual(nodes.count, 4)
        let links = battle.snapshot.coreShieldLinks
        XCTAssertEqual(links.map(\.id), nodes.map(\.id))
        XCTAssertEqual(links.map(\.nodePosition), nodes.map(\.position))
        XCTAssertTrue(links.allSatisfy { $0.hostID == battle.units[core].id && $0.hostPosition == battle.units[core].position.vector })
        let shieldedHealth = battle.units[core].health
        battle.damageUnit(at: core, amount: 10)
        XCTAssertEqual(battle.units[core].health, shieldedHealth - 1.2, accuracy: 1e-8)

        advance(battle, until: 0.1)
        let initialRays = battle.snapshot.telegraphs.filter { $0.kind == .coreRay }
        XCTAssertEqual(initialRays.count, 2)
        let first = try XCTUnwrap(initialRays.first)
        guard case .lane(let origin, _, _) = first.shape else { return XCTFail("Core nodes must mark directed beams") }
        let source = try XCTUnwrap(battle.units.firstIndex {
            $0.kind == .coreNode && hypot($0.position.x - origin.x, $0.position.y - origin.y) < 1e-8
        })
        battle.shove(source, direction: BattlePoint(x: 1, y: 0), force: 300)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.units[source].position.vector, origin)
        battle.damageUnit(at: source, amount: 1_000)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.id == first.id })
        XCTAssertFalse(battle.snapshot.coreShieldLinks.contains { $0.id == battle.units[source].id })
        for index in battle.units.indices where battle.units[index].kind == .coreNode {
            battle.damageUnit(at: index, amount: 1_000)
        }
        battle.step(seconds: frame, movement: .zero)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertFalse(battle.snapshot.enemies.first(where: { $0.boss == .core })?.isGuarded == true)
        XCTAssertTrue(battle.snapshot.coreShieldLinks.isEmpty)
        let target = try XCTUnwrap(battle.units.firstIndex { $0.boss == .core })
        let health = battle.units[target].health
        battle.damageUnit(at: target, amount: 10)
        XCTAssertEqual(battle.units[target].health, health - 13, accuracy: 1e-8)
    }

    func testCoreVentsAfterItsLastNodeBreaksDuringSupplyFreeze() throws {
        let battle = encounter(.core, health: 240)
        battle.step(seconds: frame, movement: .zero)
        battle.drop(.freeze, at: battle.position, value: 4)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 3)
        for node in battle.units.indices where battle.units[node].kind == .coreNode {
            battle.damageUnit(at: node, amount: 1_000)
        }

        battle.step(seconds: frame, movement: .zero)
        let start = battle.snapshot.hud.elapsed
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Реактор открыт")
        XCTAssertFalse(battle.snapshot.enemies.first(where: { $0.boss == .core })?.isGuarded ?? true)
        XCTAssertTrue(battle.snapshot.coreShieldLinks.isEmpty)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .coreRay })
        advance(battle, until: start + 1.50)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        advance(battle, until: start + 1.70)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
    }

    func testMagnetCapturesAnOrdinaryEnemyButLeavesTheCoreShieldNodesInPlace() throws {
        let magnet = try XCTUnwrap(EquippedWeapon(weapon: .magnet, slot: .armR, level: 1))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [magnet]))
        let battle = encounter(.core, health: 240, loadout: loadout)
        let enemyPoint = BattlePoint(x: -85, y: 20)
        battle.units.append(IskraCore.Unit(id: 2, kind: .skitter, boss: nil, maxHealth: 200, speed: 0,
                                          radius: 8, damage: 0, position: enemyPoint, health: 200, shotCooldown: 100))

        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: 0.90)
        battle.position = .zero
        battle.step(seconds: 0.2, movement: .zero)
        let core = try XCTUnwrap(battle.units.first { $0.boss == .core })
        let nodes = battle.units.filter { $0.kind == .coreNode }
        XCTAssertEqual(nodes.count, 4)
        XCTAssertTrue(nodes.allSatisfy { abs(($0.position - core.position).length - 120) < 3 })
        XCTAssertEqual(battle.armory.weapons[.magnet]?.held, [2])

        let target = try XCTUnwrap(battle.targets(from: battle.position, within: 140).first { battle.units[$0].kind == .coreNode })
        let before = battle.units[target].health
        XCTAssertTrue(battle.damageUnit(at: target, amount: 3))
        XCTAssertEqual(battle.units[target].health, before - 3, accuracy: 1e-8)
    }

    func testCorePhaseOneBroodUsesOwnClockAndOpensReactor() throws {
        let battle = encounter(.core)
        battle.position = BattlePoint(x: 80, y: 80)
        var finalSignatureOpening: Double?
        var brood: BattleSnapshot?
        for _ in 0..<480 {
            battle.step(seconds: frame, movement: .zero)
            let snapshot = battle.snapshot
            if snapshot.enemies.contains(where: { $0.kind == .swarm }) { brood = snapshot; break }
            if snapshot.hud.bossVulnerable { finalSignatureOpening = snapshot.hud.elapsed }
        }
        let opening = try XCTUnwrap(finalSignatureOpening)
        let spawn = try XCTUnwrap(brood)
        XCTAssertEqual(spawn.hud.elapsed - opening, 2.5, accuracy: 0.05)
        XCTAssertEqual(spawn.enemies.filter { $0.kind == .swarm }.count, 10)
        XCTAssertTrue(spawn.hud.bossVulnerable)
        XCTAssertEqual(spawn.hud.bossCue?.title, "Реактор открыт")
    }

    func testCorePhaseOneSpiralTurnsClockwiseWithThreeEquallySpacedArms() throws {
        let battle = encounter(.core)
        battle.position = BattlePoint(x: 540, y: -140)
        battle.step(seconds: frame, movement: .zero)
        let first = battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }
        XCTAssertEqual(first.count, 3)
        let previousIDs = Set(first.map(\.id))

        advance(battle, until: 0.20)
        let second = battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell && !previousIDs.contains($0.id) }
        XCTAssertEqual(second.count, 3)
        for (volley, shells) in [first, second].enumerated() {
            for (arm, shell) in shells.enumerated() {
                let expected = -0.32 * Double(volley + 1) - Double(arm) * 2 * .pi / 3
                XCTAssertEqual(cos(shell.heading), cos(expected), accuracy: 1e-8)
                XCTAssertEqual(sin(shell.heading), sin(expected), accuracy: 1e-8)
            }
        }
    }

    func testCorePhaseTwoRotatesBothWarningBeamsThenReleasesTwentyTwoShells() throws {
        let battle = encounter(.core, health: 500, speed: 26)
        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: 2.57)
        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .coreRay })
        XCTAssertFalse(warning.isActive)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Вращающиеся лучи")
        guard case .lane(let before, let aiming, let width) = warning.shape else { return XCTFail("Expected a sweep lane") }
        XCTAssertEqual(width, 30 + 2 * Battle.playerRadius * 0.6, accuracy: 1e-8)
        var source = battle.units[0].position.vector
        while battle.snapshot.hud.elapsed + 1e-8 < 3.80, battle.snapshot.phase == .playing {
            source = battle.units[0].position.vector
            battle.step(seconds: frame, movement: .zero)
        }
        let snapshot = battle.snapshot
        let active = try XCTUnwrap(snapshot.telegraphs.first { $0.id == warning.id })
        XCTAssertTrue(active.isActive)
        guard case .lane(let after, let sweep, _) = active.shape else { return XCTFail("Expected an active sweep lane") }
        XCTAssertGreaterThan(after.x, before.x)
        XCTAssertEqual(after, source)
        XCTAssertNotEqual(after, battle.units[0].position.vector)
        let ray = try XCTUnwrap(snapshot.hiveCoreSweep?.rays.first { $0.id == warning.id })
        XCTAssertEqual(ray.origin, after)
        XCTAssertEqual(ray.end, sweep)
        XCTAssertNotEqual(atan2(aiming.y - before.y, aiming.x - before.x), atan2(sweep.y - after.y, sweep.x - after.x))
        XCTAssertEqual(snapshot.telegraphs.filter { $0.kind == .coreRay }.count, 2)

        advance(battle, until: 6.72)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell && $0.age < 0.1 }.count, 22)
    }

    func testCoreSweepTellExpiresDuringFreezeWithoutRotationCatchUp() throws {
        let battle = encounter(.core, health: 500)
        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: 2.57)
        battle.drop(.freeze, at: battle.position, value: 1.25)
        battle.step(seconds: frame, movement: .zero)
        let frozenAt = battle.snapshot.hud.elapsed
        let thaw = frozenAt + battle.snapshot.hud.fieldFreezeRemaining
        let initial = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .coreRay })

        advance(battle, until: frozenAt + 0.30)
        let progressing = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == initial.id })
        XCTAssertFalse(progressing.isActive)
        XCTAssertEqual(progressing.shape, initial.shape)
        XCTAssertGreaterThan(progressing.progress, initial.progress + 0.25)
        advance(battle, until: thaw - 0.08)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .coreRay })
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)

        advance(battle, until: thaw + frame)
        let active = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == initial.id && $0.isActive })
        guard case .lane(let before, let aim, _) = initial.shape,
              case .lane(let after, let ray, _) = active.shape else { return XCTFail("Expected matching sweep lanes") }
        let turn = atan2(ray.y - after.y, ray.x - after.x) - atan2(aim.y - before.y, aim.x - before.x)
        let rotation = abs(atan2(sin(turn), cos(turn)))
        XCTAssertGreaterThan(rotation, 0)
        XCTAssertLessThan(rotation, 0.06)

        advance(battle, until: 6.72)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell && $0.age < 0.1 }.count, 22)
    }

    func testOverdueFrozenCoreSweepReleasesExactlyOnceOnThawAndThenVents() throws {
        let battle = encounter(.core, health: 500)
        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: 3.80)
        battle.drop(.freeze, at: battle.position, value: 3.2)
        battle.step(seconds: frame, movement: .zero)
        let thaw = battle.snapshot.hud.elapsed + battle.snapshot.hud.fieldFreezeRemaining
        let fixedBeams = battle.snapshot.telegraphs.filter { $0.kind == .coreRay }
        XCTAssertEqual(fixedBeams.count, 2)
        XCTAssertTrue(fixedBeams.allSatisfy(\.isActive))
        let ray = try XCTUnwrap(fixedBeams.first)
        guard case .lane(let start, let end, _) = ray.shape else { return XCTFail("Expected a frozen firing ray") }
        battle.position = BattlePoint(x: start.x + (end.x - start.x) * 0.83, y: start.y + (end.y - start.y) * 0.83)
        let health = battle.health
        let oldShells = Set(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }.map(\.id))

        advance(battle, until: thaw - 0.10)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .coreRay }, fixedBeams)
        XCTAssertEqual(battle.health, health)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        XCTAssertTrue(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }.allSatisfy { oldShells.contains($0.id) })

        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: thaw + frame)
        let exit = Set(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }.map(\.id)).subtracting(oldShells)
        XCTAssertEqual(exit.count, 22)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .coreRay })
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        let opening = battle.snapshot.hud.elapsed
        battle.drop(.freeze, at: battle.position, value: 2)
        advance(battle, until: opening + 1.20)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertTrue(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }.allSatisfy { oldShells.contains($0.id) || exit.contains($0.id) })
        advance(battle, until: opening + 1.35)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
    }

    func testFrozenCoreSweepCannotReleaseItsExitAfterTheShieldPhaseStarts() throws {
        let battle = encounter(.core, health: 500)
        battle.position = BattlePoint(x: 540, y: -140)
        advance(battle, until: 3.80)
        battle.drop(.freeze, at: battle.position, value: 3.2)
        battle.step(seconds: frame, movement: .zero)
        let thaw = battle.snapshot.hud.elapsed + battle.snapshot.hud.fieldFreezeRemaining
        advance(battle, until: thaw - 0.10)
        let core = try XCTUnwrap(battle.units.firstIndex { $0.boss == .core })
        battle.units[core].health = 240
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.coreShieldLinks.count, 4)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .coreRay })

        advance(battle, until: thaw + frame)
        XCTAssertTrue(battle.snapshot.enemies.first { $0.boss == .core }?.isGuarded == true)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell && $0.age < 0.1 }.count, 24)
    }

    func testCoreIdleShellsUseTheFourSecondSourceLifetime() {
        let battle = encounter(.core)
        battle.position = BattlePoint(x: 540, y: -140)
        battle.step(seconds: frame, movement: .zero)
        let first = Set(battle.snapshot.projectiles.filter { $0.hostileVisual == .coreShell }.map(\.id))
        XCTAssertEqual(first.count, 3)

        advance(battle, until: 3.45)
        XCTAssertTrue(first.isSubset(of: Set(battle.snapshot.projectiles.map(\.id))))
        advance(battle, until: 4.10)
        XCTAssertTrue(first.isDisjoint(with: battle.snapshot.projectiles.map(\.id)))
    }

    func testCorePhaseThreeRepeatsItsAimedFiveShellFanWhileShielded() throws {
        let battle = encounter(.core, health: 240)
        battle.position = BattlePoint(x: 455, y: -160)
        advance(battle, until: 2.45)
        XCTAssertFalse(battle.snapshot.projectiles.contains { $0.hostileVisual == .coreFan })
        advance(battle, until: 2.56)
        let fan = battle.snapshot.projectiles.filter { $0.hostileVisual == .coreFan }
        let core = try XCTUnwrap(battle.snapshot.enemies.first { $0.boss == .core })
        let target = atan2(battle.position.y - core.position.y, battle.position.x - core.position.x)
        XCTAssertTrue(core.isGuarded)
        XCTAssertEqual(fan.count, 5)
        for (index, bolt) in fan.enumerated() {
            XCTAssertEqual(bolt.heading, target + Double(index - 2) * 0.14, accuracy: 1e-8)
        }

        advance(battle, until: 4.77)
        let second = battle.snapshot.projectiles.filter { $0.hostileVisual == .coreFan && $0.age < 0.12 }
        XCTAssertEqual(second.count, 5)
        XCTAssertTrue(Set(fan.map(\.id)).isDisjoint(with: second.map(\.id)))
    }

    func testCoreSweepDirectionIsSeededInBothDirections() throws {
        func turn(seed: UInt64) throws -> Int {
            let battle = encounter(.core, health: 500, seed: seed)
            battle.position = BattlePoint(x: 540, y: -140)
            advance(battle, until: 2.57)
            let warning = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.kind == .coreRay })
            advance(battle, until: 3.80)
            let firing = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == warning.id && $0.isActive })
            guard case .lane(let origin, let before, _) = warning.shape,
                  case .lane(_, let after, _) = firing.shape else {
                XCTFail("Expected matching windup and active rays")
                return 0
            }
            let sideways = (before.x - origin.x) * (after.y - origin.y) - (before.y - origin.y) * (after.x - origin.x)
            XCTAssertNotEqual(sideways, 0)
            return sideways > 0 ? 1 : -1
        }

        let signs = try (1...8).map { try turn(seed: UInt64($0)) }
        XCTAssertEqual(Set(signs), [-1, 1])
        XCTAssertEqual(try turn(seed: 1), signs[0])
    }

    func testMatriarchTowsThePlayerUntilADashSeversTheTether() {
        let battle = encounter(.arachna)
        advance(battle, until: 1.31)
        battle.position = BattlePoint(x: 86, y: 0)
        battle.step(seconds: 0.2, movement: .zero)
        XCTAssertLessThan(battle.snapshot.playerPosition.x, 70)
        battle.step(seconds: 0.22, movement: Vector2(x: 1), dash: true)
        let afterDash = battle.snapshot.playerPosition.x
        advance(battle, until: 2.07)
        XCTAssertGreaterThan(afterDash, 180)
        XCTAssertEqual(battle.snapshot.playerPosition.x, afterDash, accuracy: 1e-8)
    }

    func testTunnelEaterAimsAtRichCrystalsAndDrainsOnlyTwelveExperience() throws {
        let battle = encounter(.serpent, health: 900)
        battle.loot = [
            Loot(id: 881, kind: .experience, value: 8, position: BattlePoint(x: 69, y: 0)),
            Loot(id: 882, kind: .experience, value: 6, position: BattlePoint(x: 78, y: 0)),
        ]
        advance(battle, until: 1.88)
        let exit = try XCTUnwrap(battle.snapshot.telegraphs.first)
        guard case .circle(let center, let radius) = exit.shape else { return XCTFail("Missing crystal outlet") }
        XCTAssertEqual(center, Vector2(x: 69, y: 0))
        XCTAssertEqual(radius, 49)
        advance(battle, until: 2.70)
        XCTAssertEqual(battle.loot.filter { $0.kind == .experience }.reduce(0) { $0 + $1.value }, 2, accuracy: 1e-8)
    }

    func testAcidGeyserWarnsThenDamagesAndNearbyNestReleasesChildren() throws {
        let battle = Battle(map: .hive, seed: 39, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let first = try XCTUnwrap(battle.snapshot.hazards.first)
        XCTAssertEqual(first.kind, .geyser)
        XCTAssertEqual(first.position, Vector2(x: -28, y: 194))
        battle.position = BattlePoint(x: -28, y: 194)
        advance(battle, until: 1.20)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .warning)
        XCTAssertEqual(battle.snapshot.hud.health, 100, accuracy: 1e-8)
        advance(battle, until: 1.64)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .active)
        XCTAssertLessThan(battle.snapshot.hud.health, 100)

        let nest = try XCTUnwrap(battle.units.first { $0.kind == .nest })
        XCTAssertEqual(nest.position.x, 57, accuracy: 1e-8)
        battle.position = BattlePoint(x: 400, y: 450)
        advance(battle, until: 2.7)
        XCTAssertTrue(battle.units.contains { $0.hiveHost == nest.id && $0.kind != .coreNode })
    }

    func testHiveCompletesAfterOrbitAndShowsAllFiveSignatures() throws {
        let map = MapID.hive.data
        XCTAssertTrue(map.isImplemented)
        XCTAssertEqual(map.bosses, [.arachna, .serpent, .hive, .reaper, .core])
        XCTAssertEqual(map.encounters.map(\.appearsAt), [180, 360, 540, 720, 900])
        var progress = PilotProgress()
        for sector in [MapID.rust, .cryo, .neon, .orbit] {
            let win = BattleResult(phase: .victory, map: sector, robot: .iskra, elapsed: 973,
                                   kills: 565, bossesDefeated: 5, scrap: 280, level: 29)
            XCTAssertTrue(progress.record(win, runID: UUID()))
            XCTAssertEqual(progress.isUnlocked(.hive), sector == .orbit)
        }
        let bonuses = PermanentBonuses(upgrades: [.hp: 5, .regen: 3, .armor: 3, .revive: 2])
        let configuration = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: 0.43,
                                                waveIntervalScale: 340, restBetweenBosses: 1)
        let battle = Battle(map: .hive, seed: 0x41, configuration: configuration, permanentUpgrades: bonuses)
        var encounters = [BossID]()
        var cues = Set<BossID>()
        var sawCoreNodes = false
        for _ in 0..<18_000 {
            let snapshot = battle.snapshot
            if snapshot.result != nil { break }
            if let boss = snapshot.hud.boss, boss != encounters.last { encounters.append(boss) }
            for mark in snapshot.telegraphs {
                switch (snapshot.hud.boss, mark.kind, mark.shape) {
                case (.some(.arachna), .attack, .circle): cues.insert(.arachna)
                case (.some(.serpent), .attack, .lane): cues.insert(.serpent)
                case (.some(.hive), .attack, .circle): cues.insert(.hive)
                case (.some(.reaper), .attack, .lane): cues.insert(.reaper)
                case (.some(.core), .coreRay, .lane): cues.insert(.core)
                default: break
                }
            }
            if snapshot.enemies.contains(where: { $0.kind == .coreNode }) { sawCoreNodes = true }
            if let first = snapshot.upgradeChoices.first {
                battle.choose(snapshot.upgradeChoices.first { $0 == .repair || $0 == .arsenal } ?? first)
            }
            let movement: Vector2
            if let boss = snapshot.enemies.first(where: { $0.boss != nil }) {
                let x = snapshot.playerPosition.x - boss.position.x
                let y = snapshot.playerPosition.y - boss.position.y
                let angle = atan2(y, x)
                let correction = max(-0.9, min(0.9, (167 - hypot(x, y)) / 80))
                movement = Vector2(x: -sin(angle) * 0.86 + cos(angle) * correction,
                                   y: cos(angle) * 0.86 + sin(angle) * correction)
            } else if let drop = snapshot.pickups.first(where: { $0.kind == .experience }) {
                movement = Vector2(x: drop.position.x - snapshot.playerPosition.x, y: drop.position.y - snapshot.playerPosition.y)
            } else {
                movement = .zero
            }
            battle.step(seconds: frame, movement: movement,
                        overdrive: snapshot.hud.overdriveProgress >= 1 && snapshot.hud.boss != nil)
        }
        let result = try XCTUnwrap(battle.snapshot.result,
                                   "Hive did not finish in testing. Clock \(battle.snapshot.hud.elapsed), bosses \(battle.snapshot.hud.bossesDefeated)")
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.map, .hive)
        XCTAssertEqual(result.bossesDefeated, 5)
        XCTAssertEqual(encounters, map.bosses)
        XCTAssertEqual(cues, Set(map.bosses))
        XCTAssertTrue(sawCoreNodes)
    }

    private func encounter(_ boss: BossID, health: Double = 1_000, speed: Double = 0, seed: UInt64 = 39,
                           loadout: RobotLoadout? = nil) -> Battle {
        let battle = Battle(map: .hive, seed: seed, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: loadout)
        let spec = MapID.hive.bossDefinition(boss)
        battle.units = [
            IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 1_000, speed: speed, radius: spec.radius, damage: spec.contactDamage,
                           position: BattlePoint(x: -160, y: 0), health: health, shotCooldown: 0),
        ]
        return battle
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.snapshot.hud.elapsed + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }
}
