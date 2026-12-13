import XCTest
@testable import IskraCore

final class GroundContactTests: XCTestCase {
    private let frame = 1.0 / 60

    private func battle(with unit: IskraCore.Unit) -> Battle {
        let battle = Battle(seed: 41, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
                            startingLoadout: RobotLoadout())
        battle.nextBossAttack = 100
        battle.units = [unit]
        return battle
    }

    private func enemy(_ kind: EnemyKind? = .brute, id: Int = 901, x: Double, speed: Double = 0) -> IskraCore.Unit {
        IskraCore.Unit(id: id, kind: kind, boss: kind == nil ? .hammer : nil, maxHealth: 20_000, speed: speed,
                       radius: kind == nil ? 34 : 15, damage: 6, position: BattlePoint(x: x, y: 0),
                       health: 20_000, shotCooldown: 100)
    }

    func testHeadOnMovementStopsAtContactAndDamageRespectsCooldown() {
        let game = battle(with: enemy(x: 80, speed: 44))
        let full = game.health
        for _ in 0..<45 {
            game.step(seconds: frame, movement: Vector2(x: 1))
            XCTAssertGreaterThanOrEqual(game.units[0].position.x - game.position.x, 29 - 1e-8)
        }
        XCTAssertEqual(game.units[0].position.x - game.position.x, 29, accuracy: 1e-8)
        XCTAssertEqual(game.health, full - 6, accuracy: 1e-8)
        let stopped = game.position
        for _ in 0..<45 { game.step(seconds: frame, movement: Vector2(x: 1)) }
        XCTAssertEqual(game.position.x, stopped.x, accuracy: 1e-8)
        XCTAssertEqual(game.health, full - 12, accuracy: 1e-8)
    }

    func testSlideAlongBossThenWalkAway() {
        let game = battle(with: enemy(nil, x: 48))
        for _ in 0..<10 {
            game.step(seconds: frame, movement: Vector2(x: 0.7, y: 0.7))
            XCTAssertGreaterThanOrEqual((game.position - game.units[0].position).length, 48 - 1e-8)
        }
        XCTAssertGreaterThan(game.position.y, 10)
        let prior = game.position
        game.step(seconds: frame, movement: Vector2(x: -1))
        XCTAssertLessThan(game.position.x, prior.x)
    }

    func testGroundDashCannotCrossBoss() {
        let game = battle(with: enemy(nil, x: 65))
        for step in 0..<20 {
            game.step(seconds: frame, movement: Vector2(x: 1), dash: step == 0)
            XCTAssertLessThanOrEqual(game.position.x, 17 + 1e-8)
        }
        XCTAssertEqual(game.position.x, 17, accuracy: 1e-8)
        XCTAssertEqual(game.units[0].position.x, 65)
    }

    func testOrdinaryPursuitDoesNotCarryStationaryHero() {
        let game = battle(with: enemy(nil, x: 56, speed: 60))
        for _ in 0..<40 { game.moveUnits(frame) }
        XCTAssertEqual(game.position, .zero)
        XCTAssertGreaterThanOrEqual(game.units[0].position.x, 48 - 1e-8)
    }

    func testWideTracksKeepRoomForHullAndStillLandRam() throws {
        let rig = try XCTUnwrap(WorkshopReadyBuild.catalog.first { $0.id == .tank }).blueprint
        let game = Battle(robot: rig.robot, seed: 41, configuration: BattleConfiguration(bossTimeScale: 1000, waveIntervalScale: 1000),
                          startingLoadout: RobotLoadout(), startingChassis: rig.chassis)
        game.units = [enemy(nil, x: 82)]
        game.nextBossAttack = 100
        var rammed = false
        for step in 0..<12 {
            game.step(seconds: frame, movement: Vector2(x: 1), dash: step == 0)
            XCTAssertGreaterThan(game.units[0].position.x - game.position.x, 58)
            rammed = rammed || game.snapshot.chassisEffects.contains { $0.mechanic == .ram && $0.kind == .impact }
        }
        XCTAssertTrue(rammed)
        XCTAssertEqual(game.snapshot.playerRadius, Battle.playerRadius)
    }

