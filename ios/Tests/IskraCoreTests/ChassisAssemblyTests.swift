import XCTest
@testable import IskraCore

final class ChassisAssemblyTests: XCTestCase {
    private let tick = 1.0 / 60

    func testAuthoredFullCompactAndReducedClocks() throws {
        let chassis = try nearFirstForm()
        let seen = Set(ChassisPart.allCases.map { part in
            "part/\(part.rawValue)/-/\(chassis[part].rank + 1)"
        } + ["form/iskra/-/A/1"])
        for (discovered, reduce, locks, resumed) in [
            (Set<String>(), false, [92, 224], 315),
            (Set<String>(), true, [32, 67], 89),
            (seen, false, [29, 70], 94)
        ] {
            let battle = makeBattle(chassis, discovered: discovered, legacy: true)
            battle.setChassisAssemblyReducedMotion(reduce)
            let first = try chooseFirstModule(in: battle)
            let clock = battle.snapshot.hud.elapsed
            let start = battle.snapshot.playerPosition
            let weaponPowerBeforeForm = battle.sustainedWeaponPower
            var observedLocks: [Int] = []
            var lastCommit: Int?
            var resumedAt: Int?
            for frame in 1...resumed {
                let blocking = battle.snapshot.chassisAssembly != nil
                battle.step(seconds: tick, movement: Vector2(x: 1), dash: blocking, overdrive: blocking)
                let snapshot = battle.snapshot
                if let commit = snapshot.chassisAssemblyCommit, commit.id != lastCommit {
                    observedLocks.append(frame)
                    lastCommit = commit.id
                    if commit.kind == .form {
                        XCTAssertEqual(battle.sustainedWeaponPower - weaponPowerBeforeForm, 0.05, accuracy: 1e-8)
                    } else {
                        XCTAssertEqual(battle.sustainedWeaponPower, weaponPowerBeforeForm, accuracy: 1e-8)
                    }
                }
                if snapshot.hud.elapsed > clock {
                    resumedAt = frame
                    break
                }
                XCTAssertEqual(snapshot.playerPosition, start)
                XCTAssertFalse(snapshot.isDashing)
                XCTAssertNil(snapshot.overdriveTransitionElapsed)
                if let stage = snapshot.chassisAssembly, stage.kind == .form {
                    XCTAssertEqual(stage.before, first.after)
                    XCTAssertEqual(stage.beforeForm, .prototype)
                    XCTAssertEqual(stage.afterForm, .combatUnit)
                }
            }
            XCTAssertEqual(observedLocks, locks)
            XCTAssertEqual(resumedAt, resumed)
            XCTAssertTrue(battle.snapshot.discoveredChassisAssemblies.contains(first.discoveryKey))
            XCTAssertTrue(battle.snapshot.discoveredChassisAssemblies.contains("form/iskra/-/A/1"))
        }
    }

    func testFirstAndRepeatModuleHoldTheNewPartInCloseUpAndResume() throws {
        let seen = Set(ChassisPart.allCases.map { "part/\($0.rawValue)/-/1" })
        for discovered in [Set<String>(), seen] {
            let battle = makeBattle(ChassisBuild(), discovered: discovered)
            let stage = try chooseFirstModule(in: battle)
            XCTAssertEqual(stage.compact, !discovered.isEmpty)
            let zoom = stage.closeUpZoom(robot: .iskra, viewportWidth: 400, viewportHeight: 470)
            XCTAssertGreaterThan(zoom, 3)
            XCTAssertLessThan(stage.closeUpZoom(robot: .goliath, viewportWidth: 600, viewportHeight: 210), 1.5)
            XCTAssertEqual(stage.closeUpFocus(at: 0, reducesMotion: false), 0)
            XCTAssertEqual(stage.closeUpFocus(at: stage.duration, reducesMotion: false), 0)
            let clock = battle.snapshot.hud.elapsed
            var framed = 0, seated = 0, duration = 0
            while let current = battle.snapshot.chassisAssembly, duration < 180 {
                let focus = current.closeUpFocus(at: current.elapsed, reducesMotion: false)
                if focus > 0.95 {
                    framed += 1
                    if current.hasCommitted { seated += 1 }
                }
                XCTAssertEqual(current.closeUpFocus(at: current.elapsed, reducesMotion: true), 1)
                XCTAssertEqual(battle.snapshot.hud.elapsed, clock)
                battle.step(seconds: tick, movement: .zero)
                duration += 1
            }
            XCTAssertGreaterThanOrEqual(framed, 60)
            XCTAssertGreaterThanOrEqual(seated, 12)
            XCTAssertGreaterThanOrEqual(duration, 100)
            XCTAssertLessThan(duration, 140)
            XCTAssertNil(battle.snapshot.chassisAssembly)
            battle.step(seconds: tick, movement: .zero)
            XCTAssertGreaterThan(battle.snapshot.hud.elapsed, clock)
        }
    }

