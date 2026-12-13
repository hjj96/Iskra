import XCTest
@testable import IskraCore

final class SerpentTests: XCTestCase {
    func testSpawnAndFollowRetainSixteenIndividualLinks() {
        let battle = fixture()
        let joints = battle.units.dropFirst()
        XCTAssertEqual(joints.count, 16)
        XCTAssertEqual(joints.compactMap { $0.serpentJoint?.index }, Array(0..<16))
        XCTAssertEqual(battle.snapshot.enemies.compactMap { $0.serpentBody?.joint }, Array(0..<16))
        for (index, link) in joints.enumerated() {
            XCTAssertEqual(link.radius, 17)
            XCTAssertEqual(link.damage, battle.units[0].damage * 0.7, accuracy: 1e-8)
            XCTAssertEqual(link.shotCooldown, 2 + Double(index) * 0.25, accuracy: 1e-8)
            XCTAssertEqual(link.serpentJoint?.previous, battle.units[index].id)
        }
        battle.units[0].position.x = 100
        advance(battle)
        XCTAssertEqual(battle.units[1].position.x, 78, accuracy: 1e-8)
        XCTAssertEqual(battle.units[2].position.x, 0, accuracy: 1e-8)
        advance(battle)
        XCTAssertEqual(battle.units[2].position.x, 56, accuracy: 1e-8)
        XCTAssertEqual(battle.units[3].position.x, 0, accuracy: 1e-8)
    }

    func testPhaseVenomCadenceAndVisibility() {
        for (fraction, count) in [(1.0, 5), (0.50, 8), (0.25, 16)] {
            let battle = fixture()
            battle.units[0].health *= fraction
            for i in 1...16 { battle.units[i].shotCooldown = 0 }
            let viewport = PrototypeOverdriveViewport(center: .init(), halfExtent: .init(x: 60, y: 60))
            advance(battle, viewport: viewport)
            let shots = battle.snapshot.projectiles.filter(\.isSerpentVenom)
            XCTAssertEqual(shots.count, count)
            XCTAssertTrue(shots.allSatisfy { $0.side == .hostile && $0.radius == 6 })
            XCTAssertTrue(battle.units.dropFirst().allSatisfy {
                fraction < 0.33 ? (2.8...4.4).contains($0.shotCooldown) : (3.5...5.5).contains($0.shotCooldown)
            })
            battle.moveShots(0.10)
            for round in battle.snapshot.projectiles.filter(\.isSerpentVenom) {
                XCTAssertEqual(round.position.x, 15, accuracy: 1e-8)
            }
        }
        let battle = fixture()
        for i in 1...16 { battle.units[i].shotCooldown = 0 }
        let offscreen = PrototypeOverdriveViewport(center: .init(x: 300, y: 300), halfExtent: .init(x: 40, y: 40))
        advance(battle, viewport: offscreen)
        XCTAssertFalse(battle.snapshot.projectiles.contains(where: \.isSerpentVenom))
        XCTAssertGreaterThan(battle.units[2].shotCooldown, 3.4)
    }

    func testStandardBattleStepUpdatesJointsAndResolvesVenomContact() {
        let battle = fixture()
        battle.units[0].position.x = 100
        battle.moveUnits(1.0 / 60)
        XCTAssertEqual(battle.units[1].position.x, 78, accuracy: 1e-8)

        battle.position = .zero
        let health = battle.health
        battle.addShot(side: .hostile, from: BattlePoint(x: 18, y: 0), direction: .zero,
                       speed: 0, damage: 10, life: 4, radius: 6, serpentVenom: true)
        battle.moveShots(1.0 / 60)
        XCTAssertEqual(battle.health, health)
        battle.addShot(side: .hostile, from: BattlePoint(x: 15, y: 0), direction: .zero,
                       speed: 0, damage: 10, life: 4, radius: 6, serpentVenom: true)
        battle.moveShots(1.0 / 60)
        XCTAssertLessThan(battle.health, health)
    }

