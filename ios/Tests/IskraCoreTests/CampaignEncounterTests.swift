import XCTest
@testable import IskraCore

final class CampaignEncounterTests: XCTestCase {
    private let quiet = BattleConfiguration(bossTimeScale: 20, waveIntervalScale: 1_000_000)

    func testSchedulesDeDuplicateAndOperationsOnlyReceiveLieutenantsBeforeTheirDeadline() {
        var campaign = CampaignEncounterDirector(map: .orbit, operation: nil)
        XCTAssertEqual(campaign.due(at: 104), [.wave(.airRaid(at: 104, pairSize: 1, passes: 1))])
        XCTAssertTrue(campaign.due(at: 214.99).isEmpty)
        XCTAssertEqual(campaign.due(at: 215), [.wave(.ring(at: 215, role: .bug, count: 26))])
        XCTAssertTrue(campaign.due(at: 215).isEmpty)
        XCTAssertEqual(campaign.due(at: 395), [.wave(.rush(at: 395, role: .bug, count: 36))])
        XCTAssertEqual(campaign.due(at: 515), [.wave(.airRaid(at: 415, pairSize: nil, passes: nil)),
                                               .wave(.ring(at: 515, role: .tank, count: 26))])

        var beacon = CampaignEncounterDirector(map: .rust, operation: .beacon)
        XCTAssertEqual(beacon.due(at: 360), [.lieutenant(at: 150), .wave(.ring(at: 215, role: .bug, count: 26))])
        var intercept = CampaignEncounterDirector(map: .orbit, operation: .intercept)
        XCTAssertEqual(intercept.due(at: 420), [.lieutenant(at: 150), .wave(.ring(at: 215, role: .bug, count: 26)),
                                               .wave(.rush(at: 395, role: .bug, count: 36))])
        var distributor = CampaignEncounterDirector(map: .spillway, operation: .distributor)
        XCTAssertEqual(distributor.due(at: 480).last, .lieutenant(at: 450))
    }

    func testCampaignOrbitLaunchesIndependentFormationsWithTheAuthoredEscorts() throws {
        let battle = Battle(map: .orbit, seed: 56, configuration: quiet, armoryEnabled: true)
        battle.time = 103.99
        battle.runDirector()
        XCTAssertNil(battle.orbitRaid)
        battle.time = 104
        battle.runDirector()
        let first = try XCTUnwrap(battle.orbitRaid)
        XCTAssertEqual(first.pilots.count, 2)
        XCTAssertEqual(first.maxPasses, 1)
        XCTAssertEqual(first.limit, 1.25)
        XCTAssertEqual(battle.units.filter { $0.kind == .wingdrone }.count, 2)

        battle.orbitRaid = nil
        battle.units.removeAll()
        battle.time = 415
        battle.runDirector()
        let second = try XCTUnwrap(battle.orbitRaid)
        XCTAssertEqual(second.pilots.count, 4)
        XCTAssertEqual(second.maxPasses, 2)
        XCTAssertEqual(second.regroupDuration, 1.45)
        XCTAssertEqual(battle.units.filter { $0.kind == .wingdrone }.count, 4)
    }

    func testOpeningFormationsTeachTheSectorOnceThroughExistingRoles() {
        let drafts: [(MapID, Double, [EnemyKind])] = [
            (.rust, 66, [.brute, .brute, .brute]),
            (.cryo, 74, [.shielder, .charger, .charger]),
            (.neon, 82, [.gunner, .gunner, .blinker]),
            (.hive, 91, [.spitter, .eater, .splitter, .splitter]),
        ]
        for (map, at, kinds) in drafts {
            let battle = Battle(map: map, seed: 56, configuration: quiet, armoryEnabled: true)
            battle.position = BattlePoint(x: -320, y: 310)
            advanceOpening(in: battle, on: map, at: at - 0.01)
            XCTAssertTrue(battle.units.isEmpty)
            advanceOpening(in: battle, on: map, at: at)
            XCTAssertEqual(battle.units.compactMap(\.kind), kinds)
            XCTAssertTrue(battle.units.allSatisfy { $0.variant == nil && ($0.position - battle.position).length > 85 })
            let ids = battle.units.map(\.id)
            advanceOpening(in: battle, on: map, at: at + 0.18)
            XCTAssertEqual(battle.units.map(\.id), ids)

            switch map {
            case .cryo:
                let shield = battle.units[0]
                let chargers = battle.units.filter { $0.kind == .charger }
                XCTAssertEqual(chargers.map(\.shotCooldown), [0.8, 2.45])
                XCTAssertTrue(chargers.allSatisfy { ($0.position - shield.position).length < 95 })
            case .neon:
                let shooters = battle.units.filter { $0.kind == .gunner }
                XCTAssertEqual(shooters.map(\.shotCooldown), [1.15, 1.55])
                XCTAssertLessThan(battle.units[2].position.y, battle.position.y)
            default:
                break
            }
        }
    }

