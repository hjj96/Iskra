import XCTest
@testable import IskraCore

final class ImpactFrameTests: XCTestCase {
    private let viewport = CGRect(x: -200, y: -400, width: 400, height: 800)

    private func shot(_ weapon: WeaponID = .blaster, kind: WeaponEffectKind = .impact, id: Int = 0,
                      x: Double = 60, height: Double = 0, path: EvolutionID? = nil) -> WeaponEffectState {
        WeaponEffectState(id: id, weapon: weapon, slot: .shL, evolution: path, usesMountedOrigin: false,
                          kind: kind, position: Vector2(x: x, y: 120), target: Vector2(x: x + 1, y: 121),
                          heading: .pi / 4, radius: 5, time: 1, duration: 0.16, altitude: height)
    }

    private func event(_ kind: BattleVisualEventKind, at point: Vector2 = .zero,
                       boss: BossBreakPresentation? = nil) -> BattleVisualEvent {
        BattleVisualEvent(id: 1, kind: kind, time: 1, position: point, heading: 0, radius: 12, bossBreak: boss)
    }

    private func frame(_ contacts: [WeaponEffectState], _ events: [BattleVisualEvent] = [], at time: Double = 1.04,
                       quiet: Bool = false, hero: CGRect = .null, warnings: GroundWarningCoverage = .init()) -> ImpactFrame {
        var result = ImpactFrame()
        result.sample(events: events, contacts: contacts, time: time, groundScale: 0.74, viewport: viewport,
                      hero: hero, warnings: warnings, reduceMotion: quiet)
        return result
    }

    func testMachineGunAfterglowEndsAtTrueHitIncludingOneTickFlights() throws {
        for weapon:WeaponID in [.blaster,.beltgun] {
            var contact=shot(weapon,height:21)
            contact.impactProjectileID=31
            contact.impactAge=1/60
            let p=CGPoint(x:-15,y:16)
            let projector=ShotCorrection(originDelta:.init(x:2,y:5),projectileOrigin:.zero,duration:0.15,
                                         holdsElevation:true)
            for view in [nil,projector] {
                let peak=try XCTUnwrap(ShotAfterglow(contact,time:1,origin:p,correction:view,floor:0.74,quiet:false))
                let dim=try XCTUnwrap(ShotAfterglow(contact,time:1.074,origin:p,correction:view,floor:0.74,quiet:false))
                var f=ImpactFrame()
                f.sample(events:[],contacts:[contact],time:1,groundScale:0.74,viewport:viewport,
                         hero:.null,warnings:.init(),reduceMotion:false,
                         projections:view.map{[31:$0]} ?? [:])
                XCTAssertEqual(peak.contact,dim.contact)
                XCTAssertEqual(f.lights.first?.point,dim.contact)
                XCTAssertLessThan(peak.tail.x,dim.tail.x)
                XCTAssertGreaterThanOrEqual(peak.tail.x,p.x)
                XCTAssertGreaterThan(peak.energy,dim.energy)
                XCTAssertNil(ShotAfterglow(contact,time:1.2,origin:p,correction:view,floor:0.74,quiet:false))
                XCTAssertNil(ShotAfterglow(contact,time:1,origin:p,correction:view,floor:0.74,quiet:true))
            }
        }
        var grenade=shot(.grenadeLauncher)
        grenade.impactProjectileID=1
        XCTAssertNil(ShotAfterglow(grenade,time:1,origin:.zero,correction:nil,floor:0.74,quiet:false))
    }

    func testInterceptionUsesOneProjectedLiftAndProjectedAxis() throws {
        let shot = shot(.missiles, height: 22, path: .skyguard)
        let contact = try XCTUnwrap(frame([shot]).lights.first)
        XCTAssertEqual(contact.shape, .rocket)
        XCTAssertEqual(contact.point.x, 60)
        XCTAssertEqual(contact.point.y, 0.74 * 120 + 22, accuracy: 1e-8)
        XCTAssertEqual(contact.angle, atan(0.74), accuracy: 1e-8)
        XCTAssertEqual(contact.color, EvolutionID.skyguard.colorHex)
        XCTAssertTrue(frame([shot], at: 0.98).lights.isEmpty)
        XCTAssertTrue(frame([shot], at: 1.17).fragments.isEmpty)
    }

