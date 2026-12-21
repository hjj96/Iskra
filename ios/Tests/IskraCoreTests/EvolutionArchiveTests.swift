import XCTest
@testable import IskraCore

final class EvolutionArchiveTests: XCTestCase {
    func testEveryRecipeCanBeDemonstratedWithActualMountedParts() throws {
        XCTAssertEqual(EvolutionEntry.allCases.count, BuildGoal.families.count + 1 + 3)
        for entry in EvolutionEntry.allCases {
            let kit = entry.trial
            XCTAssertFalse(kit.loadout.weapons.isEmpty,entry.id)
            XCTAssertTrue(EvolutionEntry.discoveries(chassis:kit.chassis,loadout:kit.loadout).contains(entry),entry.id)
            let battle = Battle(map:entry.scenario.map, robot:kit.robot, seed:728,
                                configuration:.init(hybridTechniques:true,evolutionRules:true),
                                startingLoadout:kit.loadout,sandbox:true,startingChassis:kit.chassis,
                                startingPracticeScenario:entry.scenario)
            XCTAssertTrue(battle.snapshot.isPractice)
            if let move = entry.move { XCTAssertEqual(battle.evolutionCombat.move,move) }
            XCTAssertEqual(kit.id, entry.trial.id)
            if let goal = entry.goal { XCTAssertEqual(BuildGoal(id:goal.id),goal,goal.id) }
        }
        XCTAssertEqual(Set(EvolutionEntry.allCases.map { $0.trial.robot }), Set(RobotID.allCases))
        XCTAssertEqual(EvolutionEntry.carousel.trial.loadout.weapons.count,2)
        XCTAssertEqual(EvolutionEntry.hotTail.trial.loadout.weapons.count,2)
    }

    func testElectrifiedWebOnlyStrikesOnceAndPreservesLegacyBattle() {
        let kit = EvolutionEntry.liveWire.trial
        for enabled in [true,false] {
            let battle = Battle(seed:1, configuration:.init(hybridTechniques:enabled,evolutionRules:true),
                                startingLoadout:kit.loadout,startingChassis:kit.chassis)
            let x = BattlePoint(x:1,y:0)
            _ = battle.evolutionCombat.beginDash(from:.zero,direction:x,time:0)
            battle.evolutionCombat.land(at:x*100,time:0.2)
            battle.units.append(IskraCore.Unit(id:1,kind:.skitter,boss:nil,maxHealth:200,speed:0,radius:5,
                                               damage:0,position:x*35,health:200,shotCooldown:42))
            for tick in 0...45 {
                battle.time = 0.41 + Double(tick)/60
                battle.advanceEvolution(dt:1.0/60,movement:.zero,travel:.zero,dashing:false)
            }
            XCTAssertEqual(battle.units[0].health, enabled ? 200 - 7*battle.chassisPower : 200,accuracy:0.001)
            XCTAssertEqual(battle.snapshot.evolutionPose?.web?.catches,1)
        }
    }

    func testDailyRolloverCanonicalLinksAndNoInheritedProgress() throws {
        let before = SharedSortie.daily(at:Date(timeIntervalSince1970:86_399))
        XCTAssertEqual(before.day,0)
        XCTAssertNotEqual(before.seed,SharedSortie.daily(at:Date(timeIntervalSince1970:86_400)).seed)
        var families = Set<BuildGoal>()
        for i in 0..<20 {
            let challenge = SharedSortie.daily(at:Date(timeIntervalSince1970:Double(i)*86_400))
            let restored = try XCTUnwrap(SharedSortie(url:challenge.url))
            XCTAssertEqual(restored, challenge)
            let setup = restored.setup
            let goal = try XCTUnwrap(setup.startingBuildGoal)
            families.insert(goal)
            XCTAssertTrue(goal.isAvailable(achievements:[]))
            XCTAssertTrue(setup.isQuickSortie)
            XCTAssertEqual(setup.permanentUpgrades,PermanentBonuses())
            XCTAssertTrue(setup.chassisAchievements.isEmpty && setup.discoveredChassisAssemblies.isEmpty)
            let battle = setup.makeBattle(runID:UUID())
            XCTAssertEqual(battle.snapshot.buildGoal?.goal,goal)
        }
        XCTAssertEqual(families, Set(BuildGoal.families.map(BuildGoal.family)))
        for agent in RobotID.allCases {
            let invite = SharedSortie(seed:UInt64.max,robot:agent,goal:.family(.trapper))
            XCTAssertEqual(SharedSortie(url:invite.url),invite)
        }
        let current = SharedSortie(seed: 55, robot: .iskra)
        for link in [current, SharedSortie.daily()] {
            XCTAssertTrue(link.url.absoluteString.contains("/v2/"))
            XCTAssertEqual(link.setup.configuration.patrols, true)
            let v1 = link.url.absoluteString.replacingOccurrences(of: "/v2/", with: "/v1/")
            let old = try XCTUnwrap(SharedSortie(url: XCTUnwrap(URL(string: v1))))
            XCTAssertEqual(old.url.absoluteString, v1)
            XCTAssertNil(old.setup.configuration.patrols)
            XCTAssertEqual(old.seed, link.seed)
            XCTAssertEqual(old.goal, link.goal)
            XCTAssertNotEqual(old, link)
            if link.day == nil {
                XCTAssertEqual(SharedSortie(seed: old.seed, robot: old.robot, goal: old.goal,
                                             configuration: old.setup.configuration), old)
            }
        }
        for link in ["iskra://sortie/v1/d/-1","iskra://sortie/v3/d/10","iskra://sortie/v1/d/5?b=1",
                     "iskra://sortie/v1/s/iskra/10/hack","iskra://user@sortie/v1/d/10",
                     "iskra://sortie/v1/d/01", "iskra://sortie/v1/s/iskra/-50"] {
            XCTAssertNil(SharedSortie(url:try XCTUnwrap(URL(string:link))),link)
        }
    }