    func testModuleExchangeOccursAtRestAndOutsideTheCarrierOnBothClocks() throws {
        let seen = Set(ChassisPart.allCases.map { "part/\($0.rawValue)/-/1" })
        for discovered in [Set<String>(), seen] {
            let stage = try chooseFirstModule(in: makeBattle(ChassisBuild(), discovered: discovered))
            let span = stage.commitTime - stage.releaseTime
            let old = stage.moduleMotion(at: stage.releaseTime + span * 0.44)
            let new = stage.moduleMotion(at: stage.releaseTime + span * 0.54)
            XCTAssertFalse(old.showsReplacement)
            XCTAssertTrue(new.showsReplacement)
            XCTAssertEqual(old.separation, 1)
            XCTAssertEqual(new.separation, old.separation)
            XCTAssertEqual(new.turn, old.turn)
            let impact = stage.moduleMotion(at: stage.commitTime)
            XCTAssertEqual(impact.separation, 0)
            XCTAssertEqual(impact.turn, 0)
            XCTAssertEqual(impact.lockProgress, 1)
            var rebound = 0.0
            for i in 0...240 {
                let t = stage.duration * Double(i) / 240
                let motion = stage.moduleMotion(at: t)
                XCTAssertTrue((0...1).contains(motion.separation))
                if t >= stage.commitTime { rebound = max(rebound, motion.separation) }
            }
            XCTAssertGreaterThan(rebound, 0)
            XCTAssertLessThan(rebound, 0.05)
            XCTAssertEqual(stage.moduleMotion(at: stage.duration).separation, 0)
        }
    }

    func testFormZoomJoinsModuleWithoutAPullbackAndReducedMotionHasNoSwoop() throws {
        let chassis = try nearFirstForm()
        let seen = Set(ChassisPart.allCases.map { part in
            "part/\(part.rawValue)/-/\(chassis[part].rank + 1)"
        } + ["form/iskra/-/A/1"])
        for reduced in [false, true] {
            let battle = makeBattle(chassis, discovered: seen)
            battle.setChassisAssemblyReducedMotion(reduced)
            let stage = try chooseFirstModule(in: battle)
            XCTAssertEqual(stage.closeUpFocus(at: stage.duration, reducesMotion: reduced), 1)
            var commits = Set<Int>(), duration = 0
            while let current = battle.snapshot.chassisAssembly, duration < 300 {
                if current.kind == .form {
                    XCTAssertEqual(current.closeUpFocus(at: 0, reducesMotion: reduced), 1)
                }
                if let commit = battle.snapshot.chassisAssemblyCommit { commits.insert(commit.id) }
                battle.step(seconds: tick, movement: .zero)
                duration += 1
            }
            XCTAssertEqual(commits.count, 2)
            XCTAssertNil(battle.snapshot.chassisAssembly)
            XCTAssertTrue(reduced ? (80...90).contains(duration) : (202...214).contains(duration))
        }
    }

