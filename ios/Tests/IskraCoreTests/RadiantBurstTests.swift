import Foundation
import XCTest
@testable import IskraCore

final class RadiantBurstTests: XCTestCase {
    let center = CGPoint(x: -56.2, y: 33.5)
    let styles: [RadiantBurst.Style] = [.rocket, .shell, .grenade, .mine, .breakdown, .electric, .plasma, .reactor]
    func frame(_ style: RadiantBurst.Style, _ time: CGFloat, _ seed: Int = 535,
               quiet: Bool = false, crowded: Bool = false, heading: Double = 0.3) -> RadiantBurst {
        RadiantBurst(center: center, radius: 63, floor: 0.74, progress: time, heading: heading,
                     seed: seed, style: style, quiet: quiet, crowded: crowded)
    }

    func testIgnitionBubblesOnlyForCombustionAndTearClearOfTheOrigin() throws {
        for style in styles {
            let peak = frame(style, 0.3)
            if [.electric, .plasma, .breakdown].contains(style) {
                XCTAssertTrue(peak.pockets.isEmpty)
                continue
            }
            XCTAssertTrue(frame(style, 0).pockets.isEmpty)
            XCTAssertTrue(frame(style, 0.36, quiet: true).pockets.isEmpty)
            XCTAssertTrue(frame(style, 0.36, crowded: true).pockets.count <= 3)
            XCTAssertEqual(peak.pockets.count, style == .reactor ? 8 : style == .grenade ? 6 : 5)
            XCTAssertEqual(peak, frame(style, 0.3))
            XCTAssertNotEqual(peak.pockets, frame(style, 0.31).pockets)
            let early = try XCTUnwrap(frame(style, 0.08).pockets.first)
            let late = try XCTUnwrap(frame(style, 0.46).pockets.first)
            XCTAssertLessThan(hypot(early.foot.x-center.x, early.foot.y-center.y),
                              hypot(late.foot.x-center.x, late.foot.y-center.y))
            for n in 0...60 {
                for piece in frame(style, CGFloat(n)/60, Int.min).pockets {
                    for p in [piece.foot, piece.heel, piece.left, piece.crest, piece.right, piece.toe, piece.ridge] {
                        XCTAssertLessThan(hypot(p.x-center.x, p.y-center.y), 100)
                    }
                }
            }
            XCTAssertTrue(frame(style, 1).pockets.isEmpty)
        }
    }

    func testBlastLayersExpireAndReachTheDamageRadius() {
        for style in styles {
            var last: CGFloat = 0
            let ignition = frame(style, 0)
            XCTAssertEqual(ignition.flash, 1)
            for i in 0...45 {
                let t = CGFloat(i) / 45
                let stage = frame(style, t)
                XCTAssertGreaterThanOrEqual(stage.wave, last)
                XCTAssertLessThanOrEqual(stage.wave, 63.001)
                last = stage.wave
                for l in stage.fragments + stage.petals {
                    for p in [l.tip, l.left, l.right, l.foot, l.spine] {
                        XCTAssertLessThan(hypot(p.x - center.x, p.y - center.y), 100)
                    }
                }
            }
            XCTAssertEqual(last, 63, accuracy: 1e-8)
            for progress in [CGFloat(1), 2, .nan] {
                let end = frame(style, progress)
                XCTAssertEqual(end.flash + end.fade + end.emission, 0)
                XCTAssertTrue(end.fragments.isEmpty && end.petals.isEmpty)
            }
        }
    }

    func testDirectionalShellAerialMineAndCrowdBudget() {
        let q: CGFloat = 0.36
        XCTAssertGreaterThan(frame(.mine, q).origin.y, frame(.shell, q).origin.y)
        XCTAssertNotEqual(frame(.shell, q, heading: 0).petals, frame(.shell, q, heading: 1).petals)
        XCTAssertEqual(frame(.rocket, q, heading: 0).petals, frame(.rocket, q, heading: 1).petals)
        for style in styles {
            let normal = frame(style, q)
            let mild = frame(style, q, quiet: true)
            let busy = frame(style, q, crowded: true)
            XCTAssertEqual(normal, frame(style, q))
            XCTAssertNotEqual(normal, frame(style, q, Int.min))
            XCTAssertEqual(mild.origin, center)
            XCTAssertEqual(mild.wave, frame(style, 0.99, quiet: true).wave)
            XCTAssertTrue(mild.fragments.isEmpty)
            XCTAssertLessThan(mild.emission, busy.emission)
            XCTAssertLessThan(busy.emission, normal.emission)
            XCTAssertLessThanOrEqual(busy.fragments.count, 3)
            XCTAssertLessThanOrEqual(busy.petals.count, 5)
        }
    }

