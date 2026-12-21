import XCTest
@testable import IskraCore

final class HeavyWeaponCueTests: XCTestCase {
    func testRecoilKeepsTheGunnerOnAxisBeforeReacquiringBehindIt() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.cannon, in: .armL, level: 8))
        let game = Battle(seed: 77, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000, patrols: true),
                          startingLoadout: kit, sandbox: true)
        game.units = [enemy(81, x: 0, y: -127)]
        for _ in 0..<90 where game.snapshot.projectiles.isEmpty { step(game) }
        let bearing = try XCTUnwrap(game.snapshot.projectiles.first?.heading)
        game.units = [enemy(83, x: -27, y: 121)]
        for _ in 0..<9 {
            step(game)
            let pose = game.snapshot.playerOrientation
            XCTAssertLessThan(abs(pose.torsoHeading - bearing), 0.09)
            XCTAssertLessThan(abs(pose.headHeading - bearing), 0.17)
        }
        for _ in 0..<21 { step(game) }
        XCTAssertGreaterThan(abs(game.snapshot.playerOrientation.torsoHeading - bearing), 1.1)
    }

    func testFieldCannonSightAndDetonationFollowTheFlyingShell() throws {
        var kit = RobotLoadout()
        XCTAssertTrue(kit.equip(.cannon, in:.armL, level:8))
        let game = Battle(seed:57,configuration:.init(bossTimeScale:1000, waveIntervalScale:1000),
                          startingLoadout:kit,sandbox:true)
        game.units = [enemy(81,x:170,y:12)]
        step(game)
        let first = try XCTUnwrap(game.snapshot.weaponEffects.first(where: { $0.kind == .warning }))
        game.units[0].position.y = 126
        step(game)
        let updated = try XCTUnwrap(game.snapshot.weaponEffects.first(where: { $0.id == first.id }))
        XCTAssertGreaterThan(abs(first.heading-updated.heading),0.3)
        let axis = BattlePoint(x:updated.target.x-updated.position.x,y:updated.target.y-updated.position.y)
        XCTAssertEqual(axis.direction,updated.heading,accuracy:0.001)
        for _ in 0..<24 where game.snapshot.projectiles.isEmpty { step(game) }
        let shot = try XCTUnwrap(game.snapshot.projectiles.first)
        game.facing = BattlePoint(angle:-2.2)
        for _ in 0..<50 where !game.snapshot.weaponEffects.contains(where:{ $0.kind == .blast }) { step(game) }
        let impact = try XCTUnwrap(game.snapshot.weaponEffects.first(where:{ $0.kind == .blast }))
        XCTAssertEqual(cos(impact.heading-shot.heading),1,accuracy:0.0001)
    }

    func testSiegeGuideTracksThenLocksToTheShellBearing() throws {
        let battle = try fixture(.cannon, .siegeSlug, slot: .armR)
        battle.units = [enemy(81, x: 200, y: 0)]
        for _ in 0..<90 where battle.snapshot.siegeAim == nil { step(battle) }
        let first = try XCTUnwrap(battle.snapshot.siegeAim)
        XCTAssertFalse(first.isLocked)

        battle.units[0].position.y = 85
        step(battle)
        let tracked = try XCTUnwrap(battle.snapshot.siegeAim)
        XCTAssertGreaterThan(abs(tracked.heading - first.heading), 0.2)
        XCTAssertEqual(battle.snapshot.weaponMountSignals.last?.heading, tracked.heading)

        for _ in 0..<35 where battle.snapshot.siegeAim?.isLocked == false { step(battle) }
        let locked = try XCTUnwrap(battle.snapshot.siegeAim)
        XCTAssertTrue(locked.isLocked)
        battle.units[0].position.y = -60
        step(battle)
        XCTAssertEqual(battle.snapshot.siegeAim?.heading, locked.heading)
        for _ in 0..<12 where battle.snapshot.siegeAim != nil { step(battle) }
        let shell = try XCTUnwrap(battle.snapshot.projectiles.first { $0.evolution == .siegeSlug })
        XCTAssertEqual(shell.heading, locked.heading, accuracy: 1e-8)
    }

    func testPinpointUsesTheSameTwoRadiiBeforeAndAfterImpact() throws {
        let battle = try fixture(.grenadeLauncher, .pinpoint, slot: .shL)
        battle.units = [enemy(81, x: 190, y: 0)]
        for _ in 0..<90 where !battle.snapshot.weaponEffects.contains(where: { $0.kind == .warning }) { step(battle) }
        let mark = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .warning })
        XCTAssertEqual(mark.radius, 38 * battle.armoryArea, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(mark.focusRadius), 16 * battle.armoryArea, accuracy: 1e-8)
        for _ in 0..<44 { step(battle) }
        let impact = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .blast && $0.evolution == .pinpoint })
        XCTAssertEqual(impact.focusRadius, mark.focusRadius)
        XCTAssertEqual(impact.radius, mark.radius)
        XCTAssertEqual(impact.position, mark.position)
    }

    func testOrbitalLanceHasThreeIndependentCountdowns() throws {
        let battle = try fixture(.rail, .lance, slot: .back)
        battle.units = [enemy(80, x: 116, y: -70), enemy(81, x: 213, y: 64), enemy(82, x: 296, y: -64)]
        for _ in 0..<90 where !battle.snapshot.weaponEffects.contains(where: isOrbitalCountdown) { step(battle) }
        let marks = battle.snapshot.weaponEffects.filter(isOrbitalCountdown)
        XCTAssertEqual(marks.count, 3)
        for (i, mark) in marks.enumerated() {
            XCTAssertEqual(mark.duration, 0.60 + Double(i) * 0.08, accuracy: 1e-8)
        }
        XCTAssertEqual(Set(marks.map(\.id)).count, 3)
        for _ in 0..<38 { step(battle) }
        let remaining = battle.snapshot.weaponEffects.filter(isOrbitalCountdown)
        XCTAssertEqual(remaining.map(\.id), marks.dropFirst().map(\.id))
        let strike = try XCTUnwrap(battle.snapshot.weaponEffects.first { $0.kind == .blast && $0.evolution == .lance })
        XCTAssertEqual(strike.position, marks.first?.position)
    }

    private func fixture(_ weapon: WeaponID, _ evolution: EvolutionID, slot: MountSlot) throws -> Battle {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: 12, evolution: evolution))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        return Battle(seed: 41, configuration: .init(bossTimeScale: 1000, waveIntervalScale: 1000),
                      startingLoadout: loadout)
    }

    private func enemy(_ id: Int, x: Double, y: Double) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: .brute, boss: nil, maxHealth: 20_000, speed: 0, radius: 15, damage: 0,
                       position: BattlePoint(x: x, y: y), health: 20_000, shotCooldown: 100)
    }

    private func isOrbitalCountdown(_ effect: WeaponEffectState) -> Bool {
        effect.kind == .warning && effect.evolution == .lance && effect.position == effect.target
    }

    private func step(_ game: Battle) {
        game.step(seconds: 1.0 / 60, movement: .zero)
    }
}