    func testPartWaveLandsOnceAtTheLockAndFormWaveHitsItsLargerRadius() throws {
        let chassis = try nearFirstForm()
        let battle = makeBattle(chassis)
        _ = try chooseFirstModule(in: battle)
        battle.deployEnemy(.skitter, at: BattlePoint(x: 155, y: 0), healthOverride: 100, allowsVariant: false)
        battle.deployEnemy(.skitter, at: BattlePoint(x: 300, y: 0), healthOverride: 100, allowsVariant: false)
        battle.deployEnemy(.skitter, at: BattlePoint(x: 390, y: 0), healthOverride: 100, allowsVariant: false)
        let outside = battle.units[2].id
        let might = battle.sustainedWeaponPower

        advance(battle, 91)
        XCTAssertNil(battle.snapshot.chassisAssemblyCommit)
        XCTAssertEqual(battle.units.map(\.health), [100, 100, 100])
        advance(battle, 1)
        let first = try XCTUnwrap(battle.snapshot.chassisAssemblyCommit)
        XCTAssertEqual(first.radius, 150)
        XCTAssertEqual(battle.units[0].health, 100 - 25 * might, accuracy: 1e-8)
        XCTAssertEqual(battle.units[0].impulse.x, 420 * (1 + battle.chassisAttributes[.kb]), accuracy: 1e-8)
        XCTAssertEqual(battle.units[1].health, 100)
        advance(battle, 131)
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit, first)
        XCTAssertEqual(battle.units[0].health, 100 - 25 * might, accuracy: 1e-8)
        advance(battle, 1)
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit?.kind, .form)
        XCTAssertEqual(battle.snapshot.chassisAssemblyCommit?.radius, 380)
        XCTAssertEqual(battle.units.map(\.id), [outside])
        XCTAssertEqual(battle.snapshot.hud.kills, 2)
    }

    func testWithdrawalCommitsAcceptedInstallationWithoutDiscoveringUnseenClips() throws {
        let battle = makeBattle(try nearFirstForm())
        let stage = try chooseFirstModule(in: battle)
        battle.deployEnemy(.skitter, at: BattlePoint(x: 220, y: 0), healthOverride: 100, allowsVariant: false)
        battle.withdraw()
        XCTAssertEqual(battle.snapshot.phase, .withdrawn)
        XCTAssertNil(battle.snapshot.chassisAssembly)
        XCTAssertNil(battle.snapshot.chassisAssemblyCommit)
        XCTAssertTrue(battle.snapshot.discoveredChassisAssemblies.isEmpty)
        var archiveChassis = stage.after
        archiveChassis.setFormAppearance(archiveChassis.resolvedFormAppearance)
        XCTAssertEqual(battle.snapshot.result?.lastCombatBuild?.chassis, archiveChassis)
        XCTAssertEqual(battle.snapshot.result?.kills, 1)
    }

    func testAssaultPrototypeUnlockWaitsForFormLock() throws {
        let modules = try [ChassisPart.head, .legs, .back, .arms].map { part in
            try XCTUnwrap(ChassisModule(part: part, rank: 2))
        }
        let battle = makeBattle(try XCTUnwrap(ChassisBuild(modules: modules)))
        _ = try chooseFirstModule(in: battle)
        XCTAssertEqual(battle.snapshot.chassis?.form, .assault)
        XCTAssertFalse(PrototypeMilestone.observed(in: battle.snapshot).contains(.reachedAssault))
        advance(battle, 223)
        XCTAssertFalse(PrototypeMilestone.observed(in: battle.snapshot).contains(.reachedAssault))
        advance(battle, 1)
        XCTAssertTrue(PrototypeMilestone.observed(in: battle.snapshot).contains(.reachedAssault))
    }

    private func nearFirstForm() throws -> ChassisBuild {
        let modules = try [ChassisPart.head, .legs, .back].map { part in
            try XCTUnwrap(ChassisModule(part: part, rank: 1))
        }
        return try XCTUnwrap(ChassisBuild(modules: modules))
    }

    private func makeBattle(_ chassis: ChassisBuild, discovered: Set<String> = [], legacy: Bool = false) -> Battle {
        var config = BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)
        if legacy { config.uses074Rules = nil }
        return Battle(seed: 72, configuration: config, armoryEnabled: true,
                      startingChassis: chassis, discoveredChassisAssemblies: discovered)
    }

    private func chooseFirstModule(in battle: Battle) throws -> ChassisAssembly {
        battle.drop(.experience, at: .zero, value: 10)
        battle.step(seconds: tick, movement: .zero)
        let module = try XCTUnwrap(battle.snapshot.armoryChoices.first {
            if case .module = $0.kind { return true }
            return false
        })
        battle.choose(module)
        if battle.snapshot.choosingChassisPart != nil {
            battle.choose(try XCTUnwrap(battle.snapshot.armoryChoices.first))
        }
        return try XCTUnwrap(battle.snapshot.chassisAssembly)
    }

    private func advance(_ battle: Battle, _ frames: Int) {
        for _ in 0..<frames { battle.step(seconds: tick, movement: .zero) }
    }
}
