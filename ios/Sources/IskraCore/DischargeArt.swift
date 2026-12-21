import Foundation

/// A projected, time-sampled discharge. Endpoints are real contacts and the
/// conductor is shared by the white filament, contour and low-opacity corona.
public struct DischargeArt: Sendable {
    public let conductor: [CGPoint]
    public let forks: [[CGPoint]]
    public let energy: CGFloat
    public let contact: CGFloat

    public init(start: CGPoint, end: CGPoint, seed: Int, progress: CGFloat,
                strength: CGFloat, quiet: Bool, crowded: Bool) {
        let age = progress.isFinite ? min(1, max(0, progress)) : 1
        let dx = end.x - start.x, dy = end.y - start.y
        let span = hypot(dx, dy)
        guard span.isFinite, span > 0.1, age < 1 else {
            conductor = []
            forks = []
            energy = 0
            contact = 0
            return
        }
        let along = CGPoint(x: dx / span, y: dy / span)
        let gain: CGFloat = strength.isFinite ? min(2, max(0.35, strength)) : 1
        let segments = max(5, Int(min(crowded ? 17 : 30, ceil(span / (quiet ? 22 : 8)))))
        let amplitude = min(span * 0.104, (quiet ? 2 : 8.6) * gain)
        let phase = CGFloat(seed % 1031) * 0.87
        let travel: CGFloat = quiet ? 1 : min(1, 0.25 + 4.1 * age)
        func point(_ distance: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: start.x + distance * along.x - side * along.y,
                    y: start.y + distance * along.y + side * along.x)
        }
        // Keep the large bends fixed for the duration of a hit. The smaller
        // bends carry a return stroke back to the gun, without any random
        // jumps between display frames or changes to the hit endpoints.
        func noise(_ knot: Int, _ salt: Int) -> CGFloat {
            var n = UInt32(truncatingIfNeeded: seed) &* 0x9E3779B9
            n = n &+ UInt32(knot &* 131 &+ salt) &* 0x7F4A7C15
            n = (n ^ (n >> 15)) &* 0x2C1B3C6D
            n = (n ^ (n >> 12)) &* 0x297A2D39
            return CGFloat((n ^ (n >> 15)) & 65535) / 32767.5 - 1
        }
        var spine = [start]
        var twigs = [[CGPoint]]()
        spine.reserveCapacity(segments + 1)
        let forkA = max(1, segments / 3 + Int(noise(0, 3)*1.6))
        let forkB = min(segments-1, max(forkA+1, 2*segments/3 + Int(noise(1, 3)*1.6)))
        for i in 1...segments {
            let at = (CGFloat(i) + (i == segments ? 0 : noise(i, 2) * 0.34)) / CGFloat(segments)
            let easing = min(1, min(at, 1-at)*6)
            let advance = span * at
            let bow = 0.59*sin(phase + at*7.2) + 0.26*sin(phase * 2 + at*14.1)
            let jitter = noise(i, 1) * 0.72
            let bend = quiet ? 0 : sin(phase + at*19.7 + 7.5*age) * 0.23
            let offset = amplitude * (bow + jitter + bend) * easing
            let here = i == segments ? end : point(advance, offset)
            if advance > span * travel {
                let prior = spine.last!
                let distance = (prior.x - start.x)*along.x + (prior.y - start.y)*along.y
                let t = max(0, min(1, (span * travel - distance) / max(0.01, advance - distance)))
                spine.append(CGPoint(x: prior.x + (here.x - prior.x) * t,
                                     y: prior.y + (here.y - prior.y) * t))
                break
            }
            spine.append(here)
            if !quiet && age < 0.84 && span > 28 && (i == forkA || (!crowded && i == forkB)) {
                let reach = min(span * 0.225, 22 * gain) * min(1, 0.17 + age*4.4)
                let side = (offset < 0 ? -reach : reach) * (1 + noise(i, 4)*0.27)
                let angle = 0.64 + 0.42*noise(i, 5)
                twigs.append([here, point(advance + reach*angle*0.56, offset + side*0.27),
                              point(advance + reach*angle*0.35, offset + side*0.57),
                              point(advance + reach*angle*0.79, offset + side*0.66),
                              point(advance + reach*angle, offset + side)])
            }
        }
        conductor = spine
        forks = twigs
        energy = min(1, (1 - age) * 1.76) * (quiet ? 0.75 : 1 - 0.16 * abs(sin(6.7 * age)))
        contact = travel < 1 ? 0 : max(0, 1 - abs(age - 0.32) * 2.45)
    }
}

/// A short ignition, a crown of radial streaks and a delayed falling layer.
/// Geometry is batched per material by the renderer. No nodes per star.
/// Screen coordinates have already been projected onto the combat plane.
public struct RocketBloom: Sendable {
    public struct Star: Sendable {
        public let tail: CGPoint
        public let middle: CGPoint
        public let head: CGPoint
        public let delayed: Bool
    }