    func testMobileEnemyPinnedAgainstWallSlidesInsteadOfPushingHero() {
        let edge = Battle.halfArena - 15
        let game = battle(with: enemy(x: edge))
        game.position = BattlePoint(x: edge - 20, y: 0)
        let start = game.position
        game.moveUnits(frame)
        XCTAssertEqual(game.position, start)
        XCTAssertEqual(game.units[0].position.x, edge, accuracy: 1e-8)
        XCTAssertEqual((game.position - game.units[0].position).length, 29, accuracy: 1e-8)
    }

    func testCoincidentSpawnSeparatesWithoutMovingStandingPlayer() {
        let game = battle(with: enemy(x: 0))
        game.moveUnits(frame)
        XCTAssertEqual(game.position, .zero)
        XCTAssertEqual(game.units[0].position.length, 29, accuracy: 1e-8)
        let resolved = game.units[0].position
        game.moveUnits(frame)
        XCTAssertEqual(game.units[0].position, resolved)
    }

    func testSurroundingCrowdCannotPushHeroBackInsideHammer() {
        let game = battle(with: enemy(nil, x: 48))
        game.health = 10_000
        game.maxHealth = game.health
        for i in 0..<24 {
            var body = enemy(id: 1000 + i, x: 0, speed: 44)
            body.position = BattlePoint(angle: Double(i) * .pi / 12 + 0.4) * 45
            game.units.append(body)
        }
        var leastClearance = Double.infinity
        for step in 0..<200 {
            game.step(seconds: frame, movement: BattlePoint(angle: Double(step) * 0.06).vector)
            for body in game.units {
                let gap = (game.position - body.position).length
                leastClearance = min(leastClearance, gap - body.radius - Battle.playerRadius)
            }
        }
        XCTAssertGreaterThanOrEqual(leastClearance, -1e-8)
    }

    func testActiveSerpentJointsLeaveSpaceForPilotEvenWhenCoincident() {
        let game = Battle(map: .cryo, seed: 120)
        game.deployBoss(.serpent)
        game.nextBossAttack = 100
        game.units[0].position = BattlePoint(x: 100, y: 0)
        for i in game.units.indices.dropFirst() { game.units[i].position = game.position }
        game.moveUnits(frame)
        let joints = game.units.filter { $0.serpentJoint != nil }
        XCTAssertEqual(joints.count, 16)
        for link in joints {
            XCTAssertGreaterThanOrEqual((game.position - link.position).length, link.radius + Battle.playerRadius - 3 - 1e-8)
        }
    }

    func testPinnedPlayerCanEscapeAlongArenaBoundary() {
        let edge = Battle.halfArena - Battle.playerRadius
        let game = battle(with: enemy(nil, x: edge - 25))
        game.position = BattlePoint(x: edge, y: 0)
        game.moveUnits(frame)
        XCTAssertEqual(game.position.x, edge, accuracy: 1e-8)
        XCTAssertEqual((game.position - game.units[0].position).length, 48, accuracy: 1e-8)
    }

    func testAirborneAndMaterializingEnemiesDoNotBlockGround() {
        let game = battle(with: enemy(.drone, x: 0))
        game.moveUnits(frame)
        XCTAssertEqual(game.position, .zero)
        XCTAssertEqual(game.units[0].position, .zero)
        game.units = [enemy(nil, x: 0)]
        game.units[0].phaseUntil = 1
        game.moveUnits(frame)
        XCTAssertEqual(game.position, .zero)
        game.units[0].phaseUntil = 0
        game.moveUnits(frame)
        XCTAssertEqual(game.position.length, 48, accuracy: 1e-8)
    }
}
