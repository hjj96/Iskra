import Foundation
import XCTest
@testable import IskraCore

final class EncounterNotebookTests: XCTestCase {
    func testTrackerOnlyReportsLiveEnemiesInTheViewportAndWritesOnce() throws {
        let battle = Battle(seed: 39, armoryEnabled: true)
        battle.deployEnemy(.skitter, at: BattlePoint(x: 35, y: 0))
        battle.deployEnemy(.brute, at: BattlePoint(x: 300, y: 0))
        battle.deployEnemy(.gunner, at: BattlePoint(x: 50, y: 0))
        let brute = try XCTUnwrap(battle.units.firstIndex { $0.kind == .brute })
        let gunner = try XCTUnwrap(battle.units.firstIndex { $0.kind == .gunner })
        battle.units[brute].variant = EnemyVariantRuntime(.shield, maxHealth: 40, cooldown: 0)
        battle.units[gunner].health = 0
        var tracker = EncounterTracker(source: .campaign(.rust))
        let viewport = PrototypeOverdriveViewport(center: .zero, halfExtent: Vector2(x: 100, y: 100))
        let first = try XCTUnwrap(tracker.observe(battle.snapshot, viewport: viewport))

        XCTAssertEqual(first.enemies, [.skitter])
        XCTAssertTrue(first.variants.isEmpty)
        XCTAssertNil(tracker.observe(battle.snapshot, viewport: viewport))

        let moved = PrototypeOverdriveViewport(center: Vector2(x: 300, y: 0), halfExtent: Vector2(x: 100, y: 100))
        let second = try XCTUnwrap(tracker.observe(battle.snapshot, viewport: moved))
        XCTAssertEqual(second.enemies, [.brute])
        XCTAssertEqual(second.variants, [.shield])

        var profile = PilotProgress()
        XCTAssertTrue(profile.recordEncounters(first))
        XCTAssertTrue(profile.recordEncounters(second))
        XCTAssertFalse(profile.recordEncounters(second))
        var restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(restored.seenEnemies(in: .campaign(.rust)), [.skitter, .brute])
        XCTAssertEqual(restored.seenEnemyVariants(), [.shield])
        XCTAssertFalse(restored.recordEncounters(first))
        XCTAssertEqual(restored.runs, 0)
        XCTAssertEqual(restored.scrap, 0)
    }

    func testBossDefeatIsKnownInItsSectorWithoutSettlingTheRun() throws {
        let battle = Battle(seed: 39, armoryEnabled: true)
        battle.deployBoss(.hammer)
        var profile = PilotProgress()
        var tracker = EncounterTracker(source: .campaign(.rust))
        let sighting = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertTrue(profile.recordEncounters(sighting))
        XCTAssertEqual(profile.bossStatus(.hammer, on: .rust), .sighted)
        XCTAssertEqual(profile.bossStatus(.hammer, on: .cryo), .unknown)

        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
        let defeat = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(defeat.defeatedBosses, [.hammer])
        XCTAssertTrue(profile.recordEncounters(defeat))
        XCTAssertEqual(profile.bossStatus(.hammer, on: .rust), .defeated)
        XCTAssertEqual(profile.bestBosses(on: .rust), 0)
        XCTAssertFalse(profile.isUnlocked(RobotID.osa))
        XCTAssertEqual(profile.runs, 0)
        XCTAssertNil(tracker.observe(battle.snapshot))
    }

