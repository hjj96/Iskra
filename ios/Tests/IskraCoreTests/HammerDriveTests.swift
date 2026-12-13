import Foundation
import XCTest
@testable import IskraCore

final class HammerDriveTests: XCTestCase {
    func testDefeatingHammerPausesTheFightAndPreservesTheGoldTrophy() throws {
        let battle = makeBattle()
        battle.deployBoss(.hammer, campaignEntry: BattlePoint(x: 120, y: -80))
        XCTAssertFalse(battle.snapshot.hammerSalvagePending)
        XCTAssertFalse(battle.installHammerDrive(.arms))

        let actor = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
        battle.units[actor].health = 0
        battle.reapDestroyedUnits()
        XCTAssertTrue(battle.snapshot.hammerSalvagePending)
        XCTAssertEqual(battle.snapshot.hammerSalvageOrigin, battle.loot.first(where: { $0.kind == .trophy })?.position.vector)
        XCTAssertEqual(battle.snapshot.hud.bossesDefeated, 1)
        let storedPosition = battle.snapshot.playerPosition
        let storedTime = battle.snapshot.hud.elapsed
        let visualTime = battle.snapshot.visualTime
        let charges = battle.snapshot.dashCharges
        battle.step(seconds: 0.5, movement: Vector2(x: 1), dash: true, overdrive: true)
        XCTAssertEqual(battle.snapshot.playerPosition, storedPosition)
        XCTAssertEqual(battle.snapshot.hud.elapsed, storedTime)
        XCTAssertEqual(battle.snapshot.dashCharges, charges)
        XCTAssertGreaterThan(battle.snapshot.visualTime, visualTime)

        XCTAssertTrue(battle.installHammerDrive(.arms))
        XCTAssertEqual(battle.snapshot.chassis?.hammerDrive, .arms)
        XCTAssertFalse(battle.snapshot.hammerSalvagePending)
        XCTAssertFalse(battle.installHammerDrive(.arms))
        XCTAssertTrue(battle.installHammerDrive(.legs))
        XCTAssertEqual(battle.snapshot.chassis?.hammerDrive, .legs)
        XCTAssertTrue(battle.snapshot.hammerCracks.isEmpty)
        XCTAssertEqual(battle.snapshot.dashCharges, charges)
        battle.step(seconds: 1.0 / 60, movement: .zero)
        XCTAssertGreaterThan(battle.snapshot.hud.elapsed, storedTime)
    }

    func testIcebreakerAndWorkshopHammerDoNotOfferTheDrive() throws {
        for battle in [makeBattle(map: .cryo), makeBattle(sandbox: true)] {
            battle.deployBoss(.hammer, campaignEntry: BattlePoint(x: 120, y: -80))
            let actor = try XCTUnwrap(battle.units.firstIndex { $0.boss == .hammer })
            battle.units[actor].health = 0
            battle.reapDestroyedUnits()
            XCTAssertFalse(battle.snapshot.hammerSalvagePending)
            XCTAssertFalse(battle.installHammerDrive(.legs))
        }
    }

    func testArmsFireOnceOnFirstDamageFromAPaidDash() throws {
        let battle = makeBattle(mount: .arms, sandbox: true)
        battle.step(seconds: 0.22, movement: Vector2(x: 1), dash: true)
        let nose = battle.position + BattlePoint(x: 45, y: 0)
        battle.units = [
            target(701, at: nose),
            target(702, at: nose + BattlePoint(x: 40, y: 0)),
            target(703, at: nose + BattlePoint(x: 40, y: 0), kind: .wingdrone)
        ]
        XCTAssertNotNil(battle.applyWeaponDamage(2, to: 0, critical: false))
        let strike = try XCTUnwrap(battle.snapshot.hammerCracks.first)
        XCTAssertGreaterThan(strike.end.x, strike.start.x)
        XCTAssertNotNil(battle.applyWeaponDamage(2, to: 0, critical: false))
        XCTAssertEqual(battle.snapshot.hammerCracks.map(\.id), [strike.id])
        battle.step(seconds: 0.08, movement: .zero)
        XCTAssertEqual(battle.units[1].health, 100)
        battle.step(seconds: 0.08, movement: .zero)
        XCTAssertLessThan(battle.units[1].health, 100)
        XCTAssertEqual(battle.units[2].health, 100)
        let after = battle.units[1].health
        battle.step(seconds: 0.4, movement: .zero)
        XCTAssertEqual(battle.units[1].health, after)
        XCTAssertTrue(battle.snapshot.hammerCracks.isEmpty)
    }

