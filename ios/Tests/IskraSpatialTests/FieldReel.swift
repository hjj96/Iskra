import Foundation
import XCTest
@testable import IskraCore
@testable import IskraSpatial

/// Inputs for the Build 117 reel. Runs real updates and armory choices in
/// order. No pose in this file is supplied by the recording program.
@MainActor final class FieldReel {
    enum Clip: CaseIterable {
        case rack, walker, crowd, hammer, serpent, spider, twins

        var ticks: Range<Int> {
            switch self {
            case .rack: 0..<143
            case .walker: 0..<186
            case .crowd: 0..<211
            case .hammer: 22..<202
            case .serpent: 46..<346
            case .spider: 67..<277
            case .twins: 40..<250
            }
        }

        func movement(_ tick: Int) -> Vector2 {
            let time = Double(tick)
            switch self {
            case .rack: return .zero
            case .walker: return tick > 86 ? Vector2(x: 0.6, y: -0.8) : .zero
            case .crowd:
                let angle = time / 60 * 1.9 + 1.6
                let speed = tick < 23 ? 0.02 : 0.85
                return Vector2(x: cos(angle) * speed, y: sin(angle) * speed)
            case .hammer: return Vector2(x: 0.58 * cos(time * 0.036), y: 0.38 * sin(time * 0.036))
            case .serpent:
                guard tick > 160 else { return .zero }
                return Vector2(x: 0.24 * cos(time * 0.03), y: 0.38 * sin(time * 0.03))
            case .spider:
                guard tick > 160 else { return .zero }
                return Vector2(x: 0.31 * cos(time * 0.03), y: 0.29 * sin(time * 0.03))
            case .twins:
                guard tick >= 115 else { return .zero }
                return Vector2(x: 0.72 * cos(time * 0.021), y: 0.57 * sin(time * 0.021))
            }
        }

        var dash: Int? {
            switch self {
            case .crowd: 118
            case .hammer: 132
            case .spider: 264
            case .twins: 151
            default: nil
            }
        }
    }

    static let frames = Clip.allCases.reduce(0) { $0 + $1.ticks.count }
    private var scene: BattleScene?
    private var current: Clip?
    private var cursor = 0
    private(set) var maxVisible = 0

    private static func gear() throws -> RobotLoadout {
        var gear = RobotLoadout()
        for (weapon, slot): (WeaponID, MountSlot) in [
            (.blaster, .armR), (.missiles, .shR), (.arc, .shL), (.flamer, .armL)
        ] {
            guard gear.equip(weapon, in: slot, level: weapon == .blaster ? 4 : 3) else { throw Failure.mount }
        }
        return gear
    }

    private static func chassis(spider: Bool) throws -> ChassisBuild {
        var chassis = ChassisBuild(robot: .iskra)
        for part: ChassisPart in [.head, .legs, .back, .core, .arms] {
            chassis.fit(try XCTUnwrap(ChassisModule(part: part, rank: part == .legs ? (spider ? 3 : 2) : 1,
                branch: part == .legs && spider ? .c : nil)))
        }
        return chassis
    }

    private enum Failure: Error { case mount, outOfOrder(Int), emptyFrame(Clip, Int), missing(Clip, Set<String>) }