    func testLoopSuppressionPausesShotsAndContactWhileBodyStillArticulates() {
        let battle = fixture()
        battle.position.x = 5
        battle.units[0].position.x = 70
        let before = battle.units[2].shotCooldown
        var contacts: [Double] = []
        battle.advanceSerpentBody(0.1, frozen: false, suppressed: true, viewport: nil) { damage, _ in
            contacts.append(damage)
        }
        XCTAssertTrue(contacts.isEmpty)
        XCTAssertEqual(battle.units[2].shotCooldown, before)
        XCTAssertEqual(battle.units[1].position.x, 48, accuracy: 1e-8)
        battle.advanceSerpentBody(0.1, frozen: true, suppressed: false, viewport: nil) { damage, _ in
            contacts.append(damage)
        }
        XCTAssertTrue(contacts.isEmpty)
        XCTAssertEqual(battle.units[2].shotCooldown, before - 0.1, accuracy: 1e-8)
        battle.advanceSerpentBody(0.1, frozen: false, suppressed: false, viewport: nil) { damage, _ in
            contacts.append(damage)
        }
        XCTAssertFalse(contacts.isEmpty)
        XCTAssertTrue(contacts.allSatisfy { abs($0 - battle.units[0].damage * 0.7) < 1e-8 })
    }

    func testBodyHitsRedirectOncePerSourceAndRespectHeadInvulnerability() {
        let battle = fixture()
        let initialHP = battle.units[0].health
        battle.applyWeaponDamage(10, to: 1, critical: false, source: .weapon(.beltgun))
        battle.applyWeaponDamage(10, to: 2, critical: false, source: .weapon(.beltgun))
        XCTAssertEqual(battle.units[0].health, initialHP - 6, accuracy: 1e-8)
        battle.applyWeaponDamage(10, to: 2, critical: false, source: .weapon(.arc))
        XCTAssertEqual(battle.units[0].health, initialHP - 12, accuracy: 1e-8)
        battle.applyWeaponDamage(10, to: 0, critical: false, source: .weapon(.arc))
        XCTAssertEqual(battle.units[0].health, initialHP - 22, accuracy: 1e-8)
        battle.time = 0.12
        battle.applyWeaponDamage(10, to: 4, critical: false, source: .weapon(.beltgun))
        XCTAssertEqual(battle.units[0].health, initialHP - 28, accuracy: 1e-8)
        battle.time = 0.24
        battle.units[0].phaseUntil = 2
        battle.damageUnit(at: 3, amount: 40)
        XCTAssertEqual(battle.units[0].health, initialHP - 28, accuracy: 1e-8)
        XCTAssertTrue(battle.units.dropFirst().allSatisfy { $0.health == 1 })
        XCTAssertEqual(battle.snapshot.enemies.first { $0.serpentBody?.joint == 2 }?.serpentBody?.hitFlash, 1)
    }

    func testHeadDestructionClearsTheWholeBodyForOneKill() {
        let battle = fixture()
        let head = battle.units[0].id
        let links = battle.units.dropFirst().map(\.id)
        battle.units[0].health = 0
        battle.reapDestroyedUnits()
        XCTAssertTrue(battle.snapshot.enemies.isEmpty)
        XCTAssertEqual(battle.snapshot.hud.kills, 1)
        let events = battle.snapshot.visualEvents
        let jointBreaks = events.filter { $0.kind == .enemyBreak }
        XCTAssertEqual(jointBreaks.compactMap { $0.bossBreak?.actorID }, links)
        XCTAssertTrue(jointBreaks.allSatisfy { $0.bossBreak?.boss == .serpent && $0.bossBreak?.parentID == head })
        let headBreaks = events.filter { $0.kind == .bossBreak }
        XCTAssertEqual(headBreaks.map(\.bossBreak), [BossBreakPresentation(actorID: head, boss: .serpent, parentID: nil)])
        XCTAssertTrue(events.allSatisfy { $0.time == battle.snapshot.visualTime })
    }

    func testAssemblySuppressesContactAndStaggersTheTail() throws {
        let battle = Battle(map: .cryo, seed: 777, armoryEnabled: true)
        battle.deployBoss(.serpent)
        battle.position = battle.units[0].position
        battle.time = 1.1
        let joints = battle.snapshot.enemies.compactMap(\.serpentBody)
        let first = try XCTUnwrap(joints.first?.assembly)
        let last = try XCTUnwrap(joints.last?.assembly)
        XCTAssertGreaterThan(first, last)
        XCTAssertEqual(last, 0)
        var contacted = false
        battle.advanceSerpentBody(0.1, frozen: false, suppressed: false, viewport: nil) { _, _ in contacted = true }
        XCTAssertFalse(contacted)
    }

    private func fixture() -> Battle {
        let battle = Battle(map: .cryo, seed: 120)
        battle.deployBoss(.serpent)
        for i in battle.units.indices { battle.units[i].position = .zero }
        battle.position.x = 400
        return battle
    }

    private func advance(_ battle: Battle, viewport: PrototypeOverdriveViewport? = nil) {
        battle.advanceSerpentBody(1.0 / 60, frozen: false, suppressed: false, viewport: viewport) { _, _ in }
    }
}