    func testLegsMarkActualDashDistanceAndHitAfterDelay() throws {
        let battle = makeBattle(mount: .legs, sandbox: true)
        let from = battle.snapshot.playerPosition
        battle.step(seconds: 0.25, movement: Vector2(x: 1), dash: true)
        let strike = try XCTUnwrap(battle.snapshot.hammerCracks.first)
        XCTAssertEqual(strike.start, from)
        XCTAssertGreaterThan(strike.end.x - from.x, 60)
        XCTAssertLessThanOrEqual(strike.end.x, battle.snapshot.playerPosition.x + 1e-8)
        let midpoint = BattlePoint(x: (strike.start.x + strike.end.x) / 2, y: (strike.start.y + strike.end.y) / 2)
        battle.units = [target(701, at: midpoint),
                        target(702, at: midpoint + BattlePoint(x: 0, y: strike.width + 15))]
        battle.step(seconds: 0.16, movement: .zero, dash: true)
        XCTAssertEqual(battle.snapshot.hammerCracks.map(\.id), [strike.id])
        XCTAssertEqual(battle.units[0].health, 100)
        battle.step(seconds: 0.16, movement: .zero)
        XCTAssertLessThan(battle.units[0].health, 100)
        XCTAssertEqual(battle.units[1].health, 100)
    }

    func testPhaseBlinkCreatesACrackAtExitInsteadOfAcrossTheGap() throws {
        let legs = try XCTUnwrap(ChassisModule(part: .legs, rank: 5, branch: .b))
        var chassis = try XCTUnwrap(ChassisBuild(modules: [legs]))
        chassis.hammerDrive = .legs
        let battle = Battle(seed: 81, configuration: .init(waveIntervalScale: 1_000), startingLoadout: RobotLoadout(),
                            sandbox: true, startingChassis: chassis)
        let origin = battle.position
        battle.step(seconds: 1.0 / 60, movement: Vector2(x: 1), dash: true)
        let blink = try XCTUnwrap(battle.snapshot.phaseBlinkSplit)
        let strike = try XCTUnwrap(battle.snapshot.hammerCracks.first)
        XCTAssertEqual(blink.origin, origin.vector)
        XCTAssertEqual(strike.end, blink.destination)
        XCTAssertEqual(strike.end.x - strike.start.x, 28, accuracy: 1e-8)
        XCTAssertGreaterThan(strike.start.x - blink.origin.x, 100)
    }

    func testProfileAndBlueprintReadOldDataAndPreserveTheNewMount() throws {
        let oldProfile = try JSONDecoder().decode(PilotProgress.self, from: Data("{}".utf8))
        XCTAssertFalse(oldProfile.hasHammerDrive)
        var progress = oldProfile
        XCTAssertTrue(progress.discoverHammerDrive())
        XCTAssertFalse(progress.discoverHammerDrive())
        let restored = try JSONDecoder().decode(PilotProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertTrue(restored.hasHammerDrive)

        let loadout = RobotID.iskra.prototype.startingLoadout()
        var chassis = ChassisBuild(robot: .iskra)
        let oldCode = try WorkshopBlueprintExchange.code(robot: .iskra, loadout: loadout, chassis: chassis)
        XCTAssertNil(try WorkshopBlueprintExchange.decode(oldCode).chassis.hammerDrive)
        for mount in BossSalvageMount.allCases {
            chassis.hammerDrive = mount
            let code = try WorkshopBlueprintExchange.code(robot: .iskra, loadout: loadout, chassis: chassis)
            let fit = try WorkshopBlueprintExchange.decode(code)
            XCTAssertEqual(fit.chassis.hammerDrive, mount)
            XCTAssertEqual(fit.chassis.modules, chassis.modules)
            XCTAssertEqual(fit.loadout, loadout)
            let saved = try JSONDecoder().decode(ChassisBuild.self, from: JSONEncoder().encode(chassis))
            XCTAssertEqual(saved, chassis)
        }
    }

    private func makeBattle(map: MapID = .rust, mount: BossSalvageMount? = nil, sandbox: Bool = false) -> Battle {
        var chassis = ChassisBuild()
        chassis.hammerDrive = mount
        return Battle(map: map, seed: 81, configuration: .init(bossTimeScale: 1_000, waveIntervalScale: 1_000,
                                                              offersHammerSalvage: true),
                      startingLoadout: RobotLoadout(), sandbox: sandbox, startingChassis: chassis)
    }

    private func target(_ id: Int, at position: BattlePoint, kind: EnemyKind = .skitter) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: nil, maxHealth: 100, speed: 0, radius: 8,
                       damage: 0, position: position, health: 100, shotCooldown: 100)
    }
}