    public let stars: [Star]
    public let alpha: CGFloat
    public let flash: CGFloat
    public let mainTint: UInt32
    public let secondTint: UInt32

    public init(center: CGPoint, radius: CGFloat, floor: CGFloat, seed: Int, progress: CGFloat,
                evolution: EvolutionID?, quiet: Bool, crowded: Bool) {
        let stage = min(1, max(0, progress))
        let sky = evolution == .skyguard
        let carpet = evolution == .carpet
        mainTint = sky ? 0x7ADFFF : carpet ? 0xFF9854 : 0xFFBF65
        secondTint = sky ? 0xBCA6FF : carpet ? 0xFF7893 : 0x7EE8FA
        flash = max(0, 1 - stage * 3.9)
        alpha = min(1, (1-stage) * 3.2) * (crowded ? 0.7 : 1)
        guard !quiet, stage < 1, radius > 1 else { stars = []; return }
        let spokes = crowded ? 6 : sky ? 10 : carpet ? 8 : 9
        let reach = max(12, min(65, radius))
        let phase = CGFloat(seed % 127) * 2.39996323
        var petals: [Star] = []
        petals.reserveCapacity(spokes + 5)
        for i in 0..<(spokes + (crowded ? 0 : 5)) {
            let after = i >= spokes
            let count = after ? 5 : spokes
            let theta = phase + 2 * .pi * CGFloat(i) / CGFloat(count) + (after ? 0.35 : 0)
            let delay: CGFloat = after ? 0.26 : (i.isMultiple(of: 2) ? 0 : 0.038)
            let t = (stage - delay) / (after ? 0.74 : 0.94)
            guard t > 0 && t <= 1 else { continue }
            let speed = reach * (0.74 + 0.155 * sin(phase * 2 + CGFloat(i)*5.13))
            let u = cos(theta) * speed, v = sin(theta) * speed * floor
            let lift = (sky ? 0.43 : 0.30) * speed
            let gravity = (after ? 0.55 : 0.43) * speed
            let spread: CGFloat = after ? 0.75 : 1
            func point(_ age: CGFloat) -> CGPoint {
                let along = 1 - pow(1 - age, 2.42)
                let distance = along * spread + (after ? 0.28 : 0.11)
                let rise = lift * along - gravity * age * age + (after ? speed * 0.25 : 0)
                return CGPoint(x: center.x + u * distance, y: center.y + v * distance + rise)
            }
            let trail = min(t, (after ? 0.18 : 0.24) * (1 - 0.53*t))
            petals.append(Star(tail: point(t-trail), middle: point(t-trail*0.5), head: point(t), delayed: after))
        }
        stars = petals
    }
}

/// The pressure wave stays on the floor while its crystal fragments rise.
/// Each shard is two small facets sharing the same spine. Their size falls
/// to zero before the next sphere in the volley reaches this point.
public struct PlasmaBurst: Sendable {
    public struct Facet: Sendable, Equatable {
        public let foot, crest, left, right: CGPoint
    }
    public let wave: CGFloat
    public let fade: CGFloat
    public let facets: [Facet]

    public init(center: CGPoint, radius: CGFloat, floor: CGFloat, progress: CGFloat,
                seed: Int, quiet: Bool, crowded: Bool) {
        let age = min(1, max(0, progress))
        let rise = quiet ? 0.87 : 1 - pow(1 - age, 3)
        wave = max(0, radius) * (0.25 + 0.75 * rise)
        fade = (1 - age) * (quiet ? 0.63 : crowded ? 0.78 : 1)
        let count = quiet ? 0 : crowded ? 3 : 5
        guard count > 0, radius > 0, age < 1 else { facets = []; return }
        var shards = [Facet]()
        shards.reserveCapacity(count)
        let initialAngle = CGFloat(seed % 53) * 0.81
        let travel = wave
        for index in 0..<count {
            let angle = initialAngle + CGFloat(index) * 2 * .pi / CGFloat(count)
            let x = cos(angle), y = sin(angle)
            let size = radius * (1 - age) * (index.isMultiple(of: 2) ? 0.21 : 0.15)
            let reach = travel * (index.isMultiple(of: 2) ? 0.83 : 0.69)
            let lift = radius * (0.09 + 0.37 * sin(age * .pi))
            func point(_ dx: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: center.x + x * (reach + dx * size) - y * side * size,
                        y: center.y + y * (reach + dx * size) * floor + x * side * size + lift)
            }
            shards.append(Facet(foot: point(-0.74, 0), crest: point(1.09, 0),
                                left: point(-0.14, 0.42), right: point(-0.14, -0.42)))
        }
        facets = shards
    }
}