    func testQuickAndCampaignDefeatsSurviveReplayWithoutSharingProgress() throws {
        for quick in [true, false] {
            let source: EncounterSource = quick ? .quickSortie : .campaign(.rust)
            let lineup: [BossID] = quick ? [.hammer, .warden, .hive] : [.hammer, .dockkeeper, .warden, .serpent, .hive]
            let setup = BattleCheckpoint.Setup(map: .rust, robot: .iskra, seed: 42, configuration: .init(
                bossTimeScale: 0.005, bossHealthScale: 0.0001, waveIntervalScale: 1_000,
                restBetweenBosses: 1, quickSortie: quick))
            let runID = UUID()
            var battle = setup.makeBattle(runID: runID)
            var profile = PilotProgress()
            for count in 0...lineup.count {
                for _ in 0..<300 {
                    let state = battle.snapshot
                    if state.hud.bossesDefeated >= count || state.result != nil { break }
                    if let choice = state.armoryChoices.first { battle.choose(choice) }
                    let target = state.enemies.first { $0.boss != nil }?.position ?? state.playerPosition
                    battle.step(seconds: 0.1, movement: .init(x: target.x - state.playerPosition.x,
                                                             y: target.y - state.playerPosition.y))
                }
                let expected = Array(lineup.prefix(count))
                XCTAssertEqual(battle.snapshot.defeatedBossIDs, expected)
                if battle.snapshot.result == nil {
                    let saved = try JSONEncoder().encode(XCTUnwrap(battle.makeCheckpoint()))
                    battle = try JSONDecoder().decode(BattleCheckpoint.self, from: saved).restore()
                }
                let snapshot = battle.snapshot
                XCTAssertEqual(snapshot.isQuickSortie, quick)
                XCTAssertEqual(snapshot.defeatedBossIDs, expected)
                XCTAssertEqual(snapshot.hud.bossesDefeated, count)
                var tracker = EncounterTracker(source: .campaign(.rust))
                let discovery = tracker.observe(snapshot)
                XCTAssertEqual(discovery?.defeatedBosses ?? [], Set(expected))
                if let discovery {
                    XCTAssertEqual(discovery.source, source)
                    profile.recordEncounters(discovery)
                    XCTAssertFalse(profile.recordEncounters(discovery))
                }
                XCTAssertNil(tracker.observe(snapshot))
                XCTAssertFalse(profile.isUnlocked(MapID.cryo))
                if count == lineup.count {
                    // The last trophy may still be assembling on the replayed frame.
                    for _ in 0..<60 where battle.snapshot.result == nil {
                        battle.step(seconds: 0.1, movement: .zero)
                    }
                    XCTAssertTrue(profile.record(try XCTUnwrap(battle.snapshot.result), runID: runID))
                }
                profile = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
                for boss in MapID.rust.data.bosses {
                    XCTAssertEqual(profile.bossStatus(boss, in: source), expected.contains(boss) ? .defeated : .unknown)
                    XCTAssertEqual(profile.bossStatus(boss, in: quick ? .campaign(.rust) : .quickSortie), .unknown)
                }
                let clearedCampaign = !quick && count == lineup.count
                XCTAssertEqual(profile.isUnlocked(MapID.cryo), clearedCampaign)
                XCTAssertEqual(profile.isUnlocked(RobotID.osa), clearedCampaign)
                XCTAssertEqual(profile.bestBosses(on: .rust), clearedCampaign ? 5 : 0)
                if quick { XCTAssertTrue(profile.unlockedCampaignProtocols.isEmpty) }
            }
        }
    }

