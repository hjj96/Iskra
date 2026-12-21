import XCTest
@testable import IskraCore

final class WeaponFittingTests: XCTestCase {
    private func loadout(_ weapon: WeaponID, _ slot: MountSlot, level: Int = 1, evolution: EvolutionID? = nil) throws -> RobotLoadout {
        let item = try XCTUnwrap(EquippedWeapon(weapon: weapon, slot: slot, level: level, evolution: evolution))
        return try XCTUnwrap(RobotLoadout(weapons: [item]))
    }

    func testEveryGunTestsItsOwnCircuitOnlyAfterItIsSeated() throws {
        var seen = Set<WeaponFitting.Startup.Signature>()
        for gun in WeaponID.allCases {
            for port in MountSlot.allCases where gun.canMount(in: port) {
                let new = try loadout(gun, port, level: 4)
                for rate in [30, 60, 120] {
                    var stage = try XCTUnwrap(WeaponFitting(before: .init(), after: new, weapon: gun, quiet: false))
                    var previous = 0.0
                    var frames = 0
                    while !stage.isComplete {
                        stage.advance(seconds: 1 / Double(rate), cinematic: true)
                        guard let check = stage.startup else { continue }
                        seen.insert(check.signature)
                        XCTAssertEqual(stage.loadout, new)
                        XCTAssertEqual(stage.focus, 1, accuracy: 1e-10)
                        XCTAssertEqual(stage.lockProgress, 1, accuracy: 1e-10)
                        XCTAssertLessThan(abs(stage.extensionAmount), 0.05)
                        XCTAssertTrue((0...1).contains(check.brightness))
                        XCTAssertTrue((0...1).contains(check.pressure))
                        XCTAssertGreaterThan(check.rotation, previous)
                        previous = check.rotation
                        frames += 1
                    }
                    XCTAssertGreaterThanOrEqual(frames, rate / 4)
                    XCTAssertNil(stage.startup)
                }
                let old = try loadout(gun, port, level: 2)
                let rank = try loadout(gun, port, level: 3)
                for quiet in [true, false] {
                    var stage = try XCTUnwrap(WeaponFitting(before: old, after: rank, weapon: gun, quiet: quiet))
                    stage.advance(seconds: stage.duration * 0.69, cinematic: true)
                    XCTAssertEqual(stage.startup == nil, quiet)
                    XCTAssertEqual(stage.loadout, rank)
                    XCTAssertEqual(stage.extensionAmount, 0)
                }
            }
        }
        XCTAssertEqual(seen, Set(WeaponFitting.Startup.Signature.allCases))
    }

    func testCinematicClockHoldsTheExplodedViewAtAnyRefreshRate() throws {
        for rate in [30, 60, 120] {
            for (gun, seat) in [(WeaponID.cryo, MountSlot.armL), (.missiles, .shR), (.nanites, .back)] {
                let rig = try loadout(gun, seat)
                var fit = try XCTUnwrap(WeaponFitting(before: .init(), after: rig, weapon: gun, quiet: false))
                var visible = 0
                var previous = 0.0
                var lock = 0
                let base = ReactorMotion.active(time: 1, charge: 0.25, impact: 0, boost: 0)
                for _ in 0...Int(ceil(fit.duration*Double(rate))) {
                    fit.advance(seconds: 1/Double(rate), cinematic: true)
                    XCTAssertGreaterThanOrEqual(fit.progress, previous)
                    if fit.progress >= 0.57 && previous < 0.57 { lock += 1 }
                    if fit.loadout == rig && fit.extensionAmount > 0.28 && fit.materialProgress > 0.85 {
                        visible += 1
                        XCTAssertGreaterThan(fit.power(base).output, base.output)
                    }
                    previous = fit.progress
                }
                XCTAssertTrue(fit.isComplete)
                XCTAssertEqual(lock, 1)
                XCTAssertGreaterThanOrEqual(Double(visible)/Double(rate), 0.25)
                XCTAssertEqual(fit.power(base), base)
                XCTAssertEqual(fit.focus, 0)
                XCTAssertEqual(fit.loadout, rig)
            }
        }
    }

