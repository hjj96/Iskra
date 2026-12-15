import XCTest
@testable import IskraCore

final class WeaponFittingTests: XCTestCase {
    private func loadout(_ weapon: WeaponID, _ slot: MountSlot, level: Int = 1, evolution: EvolutionID? = nil) throws -> RobotLoadout {
        let item = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: level, evolution: evolution))
        return try XCTUnwrap(RobotLoadout(weapons: [item]))
    }

    func testEveryCompatibleSocketSwapsAtFullExtensionAndLocksBeforeZoomOut() throws {
        var seen = Set<MountSlot>()
        for weapon in WeaponID.allCases {
            for slot in MountSlot.allCases where weapon.canMount(in: slot) {
                seen.insert(slot)
                let before = RobotLoadout()
                let after = try loadout(weapon, slot)
                var fit = try XCTUnwrap(WeaponFitting(before: before, after: after, weapon: weapon, quiet: false))
                XCTAssertEqual(fit.zoom(modelScale: 1, width: 390, height: 844), 1)
                fit.advance(seconds: fit.duration * 0.38)
                XCTAssertEqual(fit.loadout, before)
                let offset = fit.offset
                XCTAssertNotEqual(offset, .zero)
                XCTAssertEqual(fit.zoom(modelScale: 1, width: 390, height: 844), 3.2)
                XCTAssertEqual(fit.zoom(modelScale: 2, width: 320, height: 460), 320.0 / 188, accuracy: 1e-8)
                for angle in stride(from: -7.0, through: 7.0, by: 0.13) {
                    XCTAssertLessThanOrEqual(abs(fit.heading(from: angle) - angle), Double.pi)
                }
                fit.advance(seconds: fit.duration * 0.04)
                XCTAssertEqual(fit.loadout, after)
                XCTAssertEqual(fit.offset, offset)
                fit.advance(seconds: fit.duration * 0.21)
                XCTAssertEqual(fit.offset, .zero)
                XCTAssertGreaterThan(fit.light, 0.50)
                fit.advance(seconds: fit.duration * 0.17)
                XCTAssertEqual(fit.focus, 1)
                XCTAssertEqual(fit.light, 0, accuracy: 1e-8)
                fit.advance(seconds: fit.duration)
                XCTAssertTrue(fit.isComplete)
                XCTAssertEqual(fit.heading(from: 4.0), 4.0)
                XCTAssertEqual(fit.focus, 0)
            }
        }
        XCTAssertEqual(seen, Set(MountSlot.allCases))
    }

    func testUpgradeWithoutStageChangeStillPlaysAndEvolutionHoldsLonger() throws {
        let one = try loadout(.blaster, .armR)
        let two = try loadout(.blaster, .armR, level: 2)
        let top = try loadout(.blaster, .armR, level: Armory.campaignLevelLimit)
        let path = try XCTUnwrap(WeaponID.blaster.evolutions.first)
        let evolved = try loadout(.blaster, .armR, level: Armory.campaignLevelLimit, evolution: path)
        let regular = try XCTUnwrap(WeaponFitting(before: one, after: two, weapon: .blaster, quiet: false))
        let stage = try XCTUnwrap(WeaponFitting(before: two, after: top, weapon: .blaster, quiet: false))
        let evolution = try XCTUnwrap(WeaponFitting(before: top, after: evolved, weapon: .blaster, quiet: false))
        XCTAssertGreaterThan(regular.duration, 1.5)
        XCTAssertLessThan(regular.duration, stage.duration)
        XCTAssertLessThan(stage.duration, evolution.duration)
        XCTAssertNil(WeaponFitting(before: top, after: top, weapon: .blaster, quiet: false))
        XCTAssertNil(WeaponFitting(before: top, after: .init(), weapon: .blaster, quiet: false))
    }

    func testSameCastingStaysBoltedOnDuringRankPulse() throws {
        let start = try loadout(.blaster, .armR)
        let next = try loadout(.blaster, .armR, level: 2)
        var fitting = try XCTUnwrap(WeaponFitting(before: start, after: next, weapon: .blaster, quiet: false))
        XCTAssertFalse(fitting.replacesPayload)
        var peak = 0.0
        for _ in 0...120 {
            XCTAssertEqual(fitting.offset, .zero)
            XCTAssertEqual(fitting.alignmentTurn, .zero)
            peak = max(peak, fitting.light)
            fitting.advance(seconds: fitting.duration / 120)
        }
        XCTAssertGreaterThan(peak, 0.6)
        XCTAssertEqual(fitting.loadout, next)
    }

    func testNewGeometryStraightensBeforeSeatingAndHoldsTheResult() throws {
        for slot in MountSlot.allCases {
            let weapon = try XCTUnwrap(WeaponID.allCases.first { $0.canMount(in: slot) })
            let after = try loadout(weapon, slot)
            let shot = try XCTUnwrap(WeaponFitting(before: .init(), after: after, weapon: weapon, quiet: false))
            XCTAssertTrue(shot.replacesPayload)
            var peak = 0.0
            for tick in 0...100 {
                var fitting = shot
                fitting.advance(seconds: Double(tick) / 100 * fitting.duration)
                XCTAssertTrue((0...1).contains(fitting.extensionAmount))
                if tick == 40 {
                    XCTAssertGreaterThan(abs(fitting.alignmentTurn.w), 0.1)
                    XCTAssertEqual(fitting.loadout, after)
                }
                if tick >= 54 { XCTAssertEqual(fitting.alignmentTurn.w, 0) }
                if tick >= 57 { peak = max(peak, fitting.extensionAmount) }
                if tick >= 72 {
                    XCTAssertEqual(fitting.offset, .zero)
                    XCTAssertEqual(fitting.guideOpacity, 0)
                }
            }
            XCTAssertEqual(peak, 0.048, accuracy: 1e-7)
        }
    }

    func testReducedMotionShowsResultAndIgnoresInvalidTime() throws {
        let after = try loadout(.nanites, .back)
        var fit = try XCTUnwrap(WeaponFitting(before: .init(), after: after, weapon: .nanites, quiet: true))
        for delta in [Double.nan, .infinity, -1.0, 0] { fit.advance(seconds: delta) }
        XCTAssertEqual(fit.progress, 0)
        let heading = fit.heading(from: 1.2)
        for _ in 0 ..< 20 {
            XCTAssertEqual(fit.loadout, after)
            XCTAssertEqual(fit.offset, .zero)
            XCTAssertEqual(fit.focus, 1)
            XCTAssertEqual(fit.alignmentTurn, .zero)
            XCTAssertEqual(fit.guideOpacity, 0)
            XCTAssertEqual(fit.heading(from: 1.2), heading)
            fit.advance(seconds: 0.05)
        }
        XCTAssertTrue(fit.isComplete)
    }
}
