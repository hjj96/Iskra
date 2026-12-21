import XCTest
@testable import IskraCore

final class AssemblyStrokeTests: XCTestCase {
    func testEveryToolBracesBeforeOpeningAndSettlesBeforeReturningControl() throws {
        for weapon in WeaponID.allCases {
            for slot in weapon.preferredSlots {
                var rig = RobotLoadout()
                XCTAssertTrue(rig.equip(weapon, in: slot))
                let stage = try XCTUnwrap(WeaponFitting(before: .init(), after: rig, weapon: weapon, slot: slot, quiet: false))
                var reach = 0.0, sparks = 0.0
                for frame in 0...100 {
                    var current = stage
                    current.advance(seconds: current.duration * Double(frame) / 100)
                    let motion = try XCTUnwrap(AssemblyStroke.installation(current))
                    for f in [motion.brace, motion.panels, motion.extensionAmount, motion.rebound, motion.spark] {
                        XCTAssertTrue((0...1).contains(f))
                    }
                    if frame == 0 || frame == 100 {
                        XCTAssertFalse(motion.isMoving)
                        XCTAssertEqual(current.lateralFocus, 0)
                    }
                    if frame == 16 {
                        XCTAssertGreaterThan(motion.brace, 0)
                        XCTAssertEqual(motion.panels, 0)
                    }
                    if frame >= 57 {
                        XCTAssertEqual(motion.panels, 0, accuracy: 1e-8)
                        XCTAssertEqual(motion.extensionAmount, 0)
                    }
                    if frame == 40 {
                        XCTAssertTrue(motion.opens(current.attachmentKey))
                        XCTAssertFalse(motion.opens("part_head"))
                        if slot == .armR || slot == .armL {
                            XCTAssertGreaterThan(motion.armLift(left: slot == .armL), motion.armLift(left: slot == .armR))
                            XCTAssertLessThan(cos(current.heading(from: -1.6)) * (slot == .armR ? 1 : -1), 0)
                        }
                    }
                    if frame < 57 { XCTAssertEqual(motion.spark, 0) }
                    reach = max(reach, motion.extensionAmount)
                    sparks = max(sparks, motion.spark)
                }
                XCTAssertGreaterThan(reach, 0.98)
                XCTAssertEqual(sparks, 1)
                let still = try XCTUnwrap(WeaponFitting(before: .init(), after: rig, weapon: weapon, slot: slot, quiet: true))
                XCTAssertNil(AssemblyStroke.installation(still))
                XCTAssertEqual(still.lateralFocus, 0)
            }
        }
    }

    func testMechanicalLockOrderIsStableAcrossRefreshRatesAndDisappearsAtRest() {
        for rate in [24, 30, 60, 120] {
            var closures = [Int](repeating: -1, count: 5)
            let steps = rate * 3
            for frame in 0...steps {
                let t = Double(frame) / Double(steps)
                let s = AssemblyStroke.showcase(t)
                let fields = [s.shoe, s.nearRail, s.extensionAmount, s.farRail, s.latch]
                XCTAssertTrue(fields.allSatisfy { (0...1).contains($0) })
                if t == 0 || t == 1 { XCTAssertTrue(fields.allSatisfy { $0 == 0 }) }
                guard t > 0.43 else { continue }
                for i in fields.indices where fields[i] == 0 && closures[i] == -1 { closures[i] = frame }
            }
            XCTAssertTrue(zip(closures, closures.dropFirst()).allSatisfy { $0 < $1 })
        }
    }

    func testHangarAndStatOnlyUpgradeNeverLeaveAGapAtRest() throws {
        for end in [0.0, 1.0, Double.nan] { XCTAssertFalse(AssemblyStroke.showcase(end).isMoving) }
        XCTAssertEqual(AssemblyStroke.showcase(0.43).panels, 0.87, accuracy: 1e-8)
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.blaster, in: .armL))
        let old = rig
        XCTAssertTrue(rig.rankUp(.blaster))
        var fit = try XCTUnwrap(WeaponFitting(before: old, after: rig, weapon: .blaster, quiet: false))
        fit.advance(seconds: fit.duration*0.39)
        let motion = try XCTUnwrap(AssemblyStroke.installation(fit))
        XCTAssertEqual(motion.panels, 0.47, accuracy: 1e-8)
        XCTAssertEqual(motion.extensionAmount, 0.47, accuracy: 1e-8)
        XCTAssertGreaterThan(motion.brace, 0)
        XCTAssertEqual(fit.offset, .zero, "The wrist itself stays locked")
        fit.advance(seconds: fit.duration*0.18)
        let latched = try XCTUnwrap(AssemblyStroke.installation(fit))
        XCTAssertEqual(latched.panels, 0, accuracy: 1e-8)
        XCTAssertEqual(latched.latch, 0, accuracy: 1e-8)
        fit.advance(seconds: fit.duration)
        XCTAssertFalse(try XCTUnwrap(AssemblyStroke.installation(fit)).isMoving)
    }
}
