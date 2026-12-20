import XCTest
@testable import IskraCore

final class AssemblySequenceTests: XCTestCase {
    typealias Frame = BuildShowcaseHistory.Frame

    private func timeline() throws -> [Frame] {
        var loadout = RobotLoadout()
        XCTAssertTrue(loadout.equip(.blaster, in: .armR))
        var shell = ChassisBuild()
        shell.revealsRecipeEarly = true
        func step(_ t: Double) -> Frame { Frame(robot: .iskra, chassis: shell, loadout: loadout, elapsed: t) }
        var frames = [step(0)]
        shell.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 1)))
        frames.append(step(7))
        XCTAssertTrue(loadout.equip(.blaster, in: .armL))
        frames.append(step(18))
        shell.fit(try XCTUnwrap(ChassisModule(part: .legs, rank: 3, branch: .a)))
        frames.append(step(26))
        shell.fit(try XCTUnwrap(ChassisModule(part: .core, rank: 3, branch: .a)))
        frames.append(step(48))
        shell.fit(try XCTUnwrap(ChassisModule(part: .head, rank: 1)))
        frames.append(step(86))
        return frames
    }

    func testUsesRealAdjacentChangesAndPreservesBothEnds() throws {
        let frames = try timeline()
        var history = BuildShowcaseHistory()
        for frame in frames { history.record(frame) }
        let sequence = try XCTUnwrap(history.sequence(endingWith: frames.last!))
        XCTAssertEqual(sequence.start, frames[0])
        XCTAssertEqual(sequence.final, frames[5])
        XCTAssertEqual(sequence.cuts.map(\.target), [.tool(.armL),.form])
        XCTAssertEqual(sequence.cuts.map(\.before), [frames[1],frames[3]])
        XCTAssertEqual(sequence.cuts.map(\.after), [frames[2],frames[4]])
        XCTAssertEqual(sequence.sample(index: -1).model, frames[0])
        XCTAssertEqual(sequence.sample(index: 500).model, frames[5])
        XCTAssertEqual(sequence.sample(index: 147).model.chassis.evolutionMove, .fort)
        var beats = Set<String>(), angles = Set<Double>()
        for i in 0..<AssemblySequence.frameCount {
            let frame = sequence.sample(index: i)
            beats.insert(String(describing: frame.beat))
            angles.insert(frame.heading)
            XCTAssertTrue(frames.contains(frame.model))
            XCTAssertTrue((0...1).contains(frame.phase))
            if let fit = frame.installation {
                XCTAssertEqual(fit.loadout, frame.model.loadout)
                XCTAssertEqual(fit.mount.slot, .armL)
            }
            let quiet = sequence.sample(index: i, quiet: true)
            XCTAssertEqual(quiet.strength, 0)
            XCTAssertNil(quiet.stroke)
            XCTAssertNil(quiet.installation)
            XCTAssertEqual(quiet.heading, sequence.sample(index: 0).heading + 0.82, accuracy: 1e-8)
        }
        XCTAssertEqual(beats.count, 5)
        XCTAssertGreaterThan(angles.count, 60)
        XCTAssertEqual(AssemblySequence.frameCount, 216)
    }

    func testCalibrationInvisibleInMontageAndInvalidInputsDeclined() throws {
        let frames = try timeline()
        XCTAssertNil(AssemblySequence([]))
        XCTAssertNil(AssemblySequence([frames[0], frames[0]]))
        XCTAssertNil(AssemblySequence(Array(frames.reversed())))
        var loadout = frames[0].loadout
        XCTAssertTrue(loadout.rankUp(.blaster))
        let calibrated = Frame(robot: .iskra, chassis: frames[0].chassis, loadout: loadout, elapsed: 9)
        XCTAssertNil(AssemblySequence([frames[0],calibrated]))
        let one = try XCTUnwrap(AssemblySequence(Array(frames.prefix(2))))
        XCTAssertEqual(one.cuts.count, 1)
        XCTAssertEqual(one.sample(index: 76).beat, .assemble(0))
        XCTAssertEqual(one.sample(index: 215).beat, .finish)
    }
}