    private static func make(_ clip: Clip) throws -> BattleScene {
        let config = BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000)
        switch clip {
        case .rack, .walker:
            let seed: UInt64 = clip == .rack ? 18 : 2
            let battle: Battle
            if clip == .rack {
                var shell = ChassisBuild(robot: .iskra)
                for part: ChassisPart in [.head, .legs, .back] {
                    shell.fit(try XCTUnwrap(ChassisModule(part: part, rank: 1)))
                }
                battle = Battle(seed: seed, configuration: config, armoryEnabled: true, startingChassis: shell)
            } else {
                battle = Battle(seed: seed, configuration: config, armoryEnabled: true,
                                startingLoadout: try gear(), startingChassis: try chassis(spider: false))
            }
            battle.drop(.experience, at: .zero, value: 10)
            battle.step(seconds: 1.0 / 60, movement: .zero)
            return BattleScene(map: .rust, robot: .iskra, seed: seed, restoredBattle: battle)
        case .crowd, .twins, .hammer:
            let trial: WorkshopPracticeScenario = clip == .crowd ? .encirclement : clip == .twins ? .twins : .boss
            var gear = RobotLoadout()
            for item: WeaponID in [.blaster, .flamer, .missiles, .arc, .shock, .nanites] {
                guard gear.equip(item, level: 3) else { throw Failure.mount }
            }
            let shell = clip == .crowd ? try chassis(spider: true) : nil
            return BattleScene(map: trial.map, robot: .iskra, seed: 7071, startingLoadout: gear, sandbox: true,
                               startingChassis: shell, startingPracticeScenario: trial, startingDuelArmor: .titan)
        case .serpent, .spider:
            let map: MapID = clip == .serpent ? .cryo : .hive
            let battle = Battle(map: map, robot: .iskra, seed: 42, configuration: config,
                                armoryEnabled: true, startingLoadout: try gear())
            battle.deployBoss(clip == .serpent ? .serpent : .arachna,
                campaignEntry: clip == .serpent ? .init(x: -54, y: -135) : .init(x: 34, y: 151))
            return BattleScene(map: map, robot: .iskra, seed: 42, restoredBattle: battle)
        }
    }

    private func start(_ clip: Clip) async throws {
        close()
        let next = try Self.make(clip)
        scene = next
        current = clip
        await next.prepareForDisplay()
        next.attach(size: CGSize(width: 390, height: 390 * 16.0 / 9))
        next.setCombatControlInsets(top: 112, bottom: 113)
        next.setSuspended(false)
        if clip == .rack {
            next.chooseArmory(try XCTUnwrap(next.currentSnapshot.armoryChoices.first {
                if case .equip(.missiles, _) = $0.kind { return true }
                return false
            }))
        } else if clip == .walker {
            next.chooseArmory(try XCTUnwrap(next.currentSnapshot.armoryChoices.first { $0.kind == .module(.legs) }))
            next.chooseArmory(try XCTUnwrap(next.currentSnapshot.armoryChoices.first { $0.kind == .branch(.legs, .c) }))
        }
    }

    func close() {
        scene?.detach()
        scene = nil
        current = nil
    }

    /// The caller consumes this frame before requesting the next one.
    func frame(_ index: Int) async throws -> SpatialFrame {
        guard cursor == index, index < Self.frames else { throw Failure.outOfOrder(index) }
        var offset = index
        for clip in Clip.allCases {
            if offset >= clip.ticks.count {
                offset -= clip.ticks.count
                continue
            }
            if current != clip { try await start(clip) }
            let game = try XCTUnwrap(scene)
            let last = clip.ticks.lowerBound + offset
            for tick in (offset == 0 ? 0 : last)...last {
                let input = clip.movement(tick)
                game.pollGamepad = { input }
                if tick == clip.dash { game.requestDash() }
                game.update(1 + Double(tick) / 60)
                maxVisible = max(maxVisible, game.visibleModels)
                guard game.missingModels.isEmpty else { throw Failure.missing(clip, game.missingModels) }
                let state = game.currentSnapshot
                if state.phase == .choosingUpgrade && game.fittingMount == nil {
                    if let choice = state.armoryChoices.first { game.chooseArmory(choice) }
                    else if let choice = state.upgradeChoices.first { game.chooseUpgrade(choice) }
                }
                if tick.isMultiple(of: 4) { await Task.yield() }
            }
            guard !game.frame.mesh.solids.isEmpty && !game.frame.mesh.edges.isEmpty else {
                throw Failure.emptyFrame(clip, last)
            }
            cursor += 1
            return game.frame
        }
        throw Failure.outOfOrder(index)
    }
}

final class FieldReelTests: XCTestCase {
    @MainActor func testTimedGameplay() async throws {
        XCTAssertEqual(FieldReel.frames, 24 * 60)
        let reel = FieldReel()
        defer { reel.close() }
        var samples = 0
        for index in 0..<FieldReel.frames {
            let frame = try await reel.frame(index)
            if index.isMultiple(of: 10) {
                XCTAssertTrue(frame.span.width.isFinite && frame.span.width > 0)
                XCTAssertGreaterThan(frame.mesh.solids.count, 1000)
                samples += 1
            }
        }
        XCTAssertEqual(samples, 144)
        XCTAssertEqual(reel.maxVisible, 40)
    }
}
