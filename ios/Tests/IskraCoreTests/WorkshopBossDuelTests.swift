import XCTest
@testable import IskraCore

final class WorkshopBossDuelTests: XCTestCase {
    private struct MissingDuelFrame: Error {}

    func testTwinsHaveTwoTargetableBodiesAndOneResult() throws {
        let battle = duel(.twins)
        let start = battle.snapshot
        XCTAssertEqual(start.enemies.compactMap { $0.workshopBoss?.role }, [.twinLeader, .twinPartner])
        XCTAssertEqual(start.hud.boss, .twins)
        XCTAssertEqual(start.hud.bossHealth, 1)
        XCTAssertTrue(start.hazards.isEmpty)
        XCTAssertTrue(start.obstacles.isEmpty)
        let partner = try XCTUnwrap(battle.units.firstIndex { $0.workshopPartnerOf != nil })
        XCTAssertTrue(battle.units[partner].isBossActor)
        XCTAssertTrue(battle.damageUnit(at: partner, amount: 125))
        XCTAssertEqual(battle.snapshot.enemies.map(\.health), [395, 395])
        XCTAssertTrue(battle.damageUnit(at: partner, amount: 10_000))

        battle.step(seconds: 1.0 / 60, movement: .zero)
        let finished = battle.snapshot
        let result = try XCTUnwrap(finished.result)
        XCTAssertTrue(result.isVictory)
        XCTAssertTrue(result.isPractice)
        XCTAssertEqual(result.bossesDefeated, 1)
        XCTAssertEqual(result.scrap, 0)
        XCTAssertTrue(finished.enemies.isEmpty)
        XCTAssertFalse(finished.telegraphs.contains { $0.kind == .twinFlame || $0.kind == .twinCryo })
        let leader = try XCTUnwrap(start.enemies.first { $0.workshopBoss?.role == .twinLeader })
        let second = try XCTUnwrap(start.enemies.first { $0.workshopBoss?.role == .twinPartner })
        let breaks = finished.visualEvents.filter { $0.kind == .bossBreak }
        XCTAssertEqual(breaks.map(\.bossBreak), [BossBreakPresentation(actorID: leader.id, boss: .twins, parentID: nil),
                                                BossBreakPresentation(actorID: second.id, boss: .twins, parentID: leader.id)])
        XCTAssertTrue(breaks.allSatisfy { $0.time == finished.visualTime })
    }

    func testTwinWeaponsUseTheMountedMuzzlesAndOpenTogether() throws {
        let battle = duel(.twins)
        let first = try nextWarning(in: battle, kind: .twinFlame)
        let leader = try actor(.twinLeader, in: battle)
        let partner = try actor(.twinPartner, in: battle)
        guard case .fan(let origin, let end, let near, let far) = first.shape else {
            return XCTFail("Expected a widening flame")
        }
        XCTAssertGreaterThan(far, near * 4)
        XCTAssertLessThan(distance(origin, muzzle(of: .flame, on: leader)), 1e-8)
        XCTAssertEqual(leader.workshopBoss?.stage, .wind)
        XCTAssertNil(partner.workshopBoss?.stage)

        battle.position = (point(origin) + point(end)) * 0.5
        let health = battle.snapshot.hud.health
        battle.step(seconds: 0.17, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.health, health)
        try advance(battle) { snapshot in
            snapshot.telegraphs.contains { $0.id == first.id && $0.isActive && $0.progress > 0.96 }
        }
        let firing = try XCTUnwrap(battle.snapshot.telegraphs.first { $0.id == first.id })
        XCTAssertEqual(firing.shape, first.shape)
        XCTAssertEqual(try actor(.twinLeader, in: battle).position, leader.position)
        XCTAssertEqual(try actor(.twinPartner, in: battle).position, partner.position)
        XCTAssertEqual(health - battle.snapshot.hud.health, BossID.twins.data.contactDamage, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.hud.playerChilled)

        // The second gun can aim at the new position until its own warning becomes visible.
        let secondTarget = BattlePoint(x: 96, y: -59)
        battle.position = secondTarget
        let second = try nextWarning(in: battle, kind: .twinCryo)
        let aimedPartner = try actor(.twinPartner, in: battle)
        guard case .lane(let rayOrigin, let rayEnd, let rayWidth) = second.shape else {
            return XCTFail("Expected a narrow cryo ray")
        }
        XCTAssertLessThan(rayWidth, far / 2)
        XCTAssertGreaterThan(distance(rayOrigin, rayEnd), distance(origin, end))
        XCTAssertLessThan(distance(rayOrigin, muzzle(of: .cryo, on: aimedPartner)), 1e-8)
        let rayAxis = (point(rayEnd) - point(rayOrigin)).normalized()
        XCTAssertEqual((secondTarget - point(rayOrigin)).dot(rayAxis.perpendicular), 0, accuracy: 1e-8)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)