    func testCinematicPlaybackReturnsExactlyToTheCombatAngle() throws {
        let rig = try loadout(.blaster, .armR)
        let base = ReactorMotion.active(time: 33.25, charge: 0.5, impact: 0, boost: 0)
        let initial = try XCTUnwrap(WeaponFitting(before: .init(), after: rig, weapon: .blaster, quiet: false))
        for fraction in [0.0, 0.25, 0.32, 0.5, 0.66, 0.84, 0.99999, 1] {
            var a = initial, b = initial
            a.advance(seconds: fraction * a.duration, cinematic: true)
            for _ in 0..<72 { b.advance(seconds: fraction*b.duration/72, cinematic: true) }
            XCTAssertEqual(a.progress, b.progress, accuracy: 1e-8)
            XCTAssertEqual(cos(a.power(base).wheel), cos(b.power(base).wheel), accuracy: 1e-8)
            if fraction >= 0.99999 {
                XCTAssertEqual(sin(a.power(base).wheel), sin(base.wheel), accuracy: 1e-6)
            }
        }
        var quiet = try XCTUnwrap(WeaponFitting(before: .init(), after: rig, weapon: .blaster, quiet: true))
        quiet.advance(seconds: quiet.duration * 0.5, cinematic: true)
        XCTAssertEqual(quiet.progress, 0.5)
        XCTAssertEqual(quiet.power(base), base)
    }

    func testNewCopyWakesEveryMatchingSocketOnceAfterLockAndBeforeZoomOut() throws {
        for weapon in WeaponID.allCases {
            var loadout = RobotLoadout()
            for slot in weapon.preferredSlots {
                let previous = loadout
                let oldCount = previous.weapons.count
                XCTAssertTrue(loadout.equip(weapon, in: slot, level: oldCount == 0 ? 7 : 1))
                var fit = try XCTUnwrap(WeaponFitting(before: previous, after: loadout, weapon: weapon, slot: slot, quiet: false))
                let quiet = try XCTUnwrap(WeaponFitting(before: previous, after: loadout, weapon: weapon, slot: slot, quiet: true))
                XCTAssertTrue(quiet.wakeSequence.isEmpty)
                if oldCount == 0 {
                    XCTAssertTrue(fit.wakeSequence.isEmpty)
                    continue
                }
                XCTAssertEqual(fit.wakeSequence.first, slot)
                XCTAssertEqual(Set(fit.wakeSequence), Set(loadout.weapons.map(\.slot)))
                var order: [MountSlot] = []
                for _ in 0..<120 {
                    fit.advance(seconds: fit.duration / 120)
                    for key in MountSlot.allCases {
                        if let pulse = fit.wake(at: key) {
                            XCTAssertEqual(fit.lockProgress, 1, accuracy: 1e-8)
                            XCTAssertEqual(fit.focus, 1, accuracy: 1e-8)
                            XCTAssertTrue((0...1).contains(pulse.brightness))
                            XCTAssertTrue((0...(2 * Double.pi)).contains(pulse.turn))
                            if !order.contains(key) { order.append(key) }
                        }
                    }
                }
                XCTAssertEqual(order, fit.wakeSequence)
                XCTAssertTrue(fit.wakeSequence.allSatisfy { fit.wake(at: $0) == nil })
                XCTAssertEqual(fit.loadout, loadout)
            }
        }
    }

    func testRankDoesNotWakeTheOtherGunsOrSuggestAPairOfDifferentWeapons() throws {
        var before = try loadout(.flamer, .armL)
        var after = before
        XCTAssertTrue(after.equip(.cannon, in: .shR))
        let other = try XCTUnwrap(WeaponFitting.preview(before: before, after: after, at: .shR))
        XCTAssertTrue(other.wakeSequence.isEmpty)
        before = after
        XCTAssertTrue(after.equip(.flamer, in: .armR))
        let pair = try XCTUnwrap(WeaponFitting.preview(before: before, after: after, at: .armR))
        XCTAssertEqual(pair.wakeSequence, [.armR, .armL])
        before = after
        XCTAssertTrue(after.rankUp(.flamer, at: .armL, progression: .campaign))
        let rank = try XCTUnwrap(WeaponFitting(before: before, after: after, weapon: .flamer, slot: .armL, quiet: false))
        XCTAssertTrue(rank.wakeSequence.isEmpty)
    }

