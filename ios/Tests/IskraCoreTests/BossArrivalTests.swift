import Foundation
import XCTest
@testable import IskraCore

final class BossArrivalTests: XCTestCase {
    private let tick = 1.0 / 60

    func testEveryCampaignLandingUsesItsOwnNameAndPortrait() throws {
        var portraits = Set<String>()
        for map in MapID.campaignCases {
            for encounter in map.data.encounters {
                let battle = Battle(map: map, seed: 70, armoryEnabled: true)
                XCTAssertNil(BossArrival(battle.snapshot.hud, on: map))
                battle.deployBoss(encounter.id)
                let snapshot = battle.snapshot
                let landing = try XCTUnwrap(BossArrival(snapshot.hud, on: map))
                XCTAssertEqual(landing.boss, encounter.id)
                XCTAssertEqual(landing.sector, map.rawValue)
                XCTAssertEqual(landing.id, snapshot.hud.bossTransition?.actorID)
                XCTAssertEqual(landing.name, encounter.name)
                XCTAssertEqual(landing.hint, BossArrival.cue(for: encounter.id, on: map))
                XCTAssertTrue((1...34).contains(landing.hint.count))
                XCTAssertTrue(portraits.insert(landing.artwork).inserted)
            }
        }
        XCTAssertTrue(portraits.contains("boss-hammer"))
        XCTAssertTrue(portraits.contains("boss-cryo-hammer"))
    }

    func testQuickSortieRestoresLandingWithoutRestartingItOrRepeatingOnPhaseTwo() throws {
        let config = BattleConfiguration(bossTimeScale: 0.02, bossHealthScale: 10,
                                         waveIntervalScale: 1_000, quickSortie: true)
        let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 42, configuration: config)
        let run = setup.makeBattle(runID: UUID())
        for _ in 0..<150 { run.step(seconds: tick, movement: .zero) }
        let arrival = try XCTUnwrap(BossArrival(run.snapshot.hud, on: .rust))
        XCTAssertEqual(arrival.boss, .hammer)
        XCTAssertGreaterThan(arrival.progress, 0)
        let saved = try XCTUnwrap(run.makeCheckpoint())
        let restored = try saved.restore()
        XCTAssertEqual(BossArrival(restored.snapshot.hud, on: .rust), arrival)

        for _ in 0..<90 { restored.step(seconds: tick, movement: .zero) }
        XCTAssertNil(BossArrival(restored.snapshot.hud, on: .rust))
        let index = try XCTUnwrap(restored.units.firstIndex { $0.boss == .hammer })
        restored.units[index].health = restored.units[index].maxHealth * 0.63
        restored.step(seconds: tick, movement: .zero)
        XCTAssertEqual(restored.snapshot.hud.bossTransition?.kind, .reconfigure)
        XCTAssertNil(BossArrival(restored.snapshot.hud, on: .rust))
    }

    func testBothExpeditionsUseTheirSectorPortraitAndDisplayName() throws {
        let config = BattleConfiguration(bossTimeScale: 0.01, waveIntervalScale: 1_000)
        for id in SupplementalSectorID.allCases {
            let run = Battle(seed: 30, configuration: config, startingSupplementalExpedition: id)
            let first = try XCTUnwrap(id.definition.bossSchedule.first)
            let prior = try XCTUnwrap(run.snapshot.supplementalExpedition)
            for _ in 0..<185 { run.step(seconds: tick, movement: .zero) }
            let snapshot = run.snapshot
            XCTAssertNil(BossArrival(snapshot.hud, on: .rust, expedition: prior))
            let arrival = try XCTUnwrap(BossArrival(snapshot.hud, on: .rust, expedition: snapshot.supplementalExpedition))
            XCTAssertEqual(arrival.name, first.name)
            XCTAssertEqual(arrival.sector, id.rawValue)
            XCTAssertEqual(arrival.artwork, "boss-\(id.rawValue)-\(first.id.rawValue)")
        }
    }

    func testLandingYieldsToActionCueAndVulnerableWindow() {
        let battle = Battle(seed: 1, armoryEnabled: true)
        battle.deployBoss(.hammer)
        let arrival = battle.snapshot.hud.bossTransition
        let cue = BossActionCue(title: "Таран", hint: "Вбок", stage: .wind, beat: nil, beatCount: 1, usesRailSound: false)
        func withState(_ activeCue: BossActionCue?, vulnerable: Bool = false) -> BattleHUD {
            BattleHUD(elapsed: 0, health: 100, maxHealth: 100, experienceProgress: 0, dashProgress: 1,
                      overdriveProgress: 0, overdriveRemaining: 0, fieldFreezeRemaining: 0, level: 1,
                      scrap: 0, kills: 0, bossesDefeated: 0, boss: .hammer, bossHealth: 1,
                      bossVulnerable: vulnerable, bossCue: activeCue, bossPhase: 1, bossTransition: arrival)
        }
        XCTAssertNotNil(BossArrival(withState(nil), on: .rust))
        XCTAssertNil(BossArrival(withState(cue), on: .rust))
        XCTAssertNil(BossArrival(withState(nil, vulnerable: true), on: .rust))
    }
}
