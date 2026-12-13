import XCTest
@testable import IskraCore

final class HiveCorePresentationTests: XCTestCase {
    private let frame = 1.0 / 60
    private let coreID = 1
    private let playerStart = BattlePoint(x: 540, y: -140)

    func testCoreShieldNodesTrackClockwiseSlotsAndPauseTheirOrbitWhenDisabled() throws {
        let battle = encounter(health: 250)
        battle.step(seconds: frame, movement: .zero)
        let born = battle.snapshot.coreShieldLinks
        XCTAssertEqual(born.count, 4)
        XCTAssertTrue(born.allSatisfy { $0.nodePosition == $0.hostPosition })

        battle.step(seconds: frame, movement: .zero)
        let initial = battle.snapshot.coreShieldLinks
        XCTAssertEqual(initial.map(\.id), born.map(\.id))
        for (slot, link) in initial.enumerated() {
            let heading = -Double(slot) * .pi / 2
            let center = point(link.hostPosition)
            let targetOffset = BattlePoint(angle: heading - 0.9 * frame) * 120
            let expected = center + targetOffset * (frame * 6)
            XCTAssertEqual(link.nodePosition.x, expected.x, accuracy: 1e-8)
            XCTAssertEqual(link.nodePosition.y, expected.y, accuracy: 1e-8)
        }

        let freezeNode = try XCTUnwrap(battle.units.firstIndex { $0.id == initial.first?.id })
        let stunNode = try XCTUnwrap(battle.units.firstIndex { $0.id == initial.last?.id })
        battle.units[freezeNode].freezeUntil = battle.snapshot.hud.elapsed + 0.3
        battle.units[stunNode].stun = 0.3
        advance(battle, until: 0.20)
        let locallyPaused = battle.snapshot.coreShieldLinks
        XCTAssertEqual(locallyPaused.first, initial.first)
        XCTAssertEqual(locallyPaused.last, initial.last)
        XCTAssertNotEqual(locallyPaused.dropFirst().first?.nodePosition, initial.dropFirst().first?.nodePosition)

        freeze(battle, duration: 0.6)
        let globallyPaused = battle.snapshot.coreShieldLinks
        let pausedAt = battle.snapshot.hud.elapsed
        advance(battle, until: pausedAt + 0.5)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertEqual(battle.snapshot.coreShieldLinks, globallyPaused)
        advance(battle, until: pausedAt + 0.7)
        XCTAssertNotEqual(battle.snapshot.coreShieldLinks.first?.nodePosition, globallyPaused.first?.nodePosition)
        XCTAssertNotEqual(battle.snapshot.coreShieldLinks.last?.nodePosition, globallyPaused.last?.nodePosition)
    }

