import XCTest
@testable import IskraCore

final class OrbitCampaignTests: XCTestCase {
    private let frame = 1.0 / 60

    func testAirlockWarnsThenPullsThePilotAndVentsAnEnemy() throws {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let first = try XCTUnwrap(battle.snapshot.hazards.first)
        XCTAssertEqual(first.kind, .airlock)
        XCTAssertEqual(first.radius, 150)
        XCTAssertEqual(first.innerRadius, 30)
        XCTAssertEqual(first.position, Vector2(x: 0, y: 195))
        XCTAssertEqual(battle.snapshot.obstacles.count, 6)
        battle.position = BattlePoint(x: 0, y: 100)
        battle.units = [
            IskraCore.Unit(id: 1, kind: .skitter, boss: nil, maxHealth: 1_000, speed: 0, radius: 9, damage: 0,
                           position: BattlePoint(x: 45, y: 195), health: 1_000, shotCooldown: 10),
        ]
        advance(battle, until: 1.0)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .warning)
        XCTAssertEqual(battle.snapshot.playerPosition.y, 100, accuracy: 1e-8)
        XCTAssertTrue(battle.snapshot.enemies.contains { $0.id == 1 })
        advance(battle, until: 1.85)
        XCTAssertEqual(battle.snapshot.hazards.first?.phase, .active)
        XCTAssertGreaterThan(battle.snapshot.playerPosition.y, 120)
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.id == 1 })
        battle.position = BattlePoint(x: 0, y: 194)
        let before = battle.snapshot.hud.health
        battle.step(seconds: frame, movement: .zero)
        XCTAssertLessThan(battle.snapshot.hud.health, before)
    }

    func testDestroyingTheSaucerInterruptsItsThreeLaneRaid() throws {
        let battle = encounter(.hive)
        advance(battle, until: 2.60)
        let lanes = battle.snapshot.telegraphs.filter { $0.kind == .airRaid }
        let widths = lanes.compactMap { mark -> Double? in
            guard case .lane(_, _, let width) = mark.shape else { return nil }
            return width
        }
        XCTAssertEqual(widths.sorted(), [26, 26, 44])
        XCTAssertFalse(lanes.contains(where: \.isActive))
        let leader = try XCTUnwrap(battle.units.firstIndex { $0.kind == .saucer })
        battle.damageUnit(at: leader, amount: 1_000)
        advance(battle, until: 2.67)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .airRaid })
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.kind == .saucer })
        XCTAssertTrue(battle.snapshot.enemies.contains { $0.kind == .wingdrone })
        XCTAssertTrue(battle.snapshot.enemies.filter { $0.kind == .wingdrone }.allSatisfy { $0.airRaidPose == nil })
    }

    func testDestroyedFormationDropsOneCollectibleLeaderBounty() throws {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let start = BattlePoint(x: -300, y: 0)
        _ = try XCTUnwrap(battle.startOrbitRaid(from: start, direction: BattlePoint(x: 1, y: 0), passes: 1))
        let startingScrap = battle.snapshot.hud.scrap
        for index in battle.units.indices { battle.damageUnit(at: index, amount: 1_000) }
        battle.moveUnits(frame)
        XCTAssertNil(battle.orbitRaid)

        battle.reapDestroyedUnits()
        battle.reapDestroyedUnits()
        let bounties = battle.loot.filter { $0.kind == .scrap && $0.value == 5 }
        XCTAssertEqual(bounties.map(\.position), [start])
        XCTAssertEqual(bounties.map(\.sectorScaledScrap), [true])
        XCTAssertEqual(battle.snapshot.hud.scrap, startingScrap)

        battle.position = start - BattlePoint(x: Battle.playerRadius + 5, y: 0)
        battle.gatherLoot(frame)
        XCTAssertEqual(battle.snapshot.hud.scrap, startingScrap + CampaignRewards.supplyScrap(5, on: .orbit, bonus: 0))
        XCTAssertFalse(battle.loot.contains { $0.kind == .scrap && $0.value == 5 })
    }

    func testDestroyedWingAndRetreatingLeaderDoNotDropTheLeaderBounty() throws {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000))
        let leader = try XCTUnwrap(battle.startOrbitRaid(from: BattlePoint(x: -300, y: 0),
                                                        direction: BattlePoint(x: 1, y: 0), passes: 1))
        let wing = try XCTUnwrap(battle.units.firstIndex { $0.kind == .wingdrone })
        battle.damageUnit(at: wing, amount: 1_000)
        battle.reapDestroyedUnits()
        XCTAssertFalse(battle.loot.contains { $0.kind == .scrap && $0.value == 5 })

        var raid = try XCTUnwrap(battle.orbitRaid)
        raid.begin(.retreat, duration: frame)
        battle.orbitRaid = raid
        battle.moveUnits(frame)
        battle.reapDestroyedUnits()
        XCTAssertFalse(battle.units.contains { $0.id == leader })
        XCTAssertFalse(battle.loot.contains { $0.kind == .scrap && $0.value == 5 })
    }

    func testDockkeeperShuttersBlockMovementAcrossTheirMarkedFootprint() {
        let battle = encounter(.dockkeeper)
        advance(battle, until: 1.42)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .shutter && $0.isActive })
        battle.position = BattlePoint(x: 0, y: 30)
        battle.step(seconds: 0.15, movement: Vector2(y: 1))
        XCTAssertEqual(battle.snapshot.playerPosition.y, 68 - 17 - 14 * 0.7, accuracy: 1e-8)
        XCTAssertEqual(battle.snapshot.hud.health, battle.snapshot.hud.maxHealth)
    }

    func testInterceptorMovesDownItsLaneBeforeMakingContact() throws {
        let battle = encounter(.reaper, at: BattlePoint(x: -190, y: -72))
        battle.position = BattlePoint(x: 0, y: -72)
        advance(battle, until: 1.42)
        let early = battle.snapshot
        XCTAssertEqual(early.bossPose?.stage, .active)
        XCTAssertEqual(early.hud.health, early.hud.maxHealth)
        let position = try XCTUnwrap(early.enemies.first { $0.boss == .reaper }).position
        XCTAssertGreaterThan(position.x, -190)
        XCTAssertLessThan(position.x, -80)
        advance(battle, until: 1.68)
        XCTAssertLessThan(battle.snapshot.hud.health, early.hud.health)
    }

    func testWardenPortsDrainChargeImpairMovementAndRemoveADash() throws {
        let battle = encounter(.warden, bonuses: PermanentBonuses(upgrades: [.od: 2]))
        advance(battle, until: 1.34)
        XCTAssertLessThan(battle.snapshot.hud.overdriveProgress, 0.34)
        XCTAssertEqual(battle.snapshot.dashCharges, 1)
        advance(battle, until: 2.20)
        let warning = try XCTUnwrap(battle.snapshot.telegraphs.first)
        guard case .lane(let start, let end, _) = warning.shape else {
            return XCTFail("The drive port should mark a lane before applying the slow")
        }
        let laneX = (start.x + end.x) / 2
        battle.position = BattlePoint(x: laneX, y: (start.y + end.y) / 2)
        advance(battle, until: 2.61)
        battle.step(seconds: 0.10, movement: Vector2(x: -1))
        XCTAssertEqual(battle.snapshot.playerPosition.x, laneX - 9, accuracy: 1e-8)
        battle.position = .zero
        advance(battle, until: 3.92)
        XCTAssertEqual(battle.snapshot.dashCharges, 0)
    }

    func testEveryStationBossUsesAnOrdinaryMoveBetweenSignatures() {
        let encounters: [(BossID, String, BattleTelegraphKind?)] = [
            (.hive, "Спираль", .hiveFire),
            (.arachna, "Выброс паутины", .web),
            (.dockkeeper, "Сборочные створки", nil),
            (.reaper, "Косы-бумеранги", .attack),
            (.warden, "Серия разрядов", .attack),
        ]
        for (boss, title, kind) in encounters {
            let battle = encounter(boss, bonuses: PermanentBonuses(upgrades: [.hp: 4, .regen: 3]))
            var sawSignatureOpening = false
            for _ in 0..<900 {
                battle.step(seconds: frame, movement: .zero)
                let snapshot = battle.snapshot
                if snapshot.hud.bossCue?.title == title {
                    XCTAssertTrue(sawSignatureOpening, "\(boss) used its ordinary move before the signature")
                    if let kind {
                        XCTAssertTrue(snapshot.telegraphs.contains { $0.kind == kind }, boss.rawValue)
                    } else {
                        XCTAssertEqual(snapshot.dockkeeperShutters?.lanes.map(\.state), [.warning, .open])
                    }
                    if boss == .arachna { XCTAssertEqual(snapshot.webGlobFlights.count, 3) }
                    break
                }
                sawSignatureOpening = sawSignatureOpening || snapshot.hud.bossVulnerable
            }
            XCTAssertEqual(battle.snapshot.hud.bossCue?.title, title, boss.rawValue)
        }
    }

    func testHiveUsesOrbitSignatureCooldownAndAddsAChargeInPhaseThree() {
        var cycle = CampaignBossCycle(actorID: 1, boss: .hive, phase: 3, map: .orbit)
        XCTAssertEqual(cycle.advance(1, phase: 3, active: nil, distance: 170, enraged: false, startAllowed: true), .signature)
        XCTAssertEqual(cycle.signatureTime, MapID.orbit.bossDefinition(.hive).attackCooldown)
        XCTAssertNil(cycle.advance(3, phase: 3, active: .signature, distance: 170, enraged: false, startAllowed: true))
        XCTAssertEqual(cycle.baseTime, 2.5)

        let order: [RustBossMove] = [.hiveSpiral, .hiveBays, .hiveRing, .hiveCharge, .hiveVolley]
        for (index, move) in order.enumerated() {
            XCTAssertEqual(cycle.advance(3.2, phase: 3, active: nil, distance: 400, enraged: false, startAllowed: true),
                           .hive(move, turn: (index + 1) % order.count))
            let remaining = cycle.baseTime
            XCTAssertNil(cycle.advance(0.5, phase: 3, active: .hive(move), distance: 400, enraged: false, startAllowed: true))
            XCTAssertEqual(cycle.baseTime, move == .hiveBays ? remaining : remaining - 0.5, accuracy: 1e-8)
        }
    }

    func testOrdinaryHiveSpiralDoesNotLaunchTheSignatureAirRaid() {
        let battle = encounter(.hive)
        battle.position = BattlePoint(x: 240, y: 0)
        advance(battle, until: 3.2)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Спираль")
        XCTAssertEqual(battle.snapshot.hud.bossCue?.stage, .active)
        XCTAssertTrue(battle.snapshot.projectiles.contains { $0.hostileVisual == .hiveShell })
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.kind == .saucer })
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .airRaid })
    }

    func testHiveSpiralApproachesCoastsAndBacksAwayWhileFiring() throws {
        let speed = MapID.orbit.bossDefinition(.hive).moveSpeed
        let battle = encounter(.hive, speed: speed)
        battle.position = BattlePoint(x: 700, y: 0)
        let wind = advance(battle, frames: 240) { $0.bossPose?.variant == .hiveSpiral }
        XCTAssertEqual(wind.bossPose?.stage, .wind)
        let warning = try XCTUnwrap(wind.telegraphs.first { $0.kind == .hiveFire })
        guard case .lane(let start, let finish, _) = warning.shape else { return XCTFail("Expected a starter ray") }
        XCTAssertEqual(atan2(finish.y - start.y, finish.x - start.x), -0.45, accuracy: 1e-8)

        let active = advance(battle, frames: 60) { $0.bossPose?.stage == .active }
        XCTAssertEqual(active.bossPose?.variant, .hiveSpiral)
        XCTAssertFalse(active.telegraphs.contains { $0.kind == .hiveFire })
        let initialPosition = battle.units[0].position
        let initialRotation = try XCTUnwrap(active.orbitHiveRotation)
        battle.position = initialPosition + BattlePoint(x: 400, y: 0)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.units[0].position.x - initialPosition.x, speed * frame, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(battle.snapshot.orbitHiveRotation) - initialRotation, 2.2 * frame, accuracy: 1e-8)
        let shell = try XCTUnwrap(battle.snapshot.projectiles.first { $0.hostileVisual == .hiveShell })
        XCTAssertEqual(shell.heading, -0.45, accuracy: 1e-8)

        var position = battle.units[0].position
        battle.position = position + BattlePoint(x: 150, y: 0)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.units[0].position.x - position.x, speed * 0.95 * frame, accuracy: 1e-8)
        position = battle.units[0].position
        battle.position = position + BattlePoint(x: 85, y: 0)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.units[0].position.x - position.x, -speed * 0.5 * frame, accuracy: 1e-8)
    }

    func testOrdinaryHiveHatchesHoldTheirSixMarkedMouthsAndLaunchFromAlternatingBays() throws {
        let battle = encounter(.hive)
        battle.position = BattlePoint(x: 700, y: 0)
        let unseal = advance(battle, frames: 600) { $0.bossPose?.variant == .hiveHatches }
        XCTAssertEqual(unseal.bossPose?.stage, .wind)
        XCTAssertFalse(unseal.hud.bossVulnerable)
        let rotor = try XCTUnwrap(unseal.orbitHiveRotation)
        let bossPosition = battle.units[0].position
        let expected = [0, 3, 1, 4, 2, 5].map { bay in
            bossPosition + BattlePoint(angle: .pi + rotor + Double(bay) * .pi / 3) * (31 * 1.45)
        }
        let markedPositions = unseal.telegraphs.filter { $0.kind == .hiveHatch }.compactMap { mark -> BattlePoint? in
            guard case .lane(let start, _, _) = mark.shape else { return nil }
            return BattlePoint(x: start.x, y: start.y)
        }
        XCTAssertEqual(markedPositions.count, 6)
        for (marked, origin) in zip(markedPositions, expected) { XCTAssertEqual((marked - origin).length, 0, accuracy: 1e-8) }

        let open = advance(battle, frames: 45) { $0.hud.bossVulnerable }
        XCTAssertEqual(open.bossPose?.stage, .active)
        XCTAssertEqual(open.orbitHiveRotation, rotor)
        XCTAssertFalse(open.telegraphs.contains { $0.kind == .hiveHatch })
        let opening = try XCTUnwrap(open.visualEvents.first { $0.kind == .hiveBayOpened })
        XCTAssertEqual(opening.heading, rotor)
        XCTAssertFalse(open.enemies.contains { $0.kind == .wingdrone })
        for slot in 0..<4 {
            let wave = advance(battle, frames: 15) { $0.enemies.filter { $0.kind == .wingdrone }.count > slot }
            let drone = try XCTUnwrap(wave.enemies.filter { $0.kind == .wingdrone }.last)
            let origin = expected[slot]
            XCTAssertEqual(hypot(drone.position.x - origin.x, drone.position.y - origin.y), 0, accuracy: 1e-8)
            let launch = try XCTUnwrap(wave.visualEvents.last { $0.kind == .hiveBayLaunch })
            XCTAssertEqual(launch.position, drone.position)
            XCTAssertEqual(launch.time - opening.time, 0.14 + 0.18 * Double(slot), accuracy: frame + 1e-8)
            XCTAssertEqual(wave.orbitHiveRotation, rotor)
        }
        let seal = advance(battle, frames: 60) { $0.bossPose?.stage == .recover }
        XCTAssertEqual(seal.bossPose?.variant, .hiveHatches)
        XCTAssertEqual(seal.orbitHiveRotation, rotor)
        XCTAssertFalse(seal.hud.bossVulnerable)
        XCTAssertNil(battle.orbitRaid)
    }

    func testPhaseThreeHangarSignatureLaunchesAtItsBeaconsAndKeepsItsSaucerFormation() throws {
        let battle = encounter(.hive, at: BattlePoint(x: -260, y: -50))
        battle.position = BattlePoint(x: 0, y: -50)
        battle.units[0].health *= 0.25
        let wind = advance(battle, frames: 125) { $0.bossPose?.variant == .launch }
        XCTAssertEqual(wind.bossPose?.stage, .wind)
        let raid = try XCTUnwrap(battle.orbitRaid)
        XCTAssertEqual(raid.maxPasses, 2)
        let marks = wind.telegraphs.filter { $0.kind == .support }.compactMap { mark -> Vector2? in
            guard case .circle(let center, _) = mark.shape else { return nil }
            return center
        }
        XCTAssertEqual(marks.count, 2)
        XCTAssertTrue(marks.allSatisfy { abs($0.x - (-260 + 260 * 0.34)) < 1e-8 && abs(abs($0.y + 50) - 84) < 1e-8 })
        let ids = Set(wind.enemies.map(\.id))
        let launched = advance(battle, frames: 60) { $0.enemies.filter { $0.kind == .wingdrone && !ids.contains($0.id) }.count == 2 }
        XCTAssertEqual(launched.enemies.filter { $0.kind == .wingdrone && !ids.contains($0.id) }.map(\.position), marks)
        XCTAssertFalse(launched.visualEvents.contains { $0.kind == .hiveBayOpened || $0.kind == .hiveBayLaunch })
    }

    func testHiveDoubleVolleyWarnsEachSeededShellInBothRounds() throws {
        let battle = encounter(.hive, bonuses: PermanentBonuses(upgrades: [.hp: 4, .regen: 3]))
        battle.position = BattlePoint(x: 700, y: 0)
        let first = advance(battle, frames: 1_200) { $0.hud.bossCue?.title == "Круговой залп" }
        XCTAssertEqual(first.bossPose?.variant, .hiveVolley)
        let firstDirections = volleyDirections(in: first)
        let firstShots = hiveShellIDs(in: first)
        let released = advance(battle, frames: 45) { hiveShellIDs(in: $0).subtracting(firstShots).count >= 18 }
        assertVolleyReleased(released, excluding: firstShots, along: firstDirections)

        let second = advance(battle, frames: 10) { $0.hud.bossCue?.beat == 2 }
        XCTAssertEqual(second.bossPose?.variant, .hiveVolley)
        let secondDirections = volleyDirections(in: second)
        let firstRay = try XCTUnwrap(firstDirections.first)
        XCTAssertFalse(secondDirections.contains { ($0 - firstRay).length < 1e-8 })
        let secondShots = hiveShellIDs(in: second)
        let releasedAgain = advance(battle, frames: 45) { hiveShellIDs(in: $0).subtracting(secondShots).count >= 18 }
        assertVolleyReleased(releasedAgain, excluding: secondShots, along: secondDirections)
    }

    private func volleyDirections(in snapshot: BattleSnapshot) -> [BattlePoint] {
        let marks = snapshot.telegraphs.filter { $0.kind == .hiveFire }
        XCTAssertEqual(marks.count, 18)
        return marks.compactMap { mark in
            guard case .lane(let start, let finish, let width) = mark.shape else {
                XCTFail("Expected individual volley rays")
                return nil
            }
            let ray = BattlePoint(x: finish.x - start.x, y: finish.y - start.y)
            XCTAssertEqual(width, 1.45)
            XCTAssertEqual(ray.length, 9, accuracy: 1e-8)
            return ray.normalized()
        }
    }

    private func hiveShellIDs(in snapshot: BattleSnapshot) -> Set<Int> {
        Set(snapshot.projectiles.filter { $0.hostileVisual == .hiveShell }.map(\.id))
    }

    private func assertVolleyReleased(_ snapshot: BattleSnapshot, excluding existing: Set<Int>, along directions: [BattlePoint]) {
        let shots = snapshot.projectiles.filter { $0.hostileVisual == .hiveShell && !existing.contains($0.id) }
        XCTAssertEqual(shots.count, directions.count)
        for (shot, direction) in zip(shots, directions) {
            XCTAssertEqual((BattlePoint(angle: shot.heading) - direction).length, 0, accuracy: 1e-8)
        }
    }

    func testOrdinaryWardenVolleyDamagesWithoutDrainingOverdrive() throws {
        let battle = encounter(.warden, bonuses: PermanentBonuses(upgrades: [.hp: 4, .od: 2]))
        for _ in 0..<700 {
            if battle.snapshot.hud.bossCue?.title == "Серия разрядов" { break }
            battle.step(seconds: frame, movement: .zero)
        }
        let before = battle.snapshot.hud
        XCTAssertEqual(before.bossCue?.stage, .wind)
        XCTAssertGreaterThan(before.overdriveProgress, 0.1)
        advance(battle, until: before.elapsed + 1.05)
        XCTAssertLessThan(battle.snapshot.hud.health, before.health)
        XCTAssertGreaterThanOrEqual(battle.snapshot.hud.overdriveProgress, before.overdriveProgress)
    }

    func testOrbitClearsItsFiveDistinctFightsAfterNeonVictory() throws {
        let map = MapID.orbit.data
        XCTAssertTrue(map.isImplemented)
        XCTAssertEqual(map.bosses, [.hive, .arachna, .dockkeeper, .reaper, .warden])
        XCTAssertEqual(map.encounters.map(\.appearsAt), [180, 360, 540, 720, 900])
        var progress = PilotProgress()
        for sector in [MapID.rust, .cryo, .neon] {
            let win = BattleResult(phase: .victory, map: sector, robot: .iskra, elapsed: 973,
                                   kills: 565, bossesDefeated: 5, scrap: 280, level: 29)
            XCTAssertTrue(progress.record(win, runID: UUID()))
            XCTAssertEqual(progress.isUnlocked(.orbit), sector == .neon)
        }
        let bonuses = PermanentBonuses(upgrades: [.hp: 4, .regen: 3])
        let configuration = BattleConfiguration(bossTimeScale: 0.015, bossHealthScale: 0.54,
                                                waveIntervalScale: 250, restBetweenBosses: 1)
        let battle = Battle(map: .orbit, seed: 0x21, configuration: configuration, permanentUpgrades: bonuses)
        var encounters = [BossID]()
        var cues = Set<BossID>()
        for _ in 0..<13_000 {
            let snapshot = battle.snapshot
            if snapshot.result != nil { break }
            if let boss = snapshot.hud.boss, boss != encounters.last { encounters.append(boss) }
            for mark in snapshot.telegraphs {
                switch (snapshot.hud.boss, mark.kind, mark.shape) {
                case (.some(.hive), .airRaid, .lane): cues.insert(.hive)
                case (.some(.arachna), .gravityWell, .circle): cues.insert(.arachna)
                case (.some(.dockkeeper), .shutter, .lane): cues.insert(.dockkeeper)
                case (.some(.reaper), .attack, .lane): cues.insert(.reaper)
                case (.some(.warden), .attack, .circle): cues.insert(.warden)
                default: break
                }
            }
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
        let result = try XCTUnwrap(battle.snapshot.result, "Orbit combat did not finish in its test window")
        XCTAssertEqual(result.phase, .victory)
        XCTAssertEqual(result.map, .orbit)
        XCTAssertEqual(result.bossesDefeated, 5)
        XCTAssertEqual(encounters, map.bosses)
        XCTAssertEqual(cues, Set(map.bosses))
    }

    private func encounter(_ boss: BossID, at position: BattlePoint = BattlePoint(x: -170, y: 0), speed: Double = 0,
                           bonuses: PermanentBonuses = .init()) -> Battle {
        let battle = Battle(map: .orbit, seed: 35, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            permanentUpgrades: bonuses)
        let spec = MapID.orbit.bossDefinition(boss)
        battle.units = [
            IskraCore.Unit(id: 1, kind: nil, boss: boss, maxHealth: 1_000, speed: speed, radius: spec.radius, damage: spec.contactDamage,
                           position: position, health: 1_000, shotCooldown: 0),
        ]
        return battle
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.snapshot.hud.elapsed + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }

    private func advance(_ battle: Battle, frames: Int, until condition: (BattleSnapshot) -> Bool) -> BattleSnapshot {
        for _ in 0..<frames {
            let snapshot = battle.snapshot
            if condition(snapshot) { return snapshot }
            battle.step(seconds: frame, movement: .zero)
        }
        return battle.snapshot
    }
}