    func testCastingIsLocalToAChangedMeshAndNeverPopsAtTheExchange() throws {
        let start = try loadout(.blaster, .armL)
        let end = try loadout(.blaster, .armL, level: 7)
        var swap = try XCTUnwrap(WeaponFitting.preview(before: start, after: end, at: .armL))
        XCTAssertEqual(swap.materialProgress, 1)
        swap.advance(seconds: swap.duration * 0.34)
        XCTAssertGreaterThan(swap.materialProgress, 0)
        XCTAssertLessThan(swap.materialProgress, 1)
        swap.advance(seconds: swap.duration * 0.05)
        XCTAssertEqual(swap.materialProgress, 0, accuracy: 1e-8)
        swap.advance(seconds: swap.duration * 0.06)
        XCTAssertGreaterThan(swap.materialProgress, 0)
        XCTAssertLessThan(swap.materialProgress, 1)
        swap.advance(seconds: swap.duration * 0.09)
        XCTAssertEqual(swap.materialProgress, 1)
        let next = try loadout(.blaster, .armL, level: 2)
        var stat = try XCTUnwrap(WeaponFitting.preview(before: start, after: next, at: .armL))
        stat.advance(seconds: stat.duration * 0.39)
        XCTAssertEqual(stat.materialProgress, 1)
        var quiet = try XCTUnwrap(WeaponFitting(before: start, after: end, weapon: .blaster, quiet: true))
        quiet.advance(seconds: quiet.duration * 0.39)
        XCTAssertEqual(quiet.materialProgress, 1)
    }

    func testWorkshopCopyAndReplacementHaveOneSeatAndShareTheBattleStroke() throws {
        for weapon in WeaponID.allCases {
            let from = try XCTUnwrap(weapon.preferredSlots.first)
            let to = try XCTUnwrap(weapon.preferredSlots.last)
            var base = RobotLoadout()
            XCTAssertTrue(base.equip(weapon, in: from, level: 7))
            let twin = try XCTUnwrap(base[from]?.remounted(in: to))
            let paired = base.workshopFit(twin).loadout
            var preview = try XCTUnwrap(WeaponFitting.preview(before: base, after: paired, at: to))
            XCTAssertEqual(preview.loadout, base)
            XCTAssertLessThan(preview.duration, 1)
            let first = preview
            var regular = try XCTUnwrap(WeaponFitting(before: base, after: paired, weapon: weapon, slot: to, quiet: false))
            for phase in [0.0, 0.3, 0.4, 0.57, 0.75, 1.0] {
                preview = first
                preview.advance(seconds: phase * preview.duration)
                regular.advance(seconds: max(0, phase - regular.progress) * regular.duration)
                XCTAssertEqual(preview.loadout[from], base[from])
                XCTAssertEqual(preview.extensionAmount, regular.extensionAmount, accuracy: 1e-8)
                XCTAssertEqual(preview.lockProgress, regular.lockProgress, accuracy: 1e-8)
                XCTAssertTrue((0.78...1).contains(preview.previewFraming))
                if phase == 0.4 { XCTAssertLessThan(preview.previewFraming, 0.9) }
            }
            XCTAssertEqual(preview.loadout, paired)
            XCTAssertEqual(preview.previewFraming, 1)
            XCTAssertNil(WeaponFitting.preview(before: base, after: paired, at: from))
            XCTAssertNil(WeaponFitting.preview(before: paired, after: paired, at: to))
            XCTAssertNil(WeaponFitting.preview(before: .init(), after: paired, at: to))
        }
        var rig = RobotLoadout()
        XCTAssertTrue(rig.equip(.blaster, in: .armR))
        let updated = rig.workshopFit(try XCTUnwrap(EquippedWeapon(weapon: .volt, slot: .armR))).loadout
        let swap = try XCTUnwrap(WeaponFitting.preview(before: rig, after: updated, at: .armR))
        XCTAssertTrue(swap.replacesPayload)
        XCTAssertNil(WeaponFitting(before: rig, after: updated, weapon: .volt, slot: .armR, quiet: false))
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