        battle.position = BattlePoint(x: -235, y: -195)
        try advance(battle) { $0.telegraphs.contains { $0.id == second.id && $0.isActive } }
        XCTAssertEqual(battle.snapshot.telegraphs.first { $0.id == second.id }?.shape, second.shape)
        try advance(battle) { $0.hud.bossVulnerable }
        XCTAssertTrue(try actor(.twinLeader, in: battle).isVulnerable)
        XCTAssertTrue(try actor(.twinPartner, in: battle).isVulnerable)
        XCTAssertEqual(health - battle.snapshot.hud.health, BossID.twins.data.contactDamage, accuracy: 1e-8)
    }

    func testCryoStartsPhaseTwoAndChillsOnlyOnContact() throws {
        let battle = duel(.twins)
        battle.units[0].health *= 0.50
        let first = try nextWarning(in: battle, kind: .twinCryo)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 2)
        XCTAssertEqual(try actor(.twinPartner, in: battle).workshopBoss?.stage, .wind)
        XCTAssertNil(try actor(.twinLeader, in: battle).workshopBoss?.stage)
        guard case .lane(let start, let end, _) = first.shape else { return XCTFail("Expected a cryo ray") }
        battle.position = (point(start) + point(end)) * 0.5
        let health = battle.snapshot.hud.health
        battle.step(seconds: 0.20, movement: .zero)
        XCTAssertEqual(battle.snapshot.hud.health, health)
        XCTAssertFalse(battle.snapshot.hud.playerChilled)
        try advance(battle) { $0.hud.playerChilled }
        XCTAssertEqual(health - battle.snapshot.hud.health,
                       BossID.twins.data.contactDamage * 0.7 * 1.15, accuracy: 1e-8)
        let safePosition = BattlePoint(x: -235, y: -195)
        let stride = Vector2(x: 1, y: 0)
        battle.position = safePosition
        battle.step(seconds: 0.10, movement: stride)
        let chilledStep = battle.position.x - safePosition.x

        let followup = try nextWarning(in: battle, kind: .twinFlame)
        XCTAssertNotEqual(followup.id, first.id)
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.id == first.id && $0.isActive })
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.isActive }.count, 1)
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        battle.position = safePosition
        try advance(battle) { !$0.hud.playerChilled }
        battle.step(seconds: 0.10, movement: stride)
        let normalStep = battle.position.x - safePosition.x
        XCTAssertGreaterThan(normalStep, 0)
        XCTAssertEqual(chilledStep, 0.6 * normalStep, accuracy: 1e-8)
    }

    func testFlameCollisionUsesTheWideningEdges() {
        let cone = AttackShape.fan(start: .zero, end: BattlePoint(x: 100, y: 0), nearWidth: 14, farWidth: 74)
        XCTAssertTrue(cone.contains(BattlePoint(x: 0, y: 7)))
        XCTAssertFalse(cone.contains(BattlePoint(x: 0, y: 13)))
        XCTAssertTrue(cone.contains(BattlePoint(x: 50, y: 22)))
        XCTAssertFalse(cone.contains(BattlePoint(x: 50, y: 22.01)))
        XCTAssertTrue(cone.contains(BattlePoint(x: 100, y: 36.9)))
        XCTAssertFalse(cone.contains(BattlePoint(x: 100.1, y: 0)))
    }

    func testBreakerLaunchesFromItsDetachedArmsAndReturnsToTheSameSockets() throws {
        let battle = duel(.breaker)
        XCTAssertFalse(MapID.campaignCases.contains { $0.data.bosses.contains(.breaker) || $0.data.bosses.contains(.twins) })
        XCTAssertEqual(battle.snapshot.enemies.count, 1)
        XCTAssertTrue(try XCTUnwrap(actor(.breaker, in: battle).workshopBoss).parts.isEmpty)
        try advance(battle) { $0.enemies.first?.workshopBoss?.parts.count == 2 }
        let split = try actor(.breaker, in: battle)
        let separation = try XCTUnwrap(split.workshopBoss).parts
        XCTAssertEqual(separation.map(\.side), [-1, 1])
        for part in separation {
            XCTAssertLessThan(distance(part.position, socket(for: part.side, on: split)), 1.0)
            XCTAssertEqual(part.height, 31, accuracy: 0.2)
        }

        let first = try nextWarning(in: battle, kind: .breakerStrike)
        let stance = try actor(.breaker, in: battle)
        guard case .lane(let origin, _, _) = first.shape else { return XCTFail("Expected a detached arm path") }
        XCTAssertTrue(try XCTUnwrap(stance.workshopBoss).parts.contains { distance($0.position, origin) < 1e-6 })
        XCTAssertEqual(stance.position, split.position)
        battle.position = BattlePoint(x: -235, y: -180)
        let second = try nextWarning(in: battle, kind: .breakerStrike, excluding: first.id)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.stage, .wind)
        try advance(battle) { $0.telegraphs.contains { $0.id == second.id && $0.isActive } }
        XCTAssertEqual(battle.snapshot.hud.bossCue?.stage, .active)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)

        try advance(battle) { snapshot in
            guard let actor = snapshot.enemies.first, let pose = actor.workshopBoss,
                  pose.stage == .recover, pose.parts.count == 2 else { return false }
            return pose.parts.allSatisfy { self.distance($0.position, self.socket(for: $0.side, on: actor)) < 0.5 }
        }
        for part in try XCTUnwrap(actor(.breaker, in: battle).workshopBoss).parts {
            XCTAssertEqual(part.height, 31, accuracy: 0.2)
        }
        try advance(battle) { $0.enemies.first?.workshopBoss?.parts.isEmpty == true }
        XCTAssertEqual(try actor(.breaker, in: battle).position, split.position)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
    }

    func testEvolvedBreakerShowsSecondTrajectoryBeforeTheFirstArmFinishes() throws {
        let battle = duel(.breaker)
        battle.units[0].health *= 0.50
        let first = try nextWarning(in: battle, kind: .breakerStrike)
        let arms = try XCTUnwrap(actor(.breaker, in: battle).workshopBoss).parts
        guard case .lane(let origin, _, _) = first.shape else { return XCTFail("Expected a detached arm path") }
        XCTAssertEqual(origin, arms.first { $0.side == 1 }?.position)
        XCTAssertEqual(battle.snapshot.hud.bossPhase, 2)

        try advance(battle) { snapshot in
            snapshot.telegraphs.contains { $0.id == first.id && $0.isActive }
                && snapshot.telegraphs.contains { $0.id != first.id && $0.kind == .breakerStrike && !$0.isActive }
        }
        XCTAssertFalse(battle.snapshot.hud.bossVulnerable)
        XCTAssertEqual(battle.snapshot.telegraphs.filter { $0.kind == .breakerStrike && $0.isActive }.count, 1)
        try advance(battle) { $0.hud.bossVulnerable }
        XCTAssertTrue(battle.snapshot.telegraphs.contains { $0.kind == .breakerStrike && !$0.isActive })
    }

    func testDuelArmorIsFixedAndSharedAcrossBothActorsAndPhases() throws {
        for scenario in WorkshopPracticeScenario.bossDuels {
            let model = try XCTUnwrap(scenario.duelBoss).data
            for armor in WorkshopDuelArmor.allCases {
                let duel = Battle(map: scenario.map, seed: 3, configuration: .init(patrols: true),
                                  startingPracticeScenario: scenario, startingDuelArmor: armor)
                let pool = model.maxHealth * Double(armor.rawValue)
                let actor = try XCTUnwrap(duel.units.indices.last)
                XCTAssertEqual(duel.units.count, scenario == .twins ? 2 : 1)
                XCTAssertTrue(duel.units.allSatisfy { $0.maxHealth == pool && $0.health == pool })
                XCTAssertEqual(duel.units[0].damage, model.contactDamage)
                XCTAssertEqual(duel.snapshot.hud.bossPhase, 1)
                XCTAssertTrue(duel.damageUnit(at: actor, amount: pool * 0.6))
                XCTAssertEqual(duel.snapshot.hud.bossPhase, 2)
                // The second body is an aimable proxy for the leader's health pool.
                XCTAssertTrue(duel.units.allSatisfy { $0.maxHealth == pool })
                for enemy in duel.snapshot.enemies {
                    XCTAssertEqual(enemy.health, pool * 0.4, accuracy: 1e-8)
                }
                XCTAssertTrue(duel.damageUnit(at: 0, amount: pool))
                duel.step(seconds: 1.0/60, movement: .zero)
                XCTAssertEqual(duel.snapshot.result?.bossesDefeated, 1)
            }
        }
    }

    func testDuelArmorSuggestionIsOptionalAndIsolatedFromBenchmarks() throws {
        let starter = WorkshopShowcase.frames[0].blueprint.loadout
        let geared = WorkshopShowcase.loadedFrames[0].blueprint.loadout
        XCTAssertEqual(WorkshopDuelArmor.suggested(for: .init()), .standard)
        XCTAssertEqual(WorkshopDuelArmor.suggested(for: starter), .standard)
        XCTAssertEqual(WorkshopDuelArmor.suggested(for: geared), .titan)
        let first = Battle(seed: 1, startingLoadout: geared, startingPracticeScenario: .twins)
        XCTAssertEqual(first.units.first?.health, BossID.twins.data.maxHealth)
        let regular = Battle(seed: 3, startingPracticeScenario: .boss)
        let range = Battle(seed: 3, startingPracticeScenario: .boss, startingDuelArmor: .titan)
        XCTAssertEqual(range.workshopTrial?.duelArmor, .standard)
        XCTAssertEqual(range.units.map(\.maxHealth), regular.units.map(\.maxHealth))
        let fixed = Battle(seed: 3, configuration: .friendChallenge,
                           startingPracticeScenario: WorkshopFriendChallenge.scenario, startingDuelArmor: .titan)
        XCTAssertEqual(fixed.workshopTrial?.duelArmor, .standard)
        XCTAssertFalse(fixed.usesMountTracking)
        XCTAssertNil(fixed.vanguardPattern)
    }

    private func duel(_ scenario: WorkshopPracticeScenario) -> Battle {
        Battle(seed: scenario.seed, startingLoadout: RobotLoadout(), startingPracticeScenario: scenario)
    }

    private func actor(_ role: WorkshopBossRole, in battle: Battle) throws -> EnemyState {
        try XCTUnwrap(battle.snapshot.enemies.first { $0.workshopBoss?.role == role })
    }

    private func point(_ vector: Vector2) -> BattlePoint { BattlePoint(x: vector.x, y: vector.y) }

    private func muzzle(of weapon: WorkshopTwinWeapon, on actor: EnemyState) -> Vector2 {
        let axis = BattlePoint(angle: actor.heading)
        return (point(actor.position) + axis * weapon.muzzleForward
                - axis.perpendicular * weapon.muzzleAcross).vector
    }

    private func socket(for side: Int, on actor: EnemyState) -> Vector2 {
        Vector2(x: actor.position.x + sin(actor.heading) * Double(side) * 36,
                y: actor.position.y - cos(actor.heading) * Double(side) * 36)
    }

    private func distance(_ first: Vector2, _ second: Vector2) -> Double {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func nextWarning(in battle: Battle, kind: BattleTelegraphKind, excluding id: Int? = nil) throws -> TelegraphState {
        let isWarning: (TelegraphState) -> Bool = { $0.kind == kind && !$0.isActive && $0.id != id }
        try advance(battle) { $0.telegraphs.contains(where: isWarning) }
        return try XCTUnwrap(battle.snapshot.telegraphs.first(where: isWarning))
    }

    private func advance(_ battle: Battle, until ready: (BattleSnapshot) -> Bool) throws {
        for _ in 0..<540 {
            if ready(battle.snapshot) { return }
            battle.step(seconds: 1.0 / 60, movement: .zero)
        }
        XCTFail("Encounter state did not occur within nine seconds: \(battle.snapshot.hud.bossCue?.title ?? "idle")")
        throw MissingDuelFrame()
    }
}
