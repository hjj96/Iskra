import Foundation

/// A mounted swarm has no world-space origin. The scene projects its local
/// offsets around the same interpolated position used to draw the robot.
public struct NaniteSwarm: Sendable, Equatable {
    public let radius: Double
    public let evolution: EvolutionID?

    public struct Particle: Equatable, Sendable {
        public let offset: Vector2
        public let front: Bool
        public let spin: Double
        public let size: Double
    }

    init(stats: WeaponStats, area: Double, evolution: EvolutionID?) {
        self.radius = stats.number("radius") * stats.number("area", default: 1) * area
        self.evolution = evolution
    }

    public func count(reduceMotion: Bool) -> Int {
        reduceMotion ? 12 : evolution == .goo ? 46 : evolution == .repairSwarm ? 18 : 30
    }

    /// The two passes in the web renderer use the same tilted 3D orbits.
    /// Project once and give each particle its depth relative to the chassis.
    public func particle(_ index: Int, at time: Double, groundScale: Double, reduceMotion: Bool) -> Particle {
        let clock = reduceMotion ? 0 : time
        let rings = evolution == .goo ? 4 : 3
        let perRing = (count(reduceMotion: reduceMotion) + rings - 1) / rings
        let ring = index % rings
        let step = Double(index / rings)
        let tilt = 0.32 + Double(ring) * 0.05
        let axis = Double(ring) * 2 * .pi / Double(rings) + 0.4
        let speed = (1.2 + Double(ring) * 0.3) * (ring.isMultiple(of: 2) ? 1 : -1)
        let angle = clock * speed + step * 2 * .pi / Double(perRing)
        let reach = radius * (0.6 + 0.25 * sin(step * 1.7 + Double(ring)))
        let along = cos(angle) * reach
        let across = sin(angle) * reach
        let x = along * cos(axis) - across * cos(tilt) * sin(axis)
        let y = along * sin(axis) + across * cos(tilt) * cos(axis)
        let z = across * sin(tilt)
        let verticalScale = sqrt(max(0, 1 - groundScale * groundScale))
        return Particle(offset: Vector2(x: x, y: y * groundScale + (z + 14) * verticalScale),
                        front: z * groundScale > y * verticalScale,
                        spin: -clock * 5 - Double(index) * 1.3, size: 1.9 + Double(index % 3) * 0.55)
    }
}

extension Battle {
    var mountedNaniteSwarm: NaniteSwarm? {
        guard let mount = armoryLoadout?[.nanites] else { return nil }
        return NaniteSwarm(stats: combatStats(for: mount), area: armoryArea, evolution: mount.evolution)
    }
}
