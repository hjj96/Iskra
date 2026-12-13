import XCTest
@testable import IskraCore

final class CryoCampaignTests: XCTestCase {
    private let frame = 1.0 / 60

    func testCryoRequiresRustVictoryAndHasItsOwnEncounterSchedule() {
        let cryo = MapID.cryo.data
        XCTAssertTrue(cryo.isImplemented)
        XCTAssertEqual(cryo.bosses, [.serpent, .hammer, .warden, .sluice, .arachna])
        XCTAssertEqual(cryo.encounters.map(\.name), ["Ледяной змей", "Ледокол", "Холодный страж", "Полярный затвор", "Снежная матка"])
        XCTAssertEqual(cryo.encounters.map(\.appearsAt), [180, 360, 540, 720, 900])
        var progress = PilotProgress()
        XCTAssertFalse(progress.isUnlocked(.cryo))
        let victory = BattleResult(phase: .victory, map: .rust, robot: .iskra, elapsed: 910,
                                   kills: 400, bossesDefeated: 5, scrap: 99, level: 28)
        XCTAssertTrue(progress.record(victory, runID: UUID()))
        XCTAssertTrue(progress.isUnlocked(.cryo))
    }

    func testCryoventSlowsWalkingAndIceWallsKeepTheirAuthoredFootprint() throws {
        let battle = Battle(map: .cryo, seed: 33, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let vent = try XCTUnwrap(battle.snapshot.hazards.first)
        XCTAssertEqual(vent.kind, .cryovent)
        XCTAssertEqual(vent.position, Vector2(x: 0, y: 178))
        XCTAssertEqual(battle.snapshot.obstacles.count, 6)
        battle.step(seconds: 1, movement: Vector2(y: 1))
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .warning)
        battle.step(seconds: 0.8, movement: .zero)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .active)
        XCTAssertEqual(battle.snapshot.hud.health, 100 - 8 - 1.75 / 60 * 0.5, accuracy: 0.01)
        battle.step(seconds: 0.10, movement: Vector2(x: -1))
        XCTAssertEqual(battle.snapshot.playerPosition.x, -9, accuracy: 1e-8)
        battle.position = BattlePoint(x: 30, y: 139)
        battle.step(seconds: 0.45, movement: Vector2(x: 1))
        XCTAssertEqual(battle.snapshot.playerPosition.x, 59 - 11 - 14 * 0.7, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.playerPosition.y, 139, accuracy: 1e-8)
    }

    func testCryoSectorCanFinishAllFiveDistinctFights() throws {
        let tuning = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: 0.43,
                                         waveIntervalScale: 200, restBetweenBosses: 1)
        let bonuses = PermanentBonuses(upgrades: [.hp: 2, .regen: 3])
        let battle = Battle(map: .cryo, seed: 0x37, configuration: tuning, permanentUpgrades: bonuses)
        var encountered = [BossID]()
        var telegraphed = Set<BossID>()
        var sawClutch = false
        for _ in 0..<12_000 {
            let snapshot = battle.snapshot
            guard snapshot.result == nil else { break }
            if let boss = snapshot.hud.boss, boss != encountered.last { encountered.append(boss) }
            for mark in snapshot.telegraphs {
                switch (snapshot.hud.boss, mark.kind, mark.shape) {
                case (.some(.serpent), .cryoField, .lane): telegraphed.insert(.serpent)
                case (.some(.hammer), .cryoField, .lane): telegraphed.insert(.hammer)
                case (.some(.hammer), .attack, .circle(_, 61)): telegraphed.insert(.hammer)
                case (.some(.warden), .attack, .lane): telegraphed.insert(.warden)
                case (.some(.sluice), .waterBasin, .circle): telegraphed.insert(.sluice)
                case (.some(.arachna), .brood, .circle): telegraphed.insert(.arachna)
                default: break
                }
            }
            if snapshot.enemies.contains(where: { $0.kind == .egg }) { sawClutch = true }
            if let first = snapshot.upgradeChoices.first {
                battle.choose(snapshot.upgradeChoices.first { $0 == .repair || $0 == .arsenal } ?? first)
            }
            let movement: Vector2
            let evasion = evasionInput(for: snapshot)
            if let evasion {
                movement = evasion.direction
            } else if let boss = snapshot.enemies.first(where: { $0.boss != nil }) {
                let delta = snapshot.playerPosition - boss.position
                let radius = hypot(delta.x, delta.y)
                let angle = atan2(delta.y, delta.x)
                let correction = max(-0.9, min(0.9, (170 - radius) / 80))
                movement = Vector2(x: -sin(angle) * 0.86 + cos(angle) * correction,
                                   y: cos(angle) * 0.86 + sin(angle) * correction)
            } else if let drop = snapshot.pickups.first(where: { $0.kind == .experience }) {
                movement = drop.position - snapshot.playerPosition
            } else {
                movement = .zero
            }
            let player = BattlePoint(x: snapshot.playerPosition.x, y: snapshot.playerPosition.y)
            let recenter = player.normalized() * max(0, (player.length - 600) / 110)
            let steer = BattlePoint(x: movement.x, y: movement.y) - recenter
            battle.step(seconds: frame, movement: steer.vector, dash: evasion?.dash == true,
                        overdrive: snapshot.hud.overdriveProgress >= 1 && snapshot.hud.boss != nil)
        }
        let result = try XCTUnwrap(battle.snapshot.result, "Cryo combat did not finish in its test window")
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.map, .cryo)
        XCTAssertEqual(result.bossesDefeated, 5)
        XCTAssertEqual(encountered, MapID.cryo.data.bosses)
        XCTAssertEqual(telegraphed, Set(MapID.cryo.data.bosses))
        XCTAssertTrue(sawClutch)
    }

    private func evasionInput(for snapshot: BattleSnapshot) -> (direction: Vector2, dash: Bool)? {
        let player = BattlePoint(x: snapshot.playerPosition.x, y: snapshot.playerPosition.y)
        let fallback = BattlePoint(x: 1, y: 0)
        for cue in snapshot.telegraphs where cue.kind != .brood && cue.kind != .support {
            guard cue.progress >= 0.36, !cue.isActive || cue.kind == .acid else { continue }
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
                exit = offset.normalized(or: fallback) * (offset.length > (inner + outer) / 2 ? 1 : -1)
            case .safe, .cross, .fan:
                continue
            }
            return (exit.vector, cue.progress >= 0.72 && snapshot.hud.dashProgress >= 1)
        }
        return nil
    }

    func testIcebreakerLocksASkidAndUsesAnImpactCircleWhenBlocked() throws {
        let boss = BattlePoint(x: -13, y: 120)
        let player = BattlePoint(x: 125, y: 120)
        let clear = try XCTUnwrap(CryoCombat.plan(.hammer, from: boss, toward: player, phase: 3,
                                                  chargeReach: { $0 }, blocked: { _, _ in false }))
        let track = try XCTUnwrap(clear.beats.first?.first)
        guard case .lane(let start, let end, let width) = track.shape else {
            return XCTFail("Icebreaker should capture a lane when there is room to slide")
        }
        XCTAssertEqual(start, boss)
        XCTAssertEqual(width, 92)
        XCTAssertEqual(end.x - start.x, 205, accuracy: 1e-8)
        XCTAssertEqual(clear.slide, 205)
        XCTAssertEqual(clear.impactDuration, 0.50)
        XCTAssertEqual(try XCTUnwrap(track.field?.duration), 1.84, accuracy: 1e-8)

        let obstructed = try XCTUnwrap(CryoCombat.plan(.hammer, from: boss, toward: player, phase: 3,
                                                      chargeReach: { _ in 28 }, blocked: { _, _ in false }))
        XCTAssertEqual(obstructed.slide, 0)
        guard case .circle(let center, let radius) = obstructed.beats[0][0].shape else {
            return XCTFail("A blocked Icebreaker should threaten the area around its body")
        }
        XCTAssertEqual(center, boss)
        XCTAssertEqual(radius, 61)
        let cue = BossAttackReadability.instruction(on: .cryo, boss: .hammer, beat: 0,
                                                   marks: obstructed.beats[0], tethered: false, sweeping: false)
        XCTAssertEqual(cue.title, "Удар об лёд")
        XCTAssertEqual(cue.hint, "Отойдите от корпуса перед ударом")
    }

    func testIceSerpentWarnsForEachPhaseThreeFootprint() throws {
        let plan = try XCTUnwrap(CryoCombat.plan(.serpent, from: BattlePoint(x: -160, y: 0), toward: .zero, phase: 3,
                                                 chargeReach: { $0 }, blocked: { _, _ in false }))
        let cues = plan.beats.enumerated().map { beat, marks in
            BossAttackReadability.instruction(on: .cryo, boss: .serpent, beat: beat, marks: marks,
                                             tethered: false, sweeping: false)
        }
        XCTAssertEqual(cues.map(\.title), [nil, "Удар по средней полосе", "Треск льда"])
        XCTAssertEqual(cues.last?.hint, "Покиньте круг до удара")
    }

    func testColdWardenGuardsItsFrontAndShieldbearerProtectsOnlyOtherUnits() throws {
        let battle = encounter(.warden)
        battle.step(seconds: frame, movement: .zero)
        let boss = try XCTUnwrap(battle.units.firstIndex { $0.boss == .warden })
        XCTAssertTrue(battle.snapshot.enemies[boss].isGuarded)
        let initial = battle.units[boss].health
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertEqual(battle.units[boss].health, initial - 54, accuracy: 1e-8)
        battle.position = BattlePoint(x: 320, y: 0)
        battle.damageUnit(at: boss, amount: 100)
        XCTAssertEqual(battle.units[boss].health, initial - 154, accuracy: 1e-8)

        battle.units = [
            IskraCore.Unit(id: 1, kind: .skitter, boss: nil, maxHealth: 100, speed: 0, radius: 9, damage: 0,
                           position: .zero, health: 100, shotCooldown: 10),
            IskraCore.Unit(id: 2, kind: .shielder, boss: nil, maxHealth: 100, speed: 0, radius: 14, damage: 0,
                           position: BattlePoint(x: 80, y: 0), health: 100, shotCooldown: 10),
        ]
        battle.moveUnits(frame)
        XCTAssertTrue(battle.snapshot.enemies[0].isGuarded)
        battle.damageUnit(at: 0, amount: 20)
        battle.damageUnit(at: 1, amount: 20)
        XCTAssertEqual(battle.units.map(\.health), [90, 80])
    }

    func testBroodCanHatchOrExtendTheMatriarchsWeakSpot() throws {
        let destroyed = encounter(.arachna)
        let unbroken = encounter(.arachna, health: 600)
        for battle in [destroyed, unbroken] {
            advance(battle, until: 1.28)
            XCTAssertEqual(battle.snapshot.enemies.filter { $0.kind == .egg }.count, 2)
            XCTAssertEqual(battle.snapshot.bossPose?.arachnaAction, .brood)
        }
        for index in destroyed.units.indices where destroyed.units[index].kind == .egg {
            destroyed.damageUnit(at: index, amount: 200)
        }
        advance(destroyed, until: 4.45)
        XCTAssertTrue(destroyed.snapshot.hud.bossVulnerable)
        XCTAssertEqual(destroyed.snapshot.bossPose?.variant, .strike)
        XCTAssertEqual(destroyed.snapshot.bossPose?.arachnaAction, .strike)
        let opened = try XCTUnwrap(destroyed.units.firstIndex { $0.boss == .arachna })
        let health = destroyed.units[opened].health
        destroyed.damageUnit(at: opened, amount: 10)
        XCTAssertEqual(destroyed.units[opened].health, health - 14.9, accuracy: 1e-8)
        XCTAssertFalse(destroyed.snapshot.enemies.contains { $0.kind == .mini || $0.kind == .charger })

        // Keep the emitted hatchlings out of range of the automatic blaster.
        unbroken.position = BattlePoint(x: 540, y: 450)
        advance(unbroken, until: 4.45)
        XCTAssertFalse(unbroken.snapshot.hud.bossVulnerable)
        XCTAssertFalse(unbroken.snapshot.enemies.contains { $0.kind == .egg })
        XCTAssertEqual(unbroken.snapshot.enemies.filter { $0.kind == .charger }.count, 1)
        XCTAssertEqual(unbroken.snapshot.enemies.filter { $0.kind == .mini }.count, 2)
    }

    private func encounter(_ boss: BossID, health: Double = 1_000) -> Battle {
        let battle = Battle(map: .cryo, seed: 33, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        battle.units = [
            IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 1_000, speed: 0, radius: 36, damage: 18,
                           position: BattlePoint(x: 160, y: 0), health: health, shotCooldown: 0),
        ]
        return battle
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.snapshot.hud.elapsed + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }
}

private extension Vector2 {
    static func - (left: Self, right: Self) -> Self {
        Self(x: left.x - right.x, y: left.y - right.y)
    }
}
