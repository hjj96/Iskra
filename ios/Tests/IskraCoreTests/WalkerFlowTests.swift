import XCTest
@testable import IskraCore

final class WalkerFlowTests: XCTestCase {
    func testRowsClearEachOtherInProjection() {
        for rate in [30,60,120] {
            for y in [false,true] {
                let game = Battle(seed:1,sandbox:true)
                let center = BattlePoint(x:80,y:100)
                game.deployEnemy(.skitter, at:center)
                game.deployEnemy(.skitter, at:center + BattlePoint(x:y ? 0:14,y:y ? 14:0))
                for _ in 0..<rate {
                    game.separateWalkers(dt:1.0/Double(rate),carried:[])
                }
                let span = (game.units[0].position-game.units[1].position).length
                XCTAssertGreaterThan(span,y ? 32:27)
                XCTAssertLessThan(span,y ? 34:28)
            }
        }
    }

    func testColumnCanBreakEitherSideOfThePilotWithoutClippingOrTeleporting() {
        for rate in [30,60,120] {
            let game = Battle(seed:11,sandbox:true)
            for i in 0..<8 { game.deployEnemy(.skitter, at:BattlePoint(x:Double(i)*14 + 23,y:0)) }
            let step = 1.0 / Double(rate)
            for _ in 0..<rate {
                let start = game.units.map(\.position)
                game.separateWalkers(dt:step,carried:[])
                for (i,u) in game.units.enumerated() {
                    XCTAssertGreaterThanOrEqual(u.position.length,u.bodyReach(padding:game.chassisPadding) - 0.00001)
                    XCTAssertLessThanOrEqual((u.position - start[i]).length,step * 148.01)
                }
            }
            XCTAssertGreaterThan(game.units.map { abs($0.position.y) }.max() ?? 0,10)
            for (i,u) in game.units.enumerated() {
                for v in game.units.dropFirst(i+1) {
                    XCTAssertGreaterThan((u.position-v.position).length, u.radius+v.radius)
                }
            }
        }
    }

    func testStationaryPilotCanStillBeHitThroughCrowd() {
        let game = Battle(seed:19,configuration:SharedSortie.configuration)
        let before = game.snapshot.hud.health
        for i in 0..<10 {
            game.deployEnemy(.skitter,at:BattlePoint(angle:Double(i) * 0.628) * 63)
        }
        for _ in 0..<60 {
            game.time += 1.0/60
            game.moveUnits(1.0/60)
        }
        XCTAssertEqual(game.position,.zero)
        XCTAssertLessThan(game.snapshot.hud.health,before)
        for u in game.units {
            XCTAssertGreaterThanOrEqual(u.position.length,u.bodyReach(padding:game.chassisPadding) - 0.00001)
        }
    }
}