    func testOpeningFormationRespectsTheEncounterBudgetAndDoesNotStackOnALiveBoss() {
        let limited = Battle(map: .cryo, seed: 56, configuration: quiet, armoryEnabled: true)
        limited.position = BattlePoint(x: 890, y: 890)
        advanceOpening(in: limited, on: .cryo, at: 74, ceiling: 2)
        XCTAssertEqual(limited.units.compactMap(\.kind), [.shielder, .charger])
        XCTAssertTrue(limited.units.allSatisfy { $0.position.y < limited.position.y - 85 })

        let bossActive = Battle(map: .hive, seed: 56, configuration: quiet, armoryEnabled: true)
        advanceOpening(in: bossActive, on: .hive, at: 91, bossActive: true)
        XCTAssertTrue(bossActive.units.isEmpty)
        advanceOpening(in: bossActive, on: .hive, at: 93)
        XCTAssertTrue(bossActive.units.isEmpty)
    }

    private func advanceOpening(in battle: Battle, on map: MapID, at time: Double,
                                ceiling: Int = 16, bossActive: Bool = false) {
        battle.time = time
        battle.advanceCampaignEncounters(on: map, seconds: 1.0 / 60, velocity: .zero, alert: 1,
                                         dps: 0, bossActive: bossActive, allowEliteAffixes: false,
                                         actorCeiling: ceiling, hurtPlayer: { _ in false })
    }

    func testNormalCampaignSpawnsExactRingAndRushAndExpiresRushWithoutDrops() {
        let battle = Battle(seed: 9, configuration: quiet, armoryEnabled: true)
        battle.time = 215
        battle.runDirector()
        let ring = battle.units.filter { $0.kind == .skitter }
        XCTAssertEqual(ring.count, 26)
        let ids = Set(ring.map(\.id))
        battle.runDirector()
        XCTAssertEqual(Set(battle.units.filter { $0.kind == .skitter }.map(\.id)), ids)
        XCTAssertFalse(battle.units.contains { $0.fieldElite?.isLieutenant == true })

        battle.time = 395
        battle.runDirector()
        let rushing = battle.units.filter { $0.waveRushUntil > 0 }
        XCTAssertEqual(rushing.count, 36)
        XCTAssertEqual(rushing.first?.waveRushUntil, 404)
        XCTAssertTrue(rushing.allSatisfy { $0.kind == .skitter && $0.waveRushDirection == rushing[0].waveRushDirection })
        battle.time = 404
        battle.runDirector()
        XCTAssertFalse(battle.units.contains { $0.waveRushUntil > 0 })
        XCTAssertEqual(battle.snapshot.hud.kills, 0)
        XCTAssertTrue(battle.loot.isEmpty)
    }

    func testOperationLieutenantUsesSourceSizeAndCallsWaveAndHalfHealthReinforcementsOnce() throws {
        let battle = Battle(seed: 20, configuration: quiet, startingOperation: .distributor)
        battle.time = 150
        battle.step(seconds: 1.0 / 60, movement: .zero)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.fieldElite?.isLieutenant == true })
        let kind = try XCTUnwrap(battle.units[index].kind)
        XCTAssertNotNil(battle.units[index].fieldElite?.affix)
        XCTAssertEqual(battle.units[index].radius, kind.data.radius * 2.1, accuracy: 1e-8)
        battle.units[index].health = battle.units[index].maxHealth * 0.49
        let before = battle.units.count
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.units.count, before + 6)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.units.count, before + 6)
        battle.time = 153
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.side == .hostile }.count, 14)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertEqual(battle.snapshot.projectiles.filter { $0.side == .hostile }.count, 14)
    }

    func testHighAlertStrikeLeadsMovementAndPodDelaysDeployingWithinTheSharedBudget() {
        let battle = Battle(seed: 45, configuration: quiet, armoryEnabled: true)
        var hits = [Double]()
        func advance(_ seconds: Double, velocity: BattlePoint = .zero, bossActive: Bool = false, alert: Double = 3) {
            battle.advanceCampaignEncounters(on: .rust, seconds: seconds, velocity: velocity, alert: alert, dps: 0,
                                             bossActive: bossActive, allowEliteAffixes: true, actorCeiling: 8,
                                             hurtPlayer: { hits.append($0); return true })
        }

        battle.time = 121
        advance(40, velocity: BattlePoint(x: 100, y: 0), bossActive: true)
        XCTAssertEqual(battle.campaignEncounterTelegraphs.count, 5)
        XCTAssertTrue(battle.units.isEmpty)
        XCTAssertEqual(battle.campaignEncounterTelegraphs.first?.shape, .circle(center: Vector2(x: 80), radius: 58))
        battle.position = BattlePoint(x: 80, y: 0)
        battle.time = 122.31
        advance(0.01, alert: 1)
        XCTAssertEqual(hits.first ?? 0, 12 + 121.0 / 60 * 1.6, accuracy: 1e-8)
        XCTAssertTrue(battle.campaignEncounterTelegraphs.first?.isActive == true)

        battle.time = 125
        advance(40)
        XCTAssertEqual(battle.units.count, 1)
        XCTAssertNotNil(battle.units.first?.fieldElite?.affix)
        XCTAssertEqual(battle.campaignEncounterTelegraphs.filter { $0.kind == .support }.count, 1)
        battle.time = 125.79
        advance(0.01, alert: 1)
        XCTAssertEqual(battle.units.count, 1)
        battle.time = 125.81
        advance(0.01, alert: 1)
        XCTAssertEqual(battle.units.count, 8)
        XCTAssertTrue(battle.units.allSatisfy { $0.kind != .swarm })
        advance(0.01, alert: 1)
        XCTAssertEqual(battle.units.count, 8)
    }
}
