import Foundation
import XCTest
@testable import IskraCore

final class DischargeArtTests: XCTestCase {
    func testPlasmaBurstTracksBlastAndReleasesItsSecondaryLayers() {
        let hit = CGPoint(x: -72, y: 120)
        func sample(_ age: CGFloat, seed: Int = 45, quiet: Bool = false, crowded: Bool = false) -> PlasmaBurst {
            .init(center: hit, radius: 30, floor: 0.74, progress: age, seed: seed, quiet: quiet, crowded: crowded)
        }
        XCTAssertEqual(sample(0.22).facets.count, 5)
        XCTAssertEqual(sample(0.22, crowded: true).facets.count, 3)
        XCTAssertNotEqual(sample(0.22).facets, sample(0.22, seed: 46).facets)
        XCTAssertEqual(sample(0.22).facets, sample(0.22).facets)
        XCTAssertTrue(sample(0.22, quiet: true).facets.isEmpty)
        XCTAssertEqual(sample(0.82, quiet: true).wave, sample(0, quiet: true).wave)
        XCTAssertTrue(sample(1).facets.isEmpty)
        XCTAssertEqual(sample(1).fade, 0)
        XCTAssertEqual(sample(1).wave, 30)
        var prior: CGFloat = 0
        for i in 0...18 {
            let burst = sample(CGFloat(i) / 18)
            XCTAssertGreaterThanOrEqual(burst.wave, prior)
            for shard in burst.facets {
                for point in [shard.foot, shard.crest, shard.left, shard.right] {
                    XCTAssertLessThan(hypot(point.x - hit.x, point.y - hit.y), 30 * 1.44)
                }
            }
            prior = burst.wave
        }
    }

    func testFlameIgnitesOnceAndOnlyFadesOnTheLastDamageTick() {
        let start = ForgePlume.envelope(age: 0, pulse: 0, quiet: false)
        XCTAssertLessThan(start.width, 0.5)
        for t in stride(from: 0.2, through: 1.42, by: 1.0/60) {
            let pulse = CGFloat(t.truncatingRemainder(dividingBy: 0.15) / (0.15 * 1.35))
            let steady = ForgePlume.envelope(age: t, pulse: pulse, quiet: false)
            XCTAssertEqual(steady.width, 1, accuracy: 1e-8)
            XCTAssertEqual(steady.alpha, 1)
        }
        XCTAssertEqual(ForgePlume.envelope(age: 1.5, pulse: 1, quiet: false).alpha, 0, accuracy: 1e-8)
        XCTAssertEqual(ForgePlume.envelope(age: 0, pulse: 0, quiet: true).width, 1)
    }

    func testForgePlumesAreSocketBoundAndRespectMotionReduction() {
        let start = CGPoint(x: -31, y: 7)
        for i in 0..<18 {
            let angle = Double(i) * .pi / 9
            let end = CGPoint(x: start.x + 247 * cos(angle), y: start.y + 247 * sin(angle) * 0.74)
            func flame(_ time: Double, _ slot: MountSlot = .armL, _ quiet: Bool = false) -> ForgePlume {
                ForgePlume(from: start, to: end, radius: 13.5, heading: angle, floor: 0.74,
                           time: time, slot: slot, quiet: quiet)
            }
            let left = flame(1), right = flame(1, .armR)
            XCTAssertNotEqual(left.stream, right.stream)
            XCTAssertNotEqual(left.core, flame(1.05).core)
            XCTAssertEqual(left.embers.count, 9)
            XCTAssertEqual(left.sheath.count, 31)
            XCTAssertEqual(left.sheath[15].x, end.x, accuracy: 1e-8)
            XCTAssertEqual(left.sheath[15].y, end.y, accuracy: 1e-8)
            for path in [left.sheath, left.stream, left.core] {
                XCTAssertEqual((path[0].x + path[30].x) / 2, start.x, accuracy: 1e-8)
                XCTAssertEqual((path[0].y + path[30].y) / 2, start.y, accuracy: 1e-8)
                XCTAssertTrue(path.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            }
            let quiet = flame(1, .shL, true)
            XCTAssertEqual(quiet.stream, flame(1.17, .shL, true).stream)
            XCTAssertTrue(quiet.embers.isEmpty)
        }
    }

    func testRealEndpointsBranchAndSettleInEveryDirection() {
        let start = CGPoint(x: -10, y: 34)
        for i in 0..<24 {
            let dx = 132*cos(Double(i)), dy = 132*sin(Double(i))
            let end = CGPoint(x: start.x + dx, y: start.y + dy)
            for quiet in [false, true] {
                let arc = DischargeArt(start: start, end: end, seed: i, progress: 0.35,
                                       strength: 1.4, quiet: quiet, crowded: false)
                XCTAssertEqual(arc.conductor.first, start)
                XCTAssertEqual(arc.conductor.last, end)
                XCTAssertGreaterThan(arc.contact, 0)
                XCTAssertEqual(arc.forks.count, quiet ? 0 : 2)
                for branch in arc.forks {
                    XCTAssertTrue(arc.conductor.contains(branch[0]))
                    XCTAssertNotEqual(branch.last, end)
                }
                let spent = DischargeArt(start: start, end: end, seed: i, progress: 1,
                                         strength: 1.4, quiet: quiet, crowded: false)
                XCTAssertTrue(spent.conductor.isEmpty)
                XCTAssertEqual(spent.energy, 0)
            }
        }
    }

    func testSkyAndCarpetHaveDifferentFireworksAndRespectTheFrameBudget() {
        func sample(_ evolution: EvolutionID?, _ t: CGFloat, quiet: Bool = false, crowd: Bool = false) -> RocketBloom {
            RocketBloom(center: .zero, radius: 42, floor: 0.74, seed: 877, progress: t,
                        evolution: evolution, quiet: quiet, crowded: crowd)
        }
        let sky = sample(.skyguard, 0.41), carpet = sample(.carpet, 0.41)
        XCTAssertNotEqual(sky.secondTint, carpet.secondTint)
        XCTAssertTrue(sky.stars.contains(where: \.delayed))
        XCTAssertFalse(sample(nil, 0.15).stars.contains(where: \.delayed))
        XCTAssertEqual(sample(.carpet, 0.53, crowd: true).stars.count, 6)
        XCTAssertTrue(sample(.carpet, 0.44, quiet: true).stars.isEmpty)
        XCTAssertTrue(sample(.skyguard, 1).stars.isEmpty)
        for step in 0..<60 {
            for star in sample(nil, CGFloat(step)/60).stars {
                XCTAssertTrue(star.tail.x.isFinite && star.middle.y.isFinite)
                XCTAssertLessThan(hypot(star.head.x, star.head.y), 60)
            }
        }
    }
}
