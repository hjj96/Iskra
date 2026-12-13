import XCTest
@testable import IskraCore

final class NeonCampaignTests: XCTestCase {
    private let frame = 1.0 / 60

    func testNeonUnlocksAfterBothEarlierCampaignVictories() {
        let map = MapID.neon.data
        XCTAssertTrue(map.isImplemented)
        XCTAssertEqual(map.bosses, [.dockkeeper, .serpent, .arachna, .warden, .reaper])
        XCTAssertEqual(map.encounters.map(\.name), [
            "Крановщик магистрали", "Проводник", "Неоновая паучиха", "Импульсный страж", "Жнец мегаполиса",
        ])
        XCTAssertEqual(map.encounters.map(\.appearsAt), [180, 360, 540, 720, 900])
        var progress = PilotProgress()
        XCTAssertFalse(progress.isUnlocked(.neon))
        for sector in [MapID.rust, .cryo] {
            let win = BattleResult(phase: .victory, map: sector, robot: .iskra, elapsed: 940,
                                   kills: 430, bossesDefeated: 5, scrap: 200, level: 26)
            XCTAssertTrue(progress.record(win, runID: UUID()))
            XCTAssertEqual(progress.isUnlocked(.neon), sector == .cryo)
        }
    }

    func testFenceWarnsAcrossTheRouteThenCutsGroundEnemiesAndRespectsDash() throws {
        let battle = Battle(map: .neon, seed: 33, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let hazard = try XCTUnwrap(battle.snapshot.hazards.first)
        let lane = try XCTUnwrap(hazard.lane)
        XCTAssertEqual(hazard.kind, .fence)
        XCTAssertEqual(lane.start, Vector2(x: -120, y: 204))
        XCTAssertEqual(lane.end, Vector2(x: 120, y: 204))
        XCTAssertEqual(lane.width, 14)
        XCTAssertEqual(battle.snapshot.obstacles.count, 6)
        battle.position = BattlePoint(x: 0, y: 140)
        battle.units = [
            IskraCore.Unit(id: 1, kind: .skitter, boss: nil, maxHealth: 1_000, speed: 0, radius: 9, damage: 0,
                           position: BattlePoint(x: 80, y: 204), health: 1_000, shotCooldown: 10),
        ]
        advance(battle, until: 1)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .warning)
        XCTAssertTrue(battle.snapshot.enemies.contains { $0.id == 1 })
        advance(battle, until: 1.42)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .active)
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.id == 1 })
        let health = battle.snapshot.hud.health
        battle.step(seconds: 0.22, movement: Vector2(y: 1), dash: true)
        XCTAssertGreaterThan(battle.snapshot.playerPosition.y, 250)
        XCTAssertEqual(battle.snapshot.hud.health, health)
        battle.position = BattlePoint(x: 0, y: 204)
        advance(battle, until: 1.90)
        XCTAssertLessThan(battle.snapshot.hud.health, health)
    }

    func testConductorStopsAtCoverAndOpensForMoreDamage() throws {
        let battle = encounter(.serpent, position: BattlePoint(x: 0, y: 157))
        battle.position = BattlePoint(x: 145, y: 157)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.bossPose?.serpentUsesLunge, false)
        let cue = try XCTUnwrap(battle.snapshot.telegraphs.first)
        guard case .lane(let start, let end, let width) = cue.shape else {
            return XCTFail("The Conductor should mark its opening beam")
        }
        XCTAssertEqual(start, Vector2(x: 0, y: 157))
        XCTAssertEqual(width, 48)
        XCTAssertEqual(end.x, 11, accuracy: 0.005)
        advance(battle, until: 2.92)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .serpent })
        let before = battle.units[boss].health
        battle.damageUnit(at: boss, amount: 10)
        XCTAssertEqual(battle.units[boss].health, before - 14.6, accuracy: 1e-8)
    }

    func testDashParriesReapersOuterRingAndExtendsOpening() throws {
        let battle = encounter(.reaper, position: BattlePoint(x: 160, y: 0))
        advance(battle, until: 1.34)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { if case .ring = $0.shape { return true }; return false })
        battle.step(seconds: frame, movement: Vector2(x: -1), dash: true)
        advance(battle, until: 2.95)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.hud.health, battle.snapshot.hud.maxHealth)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .reaper })
        let before = battle.units[boss].health
        battle.damageUnit(at: boss, amount: 10)
        XCTAssertEqual(battle.units[boss].health, before - 15.4, accuracy: 1e-8)
    }

    func testPhaseBlinkParriesOnlyWhenItsCrossingIsRecent() throws {
        let module = try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .b))
        let chassis = try XCTUnwrap(ChassisBuild(modules: [module]))
        for (blinkTime, expectedTitle, expectedDamage) in [(1.37, "Коса парирована", 15.4), (0.90, "Шарнир открыт", 12.4)] {
            let battle = encounter(.reaper, position: BattlePoint(x: 160, y: 0), chassis: chassis)
            advance(battle, until: blinkTime)
            battle.step(seconds: frame, movement: Vector2(x: -1), dash: true)
            XCTAssertFalse(battle.snapshot.isDashing)
            XCTAssertLessThan(battle.snapshot.playerPosition.x, -150)
            advance(battle, until: 1.68)
            XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
            XCTAssertEqual(battle.snapshot.hud.bossCue?.title, expectedTitle)
            let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .reaper })
            let before = battle.units[boss].health
            battle.damageUnit(at: boss, amount: 10)
            XCTAssertEqual(battle.units[boss].health, before - expectedDamage, accuracy: 1e-8)
        }
    }

    func testWardenCountsGunnersFromEarlierAttacksAndIgnoresUnrelatedGunners() throws {
        for priorSurvivor in [true, false] {
            let battle = encounter(.warden, position: BattlePoint(x: -170, y: 0))
            addGunner(to: battle, id: 2, owner: 1)
            addGunner(to: battle, id: 3, owner: nil)
            advance(battle, until: 1.37)
            let newest = try XCTUnwrap(battle.units.firstIndex { $0.id > 3 && $0.neonWardenOwner == 1 })
            battle.units[newest].health = 0
            if !priorSurvivor {
                let old = try XCTUnwrap(battle.units.firstIndex { $0.id == 2 })
                battle.units[old].health = 0
            }
            advance(battle, until: 2.95)
            XCTAssertEqual(battle.snapshot.hud.bossCue?.title, priorSurvivor ? "Вентиляция открыта" : "Сеть отключена")
            let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .warden })
            let before = battle.units[boss].health
            battle.damageUnit(at: boss, amount: 10)
            XCTAssertEqual(battle.units[boss].health, before - (priorSurvivor ? 11.7 : 14.7), accuracy: 1e-8)
        }
    }

    func testWardenFillsOneFreeSupportSlotAndOmitsTheSummonAtCapacity() throws {
        for priorCount in [4, 5] {
            let battle = encounter(.warden, position: BattlePoint(x: -170, y: 0))
            battle.units[0].health = 300
            for id in 2..<(2 + priorCount) { addGunner(to: battle, id: id, owner: 1) }
            battle.step(seconds: frame, movement: .zero)
            XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .support }.count, 5 - priorCount)
            XCTAssertEqual(battle.snapshot.hud.bossCue?.beatCount, priorCount == 4 ? 3 : 2)
            if priorCount == 5 { XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Прицел Стража") }
            advance(battle, until: 1.37)
            XCTAssertEqual(battle.units.filter { $0.neonWardenOwner == 1 && $0.health > 0 }.count, 5)
        }
    }

    func testReaperPhaseFollowUpsPublishDifferentCues() throws {
        for (phaseHealth, caption) in [(600.0, "Отложенный срез"), (300.0, "Внутренний взмах")] {
            let battle = encounter(.reaper, position: BattlePoint(x: 160, y: 0))
            battle.units[0].health = phaseHealth
            advance(battle, until: 1.67)
            XCTAssertEqual(battle.snapshot.hud.bossCue?.beat, 2)
            XCTAssertEqual(battle.snapshot.hud.bossCue?.title, caption)
        }
    }

    func testPhantomFadesBeforeLandingNearThePlayer() throws {
        let battle = Battle(map: .neon, seed: 41, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.units = [
            IskraCore.Unit(id: 1, kind: .blinker, boss: nil, maxHealth: 1_000, speed: 64, radius: 10, damage: 9,
                           position: BattlePoint(x: -240, y: 0), health: 1_000, shotCooldown: 0),
        ]
        battle.step(seconds: frame, movement: .zero)
        XCTAssertGreaterThan(battle.units[0].phaseUntil, battle.time)
        battle.damageUnit(at: 0, amount: 999)
        XCTAssertEqual(battle.units[0].health, 1_000)
        advance(battle, until: 0.35)
        XCTAssertEqual(battle.units[0].phaseUntil, 0)
        XCTAssertTrue((80...140).contains(battle.units[0].position.length))
    }

    func testNeonCanBeClearedWithAllFiveDistinctSignatures() throws {
        let tuning = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: 0.48,
                                         waveIntervalScale: 200, restBetweenBosses: 1)
        let bonuses = PermanentBonuses(upgrades: [.hp: 2, .regen: 3])
        let battle = Battle(map: .neon, seed: 0x58, configuration: tuning, permanentUpgrades: bonuses)
        var encountered = [BossID]()
        var telegraphed = Set<BossID>()
        for _ in 0..<12_000 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            if let boss = snapshot.hud.boss, boss != encountered.last { encountered.append(boss) }
            for mark in snapshot.telegraphs {
                switch (snapshot.hud.boss, mark.kind, mark.shape) {
                case (.some(.dockkeeper), .liveRail, .lane): telegraphed.insert(.dockkeeper)
                case (.some(.serpent), .attack, .lane): telegraphed.insert(.serpent)
                case (.some(.arachna), .web, .circle): telegraphed.insert(.arachna)
                case (.some(.warden), .support, .circle): telegraphed.insert(.warden)
                case (.some(.reaper), .attack, .ring): telegraphed.insert(.reaper)
                default: break
                }
            }
            if let first = snapshot.upgradeChoices.first {
                battle.choose(snapshot.upgradeChoices.first { $0 == .repair || $0 == .arsenal } ?? first)
            }
            let movement: Vector2
            let evasion = evasionInput(for: snapshot)
            if let evasion {
                movement = evasion.direction
            } else if let boss = snapshot.enemies.first(where: { $0.boss != nil }) {
                let x = snapshot.playerPosition.x - boss.position.x
                let y = snapshot.playerPosition.y - boss.position.y
                let angle = atan2(y, x)
                let range = boss.boss == .serpent ? 248.0 : 167
                let correction = max(-0.9, min(0.9, (range - hypot(x, y)) / 80))
                movement = Vector2(x: -sin(angle) * 0.86 + cos(angle) * correction,
                                   y: cos(angle) * 0.86 + sin(angle) * correction)
            } else if let drop = snapshot.pickups.first(where: { $0.kind == .experience }) {
                movement = Vector2(x: drop.position.x - snapshot.playerPosition.x, y: drop.position.y - snapshot.playerPosition.y)
            } else {
                movement = .zero
            }
            battle.step(seconds: frame, movement: movement, dash: evasion?.dash == true,
                        overdrive: snapshot.hud.overdriveProgress >= 1 && snapshot.hud.boss != nil)
        }
        let result = try XCTUnwrap(battle.snapshot.result, "Neon combat did not finish in its test window")
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.map, .neon)
        XCTAssertEqual(result.bossesDefeated, 5)
        XCTAssertEqual(encountered, MapID.neon.data.bosses)
        XCTAssertEqual(telegraphed, Set(MapID.neon.data.bosses))
    }

    private func evasionInput(for snapshot: BattleSnapshot) -> (direction: Vector2, dash: Bool)? {
        let player = BattlePoint(x: snapshot.playerPosition.x, y: snapshot.playerPosition.y)
        let fallback = BattlePoint(x: 1, y: 0)
        if let nearest = snapshot.enemies.lazy.filter({ $0.serpentBody != nil }).map({ actor in
            (actor.radius, player - BattlePoint(x: actor.position.x, y: actor.position.y))
        }).min(by: { $0.1.length < $1.1.length }), nearest.1.length < nearest.0 + 51 {
            return (nearest.1.normalized(or: fallback).vector,
                    nearest.1.length < nearest.0 + 18 && snapshot.dashCharges > 0)
        }
        for cue in snapshot.telegraphs where cue.kind != .support && cue.kind != .brood {
            if cue.isActive {
                guard cue.kind == .acid || cue.kind == .liveRail else { continue }
            } else {
                guard cue.progress >= 0.42 else { continue }
            }
            let exit: BattlePoint
            switch cue.shape {
            case .lane(let start, let end, let width):
                let anchor = BattlePoint(x: start.x, y: start.y)
                let segment = BattlePoint(x: end.x - start.x, y: end.y - start.y)
                let axis = segment.normalized(or: fallback)
                let offset = player - anchor
                let ahead = offset.dot(axis)
                let side = offset.dot(axis.perpendicular)
                guard (-10 ... segment.length + 10).contains(ahead), abs(side) < width / 2 + 19 else { continue }
                exit = axis.perpendicular * (side >= 0 ? 1 : -1)
            case .circle(let center, let radius):
                let offset = player - BattlePoint(x: center.x, y: center.y)
                guard offset.length < radius + 16 else { continue }
                exit = offset.normalized(or: fallback)
            case .ring(let center, let inner, let outer):
                let offset = player - BattlePoint(x: center.x, y: center.y)
                guard ((inner - 12) ... (outer + 12)).contains(offset.length) else { continue }
                exit = offset.normalized(or: fallback) * (offset.length >= (inner + outer) / 2 ? 1 : -1)
            case .safe, .cross, .fan:
                continue
            }
            return (exit.vector, !cue.isActive && cue.progress >= 0.78 && snapshot.dashCharges > 0)
        }
        for shot in snapshot.projectiles where shot.side == .hostile {
            let offset = player - BattlePoint(x: shot.position.x, y: shot.position.y)
            let axis = BattlePoint(angle: shot.heading)
            let ahead = offset.dot(axis)
            let side = offset.dot(axis.perpendicular)
            if ahead > 0, ahead < 45, abs(side) < shot.radius + 16 {
                let exit = axis.perpendicular * (side >= 0 ? 1 : -1)
                return (exit.vector, ahead < 18 && snapshot.dashCharges > 0)
            }
        }
        return nil
    }

    private func encounter(_ boss: BossID, position: BattlePoint, chassis: ChassisBuild? = nil) -> Battle {
        let battle = Battle(map: .neon, seed: 33, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingChassis: chassis)
        let spec = MapID.neon.bossDefinition(boss)
        battle.units = [
            IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 1_000, speed: 0, radius: spec.radius, damage: spec.contactDamage,
                           position: position, health: 1_000, shotCooldown: 0),
        ]
        return battle
    }

    private func addGunner(to battle: Battle, id: Int, owner: Int?) {
        battle.units.append(IskraCore.Unit(id: id, kind: .gunner, boss: nil, maxHealth: 1_000, speed: 0, radius: 12, damage: 0,
                                          position: BattlePoint(x: 790 + Double(id), y: 490), health: 1_000, shotCooldown: 30,
                                          neonWardenOwner: owner))
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.snapshot.hud.elapsed + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }
}