    func testAllSelectedKindsKeepDistinctShapesAndExcludeSpecializedEffects() {
        let weapons: [WeaponID] = [.blaster, .volt, .cannon, .beltgun, .saw, .drones, .missiles]
        XCTAssertEqual(ImpactFrame.Shape(contact: shot(.volt)), .bolt)
        XCTAssertEqual(Set(weapons.compactMap { ImpactFrame.Shape(contact: shot($0)) }).count, 6)
        for weapon in WeaponID.allCases {
            XCTAssertNil(ImpactFrame.Shape(contact: shot(weapon, kind: .shot)))
            XCTAssertNil(ImpactFrame.Shape(contact: shot(weapon, kind: .beam)))
            if !weapons.contains(weapon) { XCTAssertNil(ImpactFrame.Shape(contact: shot(weapon))) }
        }
        let piece = BossBreakPresentation(actorID: 2, boss: .serpent, parentID: 1)
        let special = frame([shot(.blaster, path: .annihilator)], [
            event(.enemyBreak, boss: piece), event(.bossBreak), event(.hiveCoreNodeBreak)
        ])
        XCTAssertTrue(special.lights.isEmpty)
        XCTAssertTrue(special.fragments.isEmpty)
    }

    func testRepeatedContactsCoalesceAndFaintBreakupSharesTheFrame() throws {
        let hits = (0..<80).map { shot(.cannon, id: $0) }
        let kill = event(.enemyBreak, at: hits[0].position)
        let result = frame(hits, [kill])
        XCTAssertEqual(result.lights.map(\.shape), [.shell, .breakup])
        let reflected = try XCTUnwrap(result.lights.last)
        XCTAssertEqual(reflected.size.height, reflected.size.width * 0.74, accuracy: 1e-8)
        XCTAssertLessThan(reflected.alpha, try XCTUnwrap(frame([], [kill]).lights.first).alpha)
        XCTAssertEqual(result.fragments, frame(hits, [kill]).fragments)
        XCTAssertTrue(frame(hits, [kill], at: 1.25).lights.isEmpty)
    }

    func testCrowdKeepsNewestVisibleContactsWithinBothLimits() {
        let shots = (0..<120).map { shot(.cannon, id: $0, x: Double($0 % 12) * 31 - 170) } + [shot(x: 999)]
        let result = frame(shots)
        XCTAssertEqual(result.lights.first?.point.x, 171)
        XCTAssertEqual(result.lights.count, ImpactFrame.lightLimit)
        XCTAssertEqual(result.fragments.count, ImpactFrame.fragmentLimit)
        XCTAssertTrue(result.fragments.allSatisfy { $0.angle.isFinite && $0.alpha > 0 && $0.alpha <= 1 })
    }

    func testHeroWarningAndReducedMotionKeepQuietContactWithNoDebris() throws {
        let hit = shot()
        var warnings = GroundWarningCoverage(groundScale: 0.74)
        warnings.add(.circle(center: hit.position, radius: 10))
        let plain = frame([hit])
        XCTAssertEqual(plain.fragments.count, 2)
        let original = try XCTUnwrap(plain.lights.first)
        let reduced = frame([hit], quiet: true)
        let later = try XCTUnwrap(frame([hit], at: 1.08, quiet: true).lights.first)
        XCTAssertEqual(reduced.lights.first?.size, later.size)
        XCTAssertEqual(reduced.lights.first?.angle, 0)
        for sample in [frame([hit], warnings: warnings), reduced, frame([hit], hero: viewport)] {
            let glow = try XCTUnwrap(sample.lights.first)
            XCTAssertTrue(sample.fragments.isEmpty)
            XCTAssertLessThan(glow.alpha, original.alpha)
            XCTAssertGreaterThan(glow.alpha, 0)
        }
    }
}