    func testRecordsAreIdempotentIndependentBoundedAndSurviveOldProfiles() throws {
        var profile = try JSONDecoder().decode(PilotProgress.self,from:Data("{}".utf8))
        XCTAssertTrue(profile.evolutionCollection.isEmpty)
        XCTAssertTrue(profile.discoverEvolutions([.hotTail,.interceptor]))
        XCTAssertFalse(profile.discoverEvolutions([.hotTail]))
        for day in 1...17 {
            let daily = SharedSortie.daily(at:Date(timeIntervalSince1970:Double(day)*86_400))
            func win(_ time: Double) -> BattleResult {
                BattleResult(phase:.victory,map:.rust,robot:daily.robot,elapsed:time,kills:100,bossesDefeated:3,
                             scrap:100,level:6,isQuickSortie:true)
            }
            XCTAssertTrue(profile.recordDaily(win(308),invitation:daily))
            XCTAssertFalse(profile.recordDaily(win(310),invitation:daily))
            XCTAssertTrue(profile.recordDaily(win(301),invitation:daily))
            XCTAssertFalse(profile.recordDaily(win(301),invitation:daily))
            XCTAssertFalse(profile.recordDaily(win(305),invitation:.init(seed:daily.seed,robot:daily.robot)))
        }
        XCTAssertEqual(profile.dailyResults.count,14)
        XCTAssertEqual(profile.dailyResults.first?.seconds,301)
        XCTAssertEqual(profile.dailyResults.last?.day,4)
        XCTAssertEqual(profile.runs,0)
        XCTAssertEqual(profile.scrap,0)
        XCTAssertNil(profile.quickSortieBestTime)
        XCTAssertEqual(try JSONDecoder().decode(PilotProgress.self,from:JSONEncoder().encode(profile)),profile)
    }
}

extension EvolutionArchiveTests {
    func testTenDrillsCanBeCompletedInTheirActualRangeWithoutInjectingTargets() {
        for entry in EvolutionEntry.allCases {
            let kit = entry.trial
            let battle = Battle(map: entry.scenario.map, robot: kit.robot, seed: entry.scenario.seed,
                                configuration: .init(hybridTechniques: true, evolutionRules: true),
                                startingLoadout: kit.loadout, sandbox: true, startingChassis: kit.chassis,
                                startingPracticeScenario: entry.scenario)
            XCTAssertFalse(entry.demonstrated(in: battle.snapshot))
            var succeeded = false
            for frame in 0..<540 {
                var move = Vector2.zero
                var dash = false
                var boost = false
                switch entry {
                case .interceptor:
                    dash = frame == 0 || frame == 21
                    move = frame == 0 ? .init(x: 1) : .init(y: 1)
                case .fort: dash = frame == 0
                case .trapper, .liveWire, .hotTail:
                    dash = frame == 15
                    move = frame <= 15 ? .init(x: -1) : .zero
                case .serpent: move = frame < 14 ? .init(x: 1) : .init(y: 1)
                case .carousel: boost = frame == 0
                case .lancet: move = .init(x: 0.9, y: 0.4)
                case .lighthouse, .seeker: break
                }
                battle.step(seconds: 1.0 / 60, movement: move, dash: dash, overdrive: boost)
                if entry.demonstrated(in: battle.snapshot) {
                    if entry == .interceptor { XCTAssertGreaterThanOrEqual(frame, 21) }
                    succeeded = true
                    break
                }
            }
            XCTAssertTrue(succeeded, entry.id)
        }
    }
}
