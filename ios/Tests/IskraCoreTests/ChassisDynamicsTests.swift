import XCTest
@testable import IskraCore

final class ChassisDynamicsTests: XCTestCase {
    let build = ChassisBuild(robot: .iskra)
    var rig: RobotLoadout {
        var items = RobotLoadout()
        XCTAssertTrue(items.equip(.cannon, in: .armR))
        XCTAssertTrue(items.equip(.cannon, in: .armL))
        return items
    }

    private func signal(_ slot: MountSlot, _ weapon: WeaponID, at start: Double = 0) -> WeaponMountSignal {
        WeaponMountSignal(slot: slot, weapon: weapon, evolution: nil,
                          action: .recoil(nil), heading: 0, startedAt: start, duration: 0.1)
    }
    func testPhysicalRecoilDoesNotDependOnDisplayRefreshOrDuplicateSnapshots() {
        let start = signal(.armL,.cannon)
        let items = rig
        var control = ChassisDynamics()
        control.record(start,at:0)
        for hz in [30,60,90,120] {
            var replay = ChassisDynamics()
            for n in 0...hz {
                let t = Double(n)/Double(hz)
                replay.record(start,at:t)
                let pose = replay.pose(at:t,phase:t,weight:1,build:build,loadout:items)
                XCTAssertEqual(pose,control.pose(at:t,phase:t,weight:1,build:build,loadout:items))
                XCTAssertTrue(abs(pose.pitch)<0.25 && abs(pose.bank)<0.13)
                if t >= 0.35 {
                    XCTAssertEqual(pose,ChassisDynamics().pose(at:t,phase:t,weight:1,build:build,loadout:items))
                }
            }
        }
    }

    func testTwoGunsHaveIndependentPivotsAndSharedSuspension() {
        var drive = ChassisDynamics()
        drive.record(signal(.armR,.cannon),at:0)
        let single = drive.pose(at:0.056,phase:0,weight:0,build:build,loadout:rig)
        XCTAssertLessThan(single.right.shoulder,-0.23)
        XCTAssertGreaterThan(single.right.elbow,0.3)
        XCTAssertLessThan(abs(single.left.elbow),0.02)
        XCTAssertLessThan(single.bank,0)
        drive.record(signal(.armL,.cannon),at:0)
        let twin = drive.pose(at:0.056,phase:0,weight:0,build:build,loadout:rig)
        XCTAssertEqual(twin.left,twin.right)
        XCTAssertEqual(twin.bank,0,accuracy:1e-8)
        XCTAssertLessThan(twin.pitch,single.pitch)
        XCTAssertEqual(drive.pose(at:0.056,phase:0.3,weight:1,build:build,loadout:rig,reduced:true),.init())
    }

    func testWalkingWrapsAndStabilisesWeapons() {
        let drive = ChassisDynamics()
        let atZero = drive.pose(at:0,phase:0,weight:1,build:build,loadout:rig)
        let atEnd = drive.pose(at:0,phase:1,weight:1,build:build,loadout:rig)
        let free = drive.pose(at:0,phase:0,weight:1,build:build,loadout:.init())
        XCTAssertEqual(atZero,atEnd)
        XCTAssertGreaterThan(free.left.shoulder,0.25)
        XCTAssertEqual(free.left.shoulder,-free.right.shoulder,accuracy:1e-8)
        XCTAssertLessThan(abs(atZero.left.shoulder+atZero.left.elbow),0.01)
        XCTAssertEqual(drive.pose(at:.nan,phase:0,weight:1,build:build,loadout:rig),.init())
        XCTAssertEqual(drive.pose(at:0,phase:.infinity,weight:1,build:build,loadout:rig),.init())
    }
}
