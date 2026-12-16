import XCTest
@testable import IskraCore

final class SectorLightingTests: XCTestCase {
    private func checkPremultiplied(_ rgba: [UInt8], width: Int, height: Int) throws {
        XCTAssertEqual(rgba.count, width * height * 4)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            if max(rgba[i], rgba[i + 1], rgba[i + 2]) > rgba[i + 3] {
                XCTFail("Unpremultiplied pixel \(i / 4)")
                return
            }
        }
    }

    func testTenFloorVariantsKeepCenterClearAndFadeIntoHUD() throws {
        let floors = MapID.allCases.map { SectorLighting.forArena($0) }
            + SupplementalSectorID.allCases.map { SectorLighting.forArena(.rust, supplemental: $0) }
            + [SectorLighting.forArena(.orbit, operation: true), SectorLighting.forArena(.rust, operation: true)]
        XCTAssertEqual(floors.count, 10)
        XCTAssertEqual(Set(floors.map(\.major)).count, floors.count)
        let w = SectorLighting.width, h = SectorLighting.height
        for floor in floors {
            let rgba = floor.lightMap()
            try checkPremultiplied(rgba, width: w, height: h)
            for x in [w / 3, w / 2, w * 2 / 3] {
                func alpha(_ y: Int) -> UInt8 { rgba[(y * w + x) * 4 + 3] }
                XCTAssertLessThan(alpha(h / 2), 36)
                XCTAssertGreaterThan(alpha(0), 165)
                XCTAssertGreaterThan(alpha(h - 1), 110)
            }
            XCTAssertGreaterThan(floor.mix, 0)
            XCTAssertLessThan(floor.mix, 0.8)
        }
    }

    func testBoltAndTracerKeepColoredFalloffAndTipAtPivot() throws {
        let w = ProjectileLight.width, h = ProjectileLight.height
        var keys = Set<UInt64>()
        for style in [ProjectileLight.Style.bolt, .tracer, .needle, .plasma] {
            for ratio in [0.025, 0.09, 0.15, 0.22, 0.40] {
                let shot = ProjectileLight(style, tint: 0x46E3FF, headFraction: ratio)
                XCTAssertTrue(keys.insert(shot.cacheKey).inserted)
                let bytes = shot.pixels()
                try checkPremultiplied(bytes, width: w, height: h)
                let center = Int(shot.anchor * Double(w))
                func value(_ x: Int, _ y: Int, _ channel: Int = 3) -> UInt8 { bytes[(y * w + x) * 4 + channel] }
                XCTAssertGreaterThan(value(center - 2, h / 2), 220)
                XCTAssertGreaterThan(value(center, h / 2 + 13, 2), value(center, h / 2 + 13, 0))
                XCTAssertEqual(value(center, h / 2 + 13), value(center, h / 2 - 14))
                XCTAssertEqual(value(center, 0), 0)
                XCTAssertLessThan(value(w - 1, h / 2), 2)
                let size = ProjectileLight.paddedSize(length: 22, diameter: 4)
                XCTAssertEqual(shot.anchor * size.width - (size.width - 22) / 2, 22 * (1 - ratio), accuracy: 0.012)
            }
        }
    }

    func testReflectionsShareFootprintsAndDimBeforeWarnings() throws {
        var pool = ProjectileReflections()
        pool.begin(reduceMotion: false)
        for i in 0..<90 {
            pool.offer(at: CGPoint(x: i % 4, y: 74), color: 0xFFFFFF, radius: 5, age: 0.1)
        }
        XCTAssertEqual(pool.lights.count, 1)
        let first = try XCTUnwrap(pool.lights.first)
        var warnings = GroundWarningCoverage(groundScale: 0.74)
        XCTAssertEqual(pool.opacity(first, warnings: warnings), first.strength)
        warnings.add(.circle(center: Vector2(x: 0, y: 100), radius: 12))
        XCTAssertLessThan(pool.opacity(first, warnings: warnings), first.strength * 0.25)
        for i in 1...150 {
            pool.offer(at: CGPoint(x: i * 70, y: 0), color: 0xFFFFCC, radius: 30, age: 5)
        }
        XCTAssertEqual(pool.lights.count, ProjectileReflections.limit)
        XCTAssertTrue(pool.lights.allSatisfy { $0.strength <= 0.15 && $0.radius <= 29 })
        pool.begin(reduceMotion: false)
        pool.offer(at: .zero, color: 0xFFFFFF, radius: 4, age: 0.5, altitude: 70)
        XCTAssertTrue(pool.lights.isEmpty)
        pool.begin(reduceMotion: true)
        pool.offer(at: .zero, color: 0xFFFFFF, radius: 5, age: 0.1)
        XCTAssertTrue(pool.lights.isEmpty)
    }

    func testContactFollowsBarrelHeightAndDoesNotDriftAfterHit() throws {
        let correction = ShotCorrection(originDelta: CGPoint(x: 12, y: 27), projectileOrigin: .zero,
                                        duration: 0.10, holdsElevation: true)
        XCTAssertEqual(correction.offset(at: 0), CGPoint(x: 12, y: 27))
        XCTAssertEqual(correction.offset(at: 0.3), CGPoint(x: 0, y: 27))
        let lofted = ShotCorrection(originDelta: CGPoint(x: 12, y: 27), projectileOrigin: .zero,
                                   duration: 0.10, holdsElevation: false)
        XCTAssertEqual(lofted.offset(at: 0.3), .zero)
        let event = WeaponEffectState(id: 1, weapon: .blaster, slot: .armR, evolution: nil,
                                      usesMountedOrigin: false, kind: .impact, position: .init(x: 80, y: 100),
                                      target: .init(x: 88, y: 100), heading: 0, radius: 4, time: 1, duration: 0.16,
                                      impactProjectileID: 73, impactAge: 0.05)
        for t in [1.01, 1.07, 1.14] {
            var frame = ImpactFrame()
            frame.sample(events: [], contacts: [event], time: t, groundScale: 0.74,
                         viewport: .init(x: 0, y: 0, width: 390, height: 844), hero: .null,
                         warnings: .init(), reduceMotion: false, projections: [73: correction])
            XCTAssertEqual(try XCTUnwrap(frame.lights.first).point, CGPoint(x: 86, y: 101))
        }
    }
}