    func testTrackerUsesTheDefeatedActorEvenWhenObservedOutOfSchedule() throws {
        let battle = Battle(seed: 40, configuration: .init(quickSortie: true))
        battle.deployBoss(.hive)
        var tracker = EncounterTracker(source: .quickSortie)
        var wrongSector = EncounterTracker(source: .campaign(.cryo))
        XCTAssertNil(wrongSector.observe(battle.snapshot))
        let sighting = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(sighting.bosses, [.hive])
        XCTAssertTrue(sighting.defeatedBosses.isEmpty)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hive })
        battle.units[index].health = 0
        battle.reapDestroyedUnits()
        XCTAssertEqual(tracker.observe(battle.snapshot)?.defeatedBosses, [.hive])
        XCTAssertEqual(battle.snapshot.defeatedBossIDs, [.hive])
    }

    func testLegacyCollectionAndQuickWinRemainVisibleAlongsideNewQuickDiscoveries() throws {
        let json = Data("""
        {"schemaVersion":2,"quickSortieBestTime":320,"encounterNotebook":{"campaign.rust":{
        "defeatedBosses":["hammer","dockkeeper","warden","futureBoss"],"links":["support"]}}}
        """.utf8)
        var profile = try JSONDecoder().decode(PilotProgress.self, from: json)
        let battle = Battle(seed: 41, configuration: .init(quickSortie: true))
        battle.armoryLoadout = try threeLinkLoadout()
        battle.deployEnemy(.brute, at: .zero)
        var tracker = EncounterTracker(source: .campaign(.rust))
        XCTAssertTrue(profile.recordEncounters(try XCTUnwrap(tracker.observe(battle.snapshot))))
        let encoded = try JSONEncoder().encode(profile)
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("futureBoss"))
        let restored = try JSONDecoder().decode(PilotProgress.self, from: encoded)
        XCTAssertEqual(restored.bossStatus(.dockkeeper, on: .rust), .defeated)
        XCTAssertEqual(restored.bossStatus(.hive, on: .rust), .unknown)
        XCTAssertEqual(restored.bossStatus(.dockkeeper, in: .quickSortie), .unknown)
        for boss in BattleConfiguration.quickSortieBosses {
            XCTAssertEqual(restored.bossStatus(boss, in: .quickSortie), .defeated)
        }
        XCTAssertEqual(restored.seenEnemies(in: .quickSortie), [.brute])
        XCTAssertTrue(restored.seenEnemies(in: .campaign(.rust)).isEmpty)
        XCTAssertEqual(restored.discoveredWeaponLinks, [.support, .icebreak, .detonator])
        XCTAssertEqual(restored.scrap, 250)
        XCTAssertFalse(restored.isUnlocked(MapID.cryo))
        XCTAssertFalse(restored.isUnlocked(RobotID.osa))
    }

    func testOperationObservationsStaySeparateFromTheCampaign() throws {
        let battle = Battle(seed: 52, startingOperation: .beacon)
        battle.deployEnemy(.gunner, at: .zero)
        var campaign = EncounterTracker(source: .campaign(.rust))
        var wrongOperation = EncounterTracker(source: .operation(.intercept))
        var beacon = EncounterTracker(source: .operation(.beacon))
        XCTAssertNil(campaign.observe(battle.snapshot))
        XCTAssertNil(wrongOperation.observe(battle.snapshot))
        let observed = try XCTUnwrap(beacon.observe(battle.snapshot))
        XCTAssertTrue(observed.bosses.isEmpty)

        var profile = PilotProgress()
        XCTAssertFalse(profile.recordEncounters(observed))
        XCTAssertTrue(profile.record(result(elapsed: 10, level: 2, kills: 4), runID: UUID()))
        XCTAssertTrue(profile.recordEncounters(observed))
        XCTAssertEqual(profile.seenEnemies(), [.gunner])
        XCTAssertEqual(profile.seenEnemies(in: .operation(.beacon)), [.gunner])
        XCTAssertTrue(profile.seenEnemies(in: .campaign(.rust)).isEmpty)
        XCTAssertEqual(profile.operationRecord(for: .beacon).attempts, 0)
        XCTAssertEqual(profile.sectorRecord(on: .rust).attempts, 1)
    }

    func testSectorRecordsKeepIndependentMaximaAndLegacyBossProgress() throws {
        let json = Data(#"{"schemaVersion":2,"bestByMap":{"rust":2},"runs":4,"scrap":17}"#.utf8)
        var profile = try JSONDecoder().decode(PilotProgress.self, from: json)
        XCTAssertEqual(profile.bossStatus(.hammer, on: .rust), .defeated)
        XCTAssertEqual(profile.bossStatus(.dockkeeper, on: .rust), .defeated)
        XCTAssertEqual(profile.bossStatus(.warden, on: .rust), .unknown)
        XCTAssertTrue(profile.seenEnemies().isEmpty)
        XCTAssertEqual(profile.sectorRecord(on: .rust).attempts, 0)

        let first = UUID()
        XCTAssertTrue(profile.record(result(elapsed: 250, level: 6, kills: 18), runID: first))
        XCTAssertTrue(profile.record(result(elapsed: 180, level: 9, kills: 16), runID: UUID()))
        XCTAssertTrue(profile.record(result(elapsed: 190, level: 5, kills: 24), runID: UUID()))
        XCTAssertFalse(profile.record(result(elapsed: 300, level: 30, kills: 200), runID: first))

        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        let record = restored.sectorRecord(on: .rust)
        XCTAssertEqual(record.attempts, 3)
        XCTAssertEqual(record.bestTime, 250)
        XCTAssertEqual(record.bestLevel, 9)
        XCTAssertEqual(record.bestKills, 24)
        XCTAssertEqual(restored.bestBosses(on: .rust), 2)
        XCTAssertEqual(restored.runs, 7)
        XCTAssertEqual(restored.scrap, 17)
    }

    func testMalformedNotebookDoesNotEraseKnownEntriesOrProfileProgress() throws {
        let json = Data("""
        {"scrap":74,"encounterNotebook":{"campaign.rust":{"enemies":["brute",null,"futureEnemy"],
        "bosses":["hammer"],"variants":true},"campaign.hive":false},
        "sectorPlayRecords":{"rust":{"attempts":2,"bestTime":1e100,"bestLevel":5,"bestKills":9}}}
        """.utf8)
        let profile = try JSONDecoder().decode(PilotProgress.self, from: json)
        XCTAssertEqual(profile.scrap, 74)
        XCTAssertEqual(profile.seenEnemies(), [.brute])
        XCTAssertEqual(profile.bossStatus(.hammer, on: .rust), .sighted)
        XCTAssertEqual(profile.sectorRecord(on: .rust).bestTime, 0)
        XCTAssertEqual(profile.sectorRecord(on: .rust).bestLevel, 5)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(profile), as: UTF8.self).contains("futureEnemy"))
    }

    func testOrchestraRequiresThreeSimultaneousLinksAndPaysOnceAcrossRuns() throws {
        let battle = Battle(seed: 77, armoryEnabled: true)
        let pairs: [WeaponLink] = [.support, .icebreak, .detonator]
        var tracker = EncounterTracker(source: .campaign(.rust))
        var profile = PilotProgress()

        for pair in pairs {
            var loadout = RobotLoadout()
            XCTAssertTrue(loadout.equip(pair.weapons[0]))
            XCTAssertTrue(loadout.equip(pair.weapons[1]))
            battle.armoryLoadout = loadout
            let observation = try XCTUnwrap(tracker.observe(battle.snapshot))
            XCTAssertEqual(observation.links, [pair])
            XCTAssertTrue(observation.achievements.isEmpty)
            XCTAssertTrue(profile.recordEncounters(observation))
        }
        XCTAssertEqual(profile.discoveredWeaponLinks, Set(pairs))
        XCTAssertTrue(profile.combatNotebookAchievements.isEmpty)
        XCTAssertEqual(profile.scrap, 0)

        battle.armoryLoadout = try threeLinkLoadout()
        let acquired = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertTrue(acquired.links.isEmpty)
        XCTAssertEqual(acquired.achievements, [.orchestra])
        XCTAssertTrue(profile.recordEncounters(acquired))
        XCTAssertNil(tracker.observe(battle.snapshot))

        var restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        var anotherRun = EncounterTracker(source: .campaign(.rust))
        let again = try XCTUnwrap(anotherRun.observe(battle.snapshot))
        XCTAssertFalse(restored.recordEncounters(again))
        XCTAssertEqual(restored.discoveredWeaponLinks, Set(pairs))
        XCTAssertEqual(restored.combatNotebookAchievements, [.orchestra])
        XCTAssertEqual(restored.scrap, 250)
    }

    func testChemistRequiresFourDifferentReactionsInOneRunAndUsesCumulativeEvents() throws {
        let battle = Battle(seed: 55, armoryEnabled: true)
        for index in 0..<4 {
            battle.deployEnemy(.brute, at: BattlePoint(x: 100 + Double(index) * 230, y: 0), healthOverride: 250)
        }
        var tracker = EncounterTracker(source: .campaign(.rust))
        var profile = PilotProgress()

        battle.applyStatusChill(0.3, frost: 100, to: 0)
        battle.applyBurn(6, to: 0)
        battle.applyCorrosion(0.2, to: 1)
        battle.applyBurn(6, to: 1)
        battle.applyCorrosion(0.2, to: 2)
        battle.applyStatusShock(0.3, to: 2)
        let first = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(first.reactions, [.thermo, .thermite, .short])
        XCTAssertTrue(first.achievements.isEmpty)
        XCTAssertTrue(profile.recordEncounters(first))

        let otherBattle = Battle(seed: 56, armoryEnabled: true)
        otherBattle.deployEnemy(.brute, at: BattlePoint(x: 100, y: 0), healthOverride: 250)
        otherBattle.applyBurn(6, to: 0)
        otherBattle.applyStatusShock(0.3, to: 0)
        var otherTracker = EncounterTracker(source: .campaign(.rust))
        let other = try XCTUnwrap(otherTracker.observe(otherBattle.snapshot))
        XCTAssertEqual(other.reactions, [.plasma])
        XCTAssertTrue(other.achievements.isEmpty)
        XCTAssertTrue(profile.recordEncounters(other))
        XCTAssertEqual(profile.discoveredStatusReactions, [.thermo, .thermite, .short, .plasma])
        XCTAssertEqual(profile.scrap, 0)

        battle.applyBurn(6, to: 3)
        battle.applyStatusShock(0.3, to: 3)
        battle.visualTime += 5
        XCTAssertTrue(battle.snapshot.statusReactions.isEmpty)
        let fourth = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(fourth.reactions, [.plasma])
        XCTAssertEqual(fourth.achievements, [.chemist])
        XCTAssertTrue(profile.recordEncounters(fourth))

        var restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(profile))
        XCTAssertFalse(restored.recordEncounters(fourth))
        XCTAssertEqual(restored.combatNotebookAchievements, [.chemist])
        XCTAssertEqual(restored.scrap, 150)
    }

    func testOperationsKeepFoeSightingsWithoutCombatDiscoveriesOrPayouts() throws {
        let battle = Battle(seed: 85, startingOperation: .beacon)
        battle.armoryLoadout = try threeLinkLoadout()
        battle.deployEnemy(.brute, at: .zero, healthOverride: 250)
        battle.applyCorrosion(0.2, to: 0)
        battle.applyStatusShock(0.3, to: 0)
        XCTAssertEqual(battle.snapshot.discoveredStatusReactions, [.short])
        var tracker = EncounterTracker(source: .operation(.beacon))
        let discovered = try XCTUnwrap(tracker.observe(battle.snapshot))
        XCTAssertEqual(discovered.enemies, [.brute])
        XCTAssertTrue(discovered.links.isEmpty)
        XCTAssertTrue(discovered.reactions.isEmpty)
        XCTAssertTrue(discovered.achievements.isEmpty)

        var profile = PilotProgress()
        XCTAssertTrue(profile.record(result(elapsed: 10, level: 2, kills: 4), runID: UUID()))
        XCTAssertTrue(profile.recordEncounters(discovered))
        XCTAssertEqual(profile.seenEnemies(in: .operation(.beacon)), [.brute])
        XCTAssertTrue(profile.combatNotebookAchievements.isEmpty)
        XCTAssertTrue(profile.discoveredWeaponLinks.isEmpty)
        XCTAssertEqual(profile.scrap, 0)
    }

    func testMalformedCombatRecordsRetainRecognizedAndFutureIdentifiers() throws {
        let json = Data("""
        {"schemaVersion":2,"scrap":210,"combatNotebookAchievements":["rx4",28,"futureAchievement"],
        "encounterNotebook":{"campaign.rust":{"enemies":["brute"],"reactions":["super",{},"futureReaction"],
        "links":["support",null,"futureLink"]},"operation.beacon":{"reactions":["short"],"links":["meteor"]}}}
        """.utf8)
        let profile = try JSONDecoder().decode(PilotProgress.self, from: json)
        XCTAssertEqual(profile.scrap, 210)
        XCTAssertEqual(profile.seenEnemies(), [.brute])
        XCTAssertEqual(profile.combatNotebookAchievements, [.chemist])
        XCTAssertEqual(profile.discoveredStatusReactions, [.superconductor])
        XCTAssertEqual(profile.discoveredWeaponLinks, [.support])
        let encoded = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
        for key in ["futureAchievement", "futureReaction", "futureLink"] { XCTAssertTrue(encoded.contains(key)) }
    }

    private func threeLinkLoadout() throws -> RobotLoadout {
        let pieces: [(WeaponID, MountSlot)] = [(.cryo, .armL), (.rail, .shR), (.blaster, .armR),
                                               (.drones, .shL), (.shock, .chest), (.mines, .back)]
        let mounts = try pieces.map { try XCTUnwrap(EquippedWeapon(weapon: $0.0, slot: $0.1)) }
        return try XCTUnwrap(RobotLoadout(weapons: mounts))
    }

    private func result(elapsed: Double, level: Int, kills: Int) -> BattleResult {
        BattleResult(phase: .withdrawn, map: .rust, robot: .iskra, elapsed: elapsed, kills: kills,
                     bossesDefeated: 0, scrap: 0, level: level)
    }
}