    func testDischargeHasIrregularKnotsButContinuousTips() {
        for seed in [Int.min, -3, 0, 5, 116, Int.max] {
            func sample(_ progress: CGFloat) -> DischargeArt {
                DischargeArt(start: .zero, end: CGPoint(x: 186, y: 0), seed: seed, progress: progress,
                             strength: 1, quiet: false, crowded: false)
            }
            let active = sample(0.35)
            let next = sample(0.36)
            XCTAssertEqual(active.forks.count, 2)
            XCTAssertEqual(active.conductor.count, next.conductor.count)
            var spacings = [CGFloat]()
            for i in 1..<active.conductor.count {
                let p = active.conductor[i]
                spacings.append(p.x - active.conductor[i-1].x)
                XCTAssertEqual(p.x, next.conductor[i].x)
                XCTAssertLessThan(abs(p.y-next.conductor[i].y), 0.2)
            }
            XCTAssertGreaterThan(spacings.min() ?? 0, 0)
            XCTAssertGreaterThan((spacings.max() ?? 0) - (spacings.min() ?? 0), 2.0)
            XCTAssertEqual(sample(0.35).conductor, active.conductor)
            XCTAssertTrue(sample(.nan).conductor.isEmpty)
        }
    }
}

extension EnemyPoseCadenceTests {
    func testCrowdCraftKeepMovingAndRepaintsAreStaggered() {
        for (rate, expectedNear, expectedRear) in [(120,30,15), (60,30,15), (30,24,8)] {
            var c = EnemyPoseCadence()
            for n in 0...rate { c.recordFrame(at: Double(n) / Double(rate)) }
            func pose(_ cadence: EnemyPoseCadence, _ index: Int) -> Int? {
                cadence.crowdSample(for: index, foreground: index < 6, visibleCount: 40)
            }
            var prev = (0..<40).map { pose(c, $0) }
            var hits = Array(repeating: 0, count: 40)
            for n in 1...rate {
                c.recordFrame(at: 1 + Double(n) / Double(rate))
                var batch = 0
                for actor in hits.indices {
                    let current = pose(c, actor)
                    if prev[actor] != current {
                        prev[actor] = current
                        batch += 1
                        hits[actor] += 1
                    }
                }
                XCTAssertLessThanOrEqual(batch, 20)
            }
            XCTAssertEqual(Array(hits.prefix(6)), Array(repeating: expectedNear, count: 6))
            XCTAssertEqual(Array(hits.suffix(34)), Array(repeating: expectedRear, count: 34))
            c.recordFrame(at: .nan)
            XCTAssertNil(pose(c, 9))
        }
    }
}

extension RadiantBurstTests {
    func testReactorDischargeLeadsToEjectionAndClearanceOnVisualClock() {
        for boss in BossID.allCases {
            for id in [nil, 2] as [Int?] {
                let profile = ReactorBreak(source: .init(actorID: 1, boss: boss, parentID: id),
                                           radius: .infinity, cryo: true)
                XCTAssertEqual(profile.radius, 35)
                if boss == .twins {
                    XCTAssertEqual(profile.fuel, id == nil ? .combustion : .frost)
                }
                let boot = profile.sample(at: profile.delay)
                XCTAssertEqual(boot.burn + boot.charge + boot.ejection, 0)
                let charged = profile.sample(at: profile.delay + 0.083)
                XCTAssertGreaterThan(charged.charge, 0.99)
                XCTAssertLessThan(charged.burn, 0.001)
                for hz in [30, 60, 120] {
                    var previous = boot
                    for frame in 0...hz {
                        let time = Double(frame)/Double(hz) + profile.delay
                        let v = profile.sample(at: time)
                        for value in [v.charge,v.echo,v.burn,v.shock,v.arc,v.fade,v.ejection] {
                            XCTAssertTrue((0...1).contains(value))
                        }
                        XCTAssertGreaterThanOrEqual(v.shock, previous.shock)
                        XCTAssertGreaterThanOrEqual(v.ejection, previous.ejection)
                        XCTAssertLessThanOrEqual(v.fade, previous.fade)
                        if v.echo > 0 { XCTAssertGreaterThan(v.burn, 0.27) }
                        previous = v
                    }
                }
                let last = profile.sample(at: ReactorBreak.hold)
                XCTAssertEqual(last.burn, 1)
                XCTAssertLessThanOrEqual(last.fade, 0.13)
                XCTAssertEqual(profile.sample(at: .nan).fade, 0)
            }
        }
    }
}
