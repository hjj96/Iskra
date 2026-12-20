import XCTest
@testable import IskraCore

final class ReactorDriveTests: XCTestCase {
    private func fixture(_ rank: Int, branch: ChassisBranchID, enabled: Bool) throws -> Battle {
        var build = ChassisBuild()
        build.fit(try XCTUnwrap(ChassisModule(part:.core,rank:rank,branch:rank<3 ? nil : branch)))
        return Battle(seed:123,configuration:.init(waveIntervalScale:900, evolutionRules:enabled),
                      startingLoadout: .init(), startingChassis:build)
    }

    func testCoreRankOwnsTheReactorAndOnlyUpdatedRunsReceiveChargeRate() throws {
        for branch in [ChassisBranchID.a,.b,.c,.d,.e] {
            var lastBonus = -1
            for rank in 0...5 {
                let current = try fixture(rank,branch:branch,enabled:true)
                let old = try fixture(rank,branch:branch,enabled:false)
                let reactor = try XCTUnwrap(current.snapshot.chassis?.reactor)
                XCTAssertEqual(reactor.rank,rank)
                XCTAssertGreaterThan(reactor.bonusPercent,lastBonus)
                lastBonus = reactor.bonusPercent
                for battle in [current,old] {
                    battle.step(seconds:1.0/60,movement:.zero)
                }
                let gain = current.snapshot.hud.overdriveProgress - old.snapshot.hud.overdriveProgress
                XCTAssertEqual(gain,0.12/60/100 * reactor.chargeBonus,accuracy:1e-10)
            }
        }
        XCTAssertEqual(ReactorDrive(rank:999).bonusPercent,12)
        XCTAssertEqual(ReactorDrive(rank:-3).rank,0)
    }

    func testBladePassAtThirtyFramesPerSecondNeverLooksLikeReverseSpin() {
        let hz = 30.0
        let counts = (0...5).map { ReactorDrive(rank:$0).blades }
        XCTAssertEqual(counts,[5,6,7,8,9,10])
        let maximumStep = Double.pi / Double(counts.max()!)
        func check(duration: Double, rotation: (Double) -> Double) {
            var previous = rotation(0)
            for i in 1...Int(ceil((duration + 0.1)*hz)) {
                let current = rotation(Double(i) / hz)
                let delta = current - previous
                let travel = atan2(sin(delta),cos(delta))
                XCTAssertGreaterThanOrEqual(travel,0)
                XCTAssertLessThan(travel,maximumStep)
                previous = current
            }
        }
        check(duration: ReactorMotion.cycle) { t in
            ReactorMotion.demonstration(at:t,time:t).wheel
        }
        for robot in RobotID.allCases {
            let duration = robot.prototype.overdrive.duration
            check(duration:duration) { t in
                ReactorMotion.active(time:t, charge:max(0,1-t/duration), impact:0, boost:1, firing:t<duration).wheel
            }
        }
    }

    func testInspectsIntakeDuringDeploymentAndRestoresManualHeading() {
        for h in -16...16 {
            let from = Double(h) * .pi/4
            var previous = from
            for i in 0...148 {
                let t = Double(i)/60
                let yaw = ReactorMotion.heading(from: from, at: t)
                XCTAssertLessThan(abs(yaw-previous),0.14)
                XCTAssertLessThanOrEqual(abs(yaw-from), .pi+1e-8)
                if let pose = ReactorMotion.service(at: t), pose.extensionAmount > 0.45 {
                    XCTAssertEqual(cos(yaw),cos(-1.32),accuracy:1e-9)
                    XCTAssertEqual(sin(yaw),sin(-1.32),accuracy:1e-9)
                }
                XCTAssertNil(ReactorMotion.service(at: t, reduceMotion: true))
                XCTAssertEqual(ReactorMotion.heading(from: from, at: t, reduceMotion: true),from)
                previous = yaw
            }
            XCTAssertEqual(previous,from)
        }
    }

    func testReactorBoundsAndReturnToRestWithoutSnap() {
        var prior: ReactorMotion?
        for frame in 0...294 {
            let time = Double(frame)/120
            let sample = ReactorMotion.demonstration(at:time, time:time)
            XCTAssertTrue((0...1).contains(sample.open))
            XCTAssertTrue((0...1).contains(sample.visor))
            XCTAssertTrue((0...1).contains(sample.output))
            if let prior {
                XCTAssertLessThan(abs(cos(prior.wheel) - cos(sample.wheel)), 0.1)
                XCTAssertLessThan(abs(prior.open - sample.open),0.05)
            }
            if frame == 132 { XCTAssertEqual(sample.visor,1); XCTAssertEqual(sample.open,1) }
            prior=sample
        }
        XCTAssertEqual(prior, .active(time:2.45,charge:0,impact:0,boost:0))
        for t in [-Double.infinity, .nan, 0, 0.73, 1.53, 2.4, Double.infinity] {
            let quiet = ReactorMotion.demonstration(at:t, time:t, reduceMotion:true)
            XCTAssertEqual(quiet.wheel,0)
            XCTAssertEqual(quiet.visor,0)
            XCTAssertEqual(quiet.open,0)
            XCTAssertTrue(quiet.output.isFinite)
        }
    }
}