    func testCoreShieldNodeHitFlashAndLethalEventFollowCommittedDamage() throws {
        let battle = encounter(health: 250)
        battle.step(seconds: frame, movement: .zero)
        let nodeID = try XCTUnwrap(battle.snapshot.coreShieldLinks.first?.id)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.id == nodeID })
        func link() throws -> CoreShieldLinkState {
            try XCTUnwrap(battle.snapshot.coreShieldLinks.first { $0.id == nodeID })
        }

        XCTAssertTrue(battle.damageUnit(at: index, amount: 1))
        XCTAssertEqual(try link().hitFlashRemaining, 0)
        advance(battle, until: 0.20)
        XCTAssertTrue(battle.damageUnit(at: index, amount: 1))
        XCTAssertEqual(try link().hitFlashRemaining, 0.07, accuracy: 1e-8)
        advance(battle, until: 0.30)
        XCTAssertTrue(battle.damageUnit(at: index, amount: 1))
        XCTAssertEqual(try link().hitFlashRemaining, 0)
        advance(battle, until: 0.44)
        XCTAssertTrue(battle.damageUnit(at: index, amount: 1))
        XCTAssertEqual(try link().hitFlashRemaining, 0.07, accuracy: 1e-8)

        let origin = try link().nodePosition
        try destroyNode(nodeID, in: battle)
        XCTAssertEqual(battle.snapshot.visualEvents.filter { $0.kind == .hiveCoreNodeBreak }.count, 1)
        battle.step(seconds: frame, movement: .zero)
        let snapshot = battle.snapshot
        let breaks = snapshot.visualEvents.filter { $0.kind == .hiveCoreNodeBreak }
        XCTAssertEqual(breaks.count, 1)
        XCTAssertEqual(breaks.first?.position, origin)
        XCTAssertEqual(breaks.first?.radius, 16)
        XCTAssertFalse(snapshot.coreShieldLinks.contains { $0.id == nodeID })
        XCTAssertFalse(snapshot.visualEvents.contains { $0.kind == .enemyBreak && $0.position == origin })
        XCTAssertFalse(snapshot.hud.bossVulnerable)
    }

    func testCoreShieldNodeExecutedByGravityFieldEmitsOneBreak() throws {
        let mount = try XCTUnwrap(EquippedWeapon(weapon: .gravity, slot: .back))
        let loadout = try XCTUnwrap(RobotLoadout(weapons: [mount]))
        let battle = encounter(health: 250, loadout: loadout)
        battle.step(seconds: frame, movement: .zero)
        let node = try XCTUnwrap(battle.snapshot.coreShieldLinks.first)
        let index = try XCTUnwrap(battle.units.firstIndex { $0.id == node.id })
        battle.units[index].health = 1
        battle.addField(WeaponField(id: 190, mount: mount, behavior: .gravity, center: point(node.nodePosition),
                                    duration: 1, radius: 24, damage: 0, execute: 0.1))

        battle.runArmory(frame, walked: 0, walkingDirection: .zero)
        XCTAssertEqual(battle.units[index].health, 0)
        XCTAssertEqual(battle.snapshot.visualEvents.filter { $0.kind == .hiveCoreNodeBreak }.count, 1)
        battle.reapDestroyedUnits()
        let breaks = battle.snapshot.visualEvents.filter { $0.kind == .hiveCoreNodeBreak }
        XCTAssertEqual(breaks.count, 1)
        XCTAssertEqual(breaks.first?.position, node.nodePosition)
        XCTAssertEqual(battle.snapshot.coreShieldLinks.count, 3)
    }

    func testCoreOwnerCleanupDoesNotEmitShieldNodeBreaks() {
        let battle = encounter(health: 250)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.snapshot.coreShieldLinks.count, 4)
        XCTAssertTrue(battle.damageUnit(at: 0, amount: 10_000))
        battle.step(seconds: frame, movement: .zero)
        XCTAssertTrue(battle.snapshot.coreShieldLinks.isEmpty)
        XCTAssertFalse(battle.snapshot.enemies.contains { $0.kind == .coreNode })
        XCTAssertFalse(battle.snapshot.visualEvents.contains { $0.kind == .hiveCoreNodeBreak })
    }

    func testCorePoseFollowsHealthPhaseAndLastLiveShieldNodeOpensArmor() throws {
        let battle = encounter(health: 601)
        battle.step(seconds: frame, movement: .zero)
        let first = try XCTUnwrap(battle.snapshot.hiveCorePose)
        XCTAssertEqual(first.actorID, coreID)
        XCTAssertEqual(first.phase, 1)
        XCTAssertEqual(first.armorGap, 1.5, accuracy: 1e-8)
        XCTAssertEqual(first.vent, 0)
        XCTAssertNil(battle.snapshot.hiveCoreShieldHalo)

        battle.units[0].health = 600
        battle.step(seconds: frame, movement: .zero)
        let second = try XCTUnwrap(battle.snapshot.hiveCorePose)
        XCTAssertEqual(second.phase, 2)
        XCTAssertEqual(second.armorGap, 7 + sin(second.modelTime * 2) * 1.2, accuracy: 1e-8)
        XCTAssertEqual(second.vent, 0)
        XCTAssertNil(battle.snapshot.hiveCoreShieldHalo)

        battle.units[0].health = 250
        battle.step(seconds: frame, movement: .zero)
        let shielded = try XCTUnwrap(battle.snapshot.hiveCorePose)
        let halo = try shieldHalo(in: battle.snapshot, count: 4)
        XCTAssertEqual(shielded.phase, 3)
        XCTAssertEqual(shielded.armorGap, 14 + sin(shielded.modelTime * 3) * 2.5, accuracy: 1e-8)
        XCTAssertEqual(shielded.vent, 0)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Разбейте узлы щита · осталось 4 из 4")

        freeze(battle, duration: 4)
        for id in halo.nodeIDs.dropLast() { try destroyNode(id, in: battle) }
        battle.step(seconds: frame, movement: .zero)
        let last = try shieldHalo(in: battle.snapshot, count: 1)
        XCTAssertEqual(Set(last.nodeIDs), Set(halo.nodeIDs.suffix(1)))
        XCTAssertEqual(battle.snapshot.hiveCorePose?.vent, 0)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.hint, "Разбейте узлы щита · осталось 1 из 4")

        try destroyNode(try XCTUnwrap(last.nodeIDs.first), in: battle)
        battle.step(seconds: frame, movement: .zero)
        let openedAt = battle.snapshot.hud.elapsed
        XCTAssertNil(battle.snapshot.hiveCoreShieldHalo)
        XCTAssertTrue(battle.snapshot.coreShieldLinks.isEmpty)
        XCTAssertEqual(battle.snapshot.hud.bossCue?.title, "Реактор открыт")
        advance(battle, until: openedAt + 0.12)
        let exposing = try XCTUnwrap(battle.snapshot.hiveCorePose)
        XCTAssertGreaterThan(exposing.vent, 0)
        XCTAssertLessThan(exposing.vent, 1)
        advance(battle, until: openedAt + 0.48)
        let exposed = try XCTUnwrap(battle.snapshot.hiveCorePose)
        XCTAssertEqual(exposed.vent, 1, accuracy: 1e-8)
        XCTAssertGreaterThan(exposed.armorGap, shielded.armorGap + 7)
        advance(battle, until: openedAt + 1.58)
        let closing = try XCTUnwrap(battle.snapshot.hiveCorePose)
        XCTAssertGreaterThan(closing.vent, 0)
        XCTAssertLessThan(closing.vent, exposed.vent)
        advance(battle, until: openedAt + 1.70)
        XCTAssertEqual(battle.snapshot.hiveCorePose?.vent, 0)
        XCTAssertGreaterThan(battle.snapshot.hud.fieldFreezeRemaining, 0)
        XCTAssertNil(battle.snapshot.hiveCoreShieldHalo)
    }

    func testOrdinaryCoreSweepUsesTheSameTwoRaysForLightAndTheWiderDamageFootprint() throws {
        let battle = encounter(health: 500)
        advance(battle, until: 2.57)
        let warning = battle.snapshot.telegraphs.filter { $0.kind == .coreRay }
        XCTAssertEqual(warning.count, 2)
        XCTAssertTrue(warning.allSatisfy { !$0.isActive })
        XCTAssertNil(battle.snapshot.hiveCoreSweep)
        XCTAssertEqual(battle.snapshot.hiveCorePose?.laserOn, false)

        advance(battle, until: 3.80)
        let active = battle.snapshot
        let sweep = try XCTUnwrap(active.hiveCoreSweep)
        XCTAssertEqual(sweep.ownerID, coreID)
        XCTAssertTrue(try XCTUnwrap(active.hiveCorePose).laserOn)
        XCTAssertEqual(sweep.opticalWidth, 30 + sin(active.hud.elapsed * 50) * 3, accuracy: 1e-8)
        XCTAssertEqual(sweep.collisionWidth, 30 + 2 * Battle.playerRadius * 0.6, accuracy: 1e-8)
        XCTAssertEqual(sweep.rays.count, 2)
        XCTAssertEqual(Set(sweep.rays.map(\.id)), Set(warning.map(\.id)))
        let core = try XCTUnwrap(active.enemies.first { $0.id == coreID })
        let activeMarks = active.telegraphs.filter { $0.kind == .coreRay && $0.isActive }
        XCTAssertEqual(activeMarks.count, 2)
        for ray in sweep.rays {
            let mark = try XCTUnwrap(activeMarks.first { $0.id == ray.id })
            guard case .lane(let origin, let end, let width) = mark.shape else { return XCTFail("Expected a sweep lane") }
            XCTAssertEqual(ray.origin, core.position)
            XCTAssertEqual(ray.origin, origin)
            XCTAssertEqual(ray.end, end)
            XCTAssertEqual((point(end) - point(origin)).length, 720, accuracy: 1e-8)
            XCTAssertEqual(width, sweep.collisionWidth, accuracy: 1e-8)
        }
        let first = try XCTUnwrap(sweep.rays.first)
        let second = try XCTUnwrap(sweep.rays.last)
        XCTAssertEqual((point(first.end) + point(second.end) - point(first.origin) * 2).length, 0, accuracy: 1e-8)

        // At this distance one sweep tick moves the ray under two units; the samples
        // stay outside the footprint and between the light and damage edges, respectively.
        let origin = point(first.origin)
        let axis = (point(first.end) - origin).normalized()
        battle.position = origin + axis * 100 + axis.perpendicular * 28
        battle.immunity = 0
        let health = battle.health
        battle.step(seconds: frame, movement: .zero)
        XCTAssertEqual(battle.health, health, accuracy: 1e-8)
        battle.position = origin + axis * 100 + axis.perpendicular * 20
        battle.step(seconds: frame, movement: .zero)
        XCTAssertLessThan(battle.health, health)
    }

    func testFreezeKeepsTheFiringRaysStillWhileTheCoreModelRotates() throws {
        let battle = encounter(health: 500)
        advance(battle, until: 3.80)
        freeze(battle, duration: 0.75)
        let start = battle.snapshot
        let pose = try XCTUnwrap(start.hiveCorePose)
        let rays = try XCTUnwrap(start.hiveCoreSweep)
        let elapsed = start.hud.elapsed
        advance(battle, until: elapsed + 0.35)
        let frozen = battle.snapshot
        let movingModel = try XCTUnwrap(frozen.hiveCorePose)
        let heldRays = try XCTUnwrap(frozen.hiveCoreSweep)
        XCTAssertGreaterThan(frozen.hud.fieldFreezeRemaining, 0)
        XCTAssertTrue(movingModel.laserOn)
        XCTAssertEqual(heldRays.rays, rays.rays)
        XCTAssertEqual(heldRays.collisionWidth, rays.collisionWidth)
        XCTAssertEqual(heldRays.opticalWidth, 30 + sin(frozen.hud.elapsed * 50) * 3, accuracy: 1e-8)
        XCTAssertGreaterThan(movingModel.modelTime, pose.modelTime)
        XCTAssertGreaterThan(abs(movingModel.rotation - pose.rotation), 0.3)

        advance(battle, until: elapsed + 0.84)
        let thaw = battle.snapshot
        let next = try XCTUnwrap(thaw.hiveCoreSweep)
        XCTAssertEqual(thaw.hud.fieldFreezeRemaining, 0)
        XCTAssertEqual(next.rays.map(\.id), rays.rays.map(\.id))
        let first = try XCTUnwrap(rays.rays.first)
        let after = try XCTUnwrap(next.rays.first)
        let turn = (point(after.end) - point(after.origin)).direction - (point(first.end) - point(first.origin)).direction
        let angle = abs(atan2(sin(turn), cos(turn)))
        XCTAssertGreaterThan(angle, 0.03)
        XCTAssertLessThan(angle, 0.12)

        advance(battle, until: 6.72)
        XCTAssertNil(battle.snapshot.hiveCoreSweep)
        XCTAssertEqual(battle.snapshot.hiveCorePose?.laserOn, false)
        XCTAssertTrue(battle.snapshot.hud.bossVulnerable)
    }

    func testActiveShieldNodeRaysDoNotUseTheOrdinaryCoreLaserPoseOrClock() throws {
        let battle = encounter(health: 250)
        battle.position = BattlePoint(x: 120, y: 100)
        battle.step(seconds: frame, movement: .zero)
        XCTAssertFalse(battle.snapshot.telegraphs.contains { $0.kind == .coreRay })
        while !battle.snapshot.telegraphs.contains(where: { $0.kind == .coreRay }), battle.snapshot.hud.elapsed < 0.20 {
            battle.step(seconds: frame, movement: .zero)
        }
        let warned = battle.snapshot
        let stillModel = try XCTUnwrap(warned.hiveCorePose)
        let rays = warned.telegraphs.filter { $0.kind == .coreRay }
        XCTAssertEqual(rays.count, 2)
        XCTAssertTrue(rays.allSatisfy { !$0.isActive })
        let first = try XCTUnwrap(rays.first)
        guard case .lane(let origin, _, _) = first.shape else { return XCTFail("Expected deployed node ray") }
        let link = try XCTUnwrap(warned.coreShieldLinks.first { $0.nodePosition == origin })
        XCTAssertGreaterThanOrEqual((point(origin) - point(link.hostPosition)).length, 32)

        advance(battle, until: warned.hud.elapsed + 1.36)
        let active = battle.snapshot
        let pose = try XCTUnwrap(active.hiveCorePose)
        XCTAssertTrue(active.telegraphs.contains { $0.kind == .coreRay && $0.isActive })
        XCTAssertNil(active.hiveCoreSweep)
        XCTAssertFalse(pose.laserOn)
        XCTAssertEqual(pose.vent, 0)
        XCTAssertGreaterThan(pose.modelTime, stillModel.modelTime)
        XCTAssertEqual(pose.rotation, stillModel.rotation)
        _ = try shieldHalo(in: active, count: 4)
    }

    private func shieldHalo(in snapshot: BattleSnapshot, count: Int) throws -> HiveCoreShieldHaloState {
        let core = try XCTUnwrap(snapshot.enemies.first { $0.id == coreID })
        let halo = try XCTUnwrap(snapshot.hiveCoreShieldHalo)
        let nodeIDs = Set(snapshot.enemies.filter { $0.kind == .coreNode && $0.health > 0 }.map(\.id))
        XCTAssertTrue(core.isGuarded)
        XCTAssertEqual(halo.ownerID, core.id)
        XCTAssertEqual(halo.center, core.position)
        XCTAssertEqual(halo.radius, core.radius * 1.25, accuracy: 1e-8)
        XCTAssertEqual(halo.nodeIDs.count, count)
        XCTAssertEqual(Set(halo.nodeIDs), nodeIDs)
        XCTAssertEqual(Set(halo.nodeIDs), Set(snapshot.coreShieldLinks.map(\.id)))
        return halo
    }

    private func destroyNode(_ id: Int, in battle: Battle) throws {
        let index = try XCTUnwrap(battle.units.firstIndex { $0.id == id && $0.kind == .coreNode })
        XCTAssertTrue(battle.damageUnit(at: index, amount: 1_000))
    }

    private func point(_ vector: Vector2) -> BattlePoint { BattlePoint(x: vector.x, y: vector.y) }

    private func freeze(_ battle: Battle, duration: Double) {
        battle.drop(.freeze, at: battle.position, value: duration)
        battle.step(seconds: frame, movement: .zero)
    }

    private func advance(_ battle: Battle, until time: Double) {
        while battle.snapshot.hud.elapsed + 1e-8 < time, battle.snapshot.phase == .playing {
            battle.step(seconds: frame, movement: .zero)
        }
    }

    private func encounter(health: Double, loadout: RobotLoadout? = nil) -> Battle {
        let battle = Battle(map: .hive, seed: 39, configuration: BattleConfiguration(waveIntervalScale: 1_000),
                            startingLoadout: loadout)
        let core = MapID.hive.bossDefinition(.core)
        battle.position = playerStart
        battle.units = [IskraCore.Unit(id: coreID, kind: nil, boss: .core, maxHealth: 1_000, speed: 0,
                                      radius: core.radius, damage: core.contactDamage, position: BattlePoint(x: -160, y: 0),
                                      health: health, shotCooldown: 0)]
        return battle
    }
}
