import Foundation

/// A mounted swarm has no world-space origin. The scene projects its local
/// offsets around the same interpolated position used to draw the robot.
public struct NaniteSwarm: Sendable, Equatable {
    public let slot: MountSlot
    public let paired: Bool
    public let radius: Double
    public let evolution: EvolutionID?

    public struct Particle: Equatable, Sendable {
        /// World offsets in simulation units and the derivative of the same
        /// orbit. Local z is measured above the rotating chassis origin.
        public let location: SIMD3<Double>
        public let tangent: SIMD3<Double>
        public let offset: Vector2
        public let front: Bool
        /// Direction of travel projected onto the blueprint, in radians.
        public let spin: Double
        public let facingDepth: Double
        public let foreshortening: Double
        public let size: Double
    }

    init(stats: WeaponStats, area: Double, evolution: EvolutionID?, slot: MountSlot = .back, paired: Bool = false) {
        self.slot = slot
        self.paired = paired
        self.radius = stats.number("radius") * stats.number("area", default: 1) * area
        self.evolution = evolution
    }

    public func count(reduceMotion: Bool) -> Int {
        if reduceMotion { return paired ? 8 : 12 }
        let full = evolution == .goo ? 46 : evolution == .repairSwarm ? 18 : 30
        return paired ? min(28, full) : full
    }

    /// The two passes in the web renderer use the same tilted 3D orbits.
    /// Project once and give each particle its depth relative to the chassis.
    public func particle(_ index: Int, at time: Double, groundScale: Double, reduceMotion: Bool) -> Particle {
        let reverse = paired && slot == .back
        let clock = reduceMotion ? 0 : (reverse ? -time : time)
        let rings = evolution == .goo ? 4 : 3
        let perRing = (count(reduceMotion: reduceMotion) + rings - 1) / rings
        let ring = index % rings
        let step = Double(index / rings)
        let tilt = 0.32 + Double(ring) * 0.05
        let axis = Double(ring) * 2 * .pi / Double(rings) + (reverse ? 1.06 : 0.4)
        let speed = (1.2 + Double(ring) * 0.3) * (ring.isMultiple(of: 2) ? 1 : -1)
        let angle = clock * speed + step * 2 * .pi / Double(perRing)
        let reach = radius * (0.6 + 0.25 * sin(step * 1.7 + Double(ring)))
        let along = cos(angle) * reach
        let across = sin(angle) * reach
        let x = along * cos(axis) - across * cos(tilt) * sin(axis)
        let y = along * sin(axis) + across * cos(tilt) * cos(axis)
        let z = across * sin(tilt)
        let verticalScale = sqrt(max(0, 1 - groundScale * groundScale))
        // Differentiate the very same tilted orbit. A tiny, luminous needle
        // changes its apparent length in a turn, with its wake pointing back.
        // This is independent of the damage cadence and of the previous frame.
        let handed = (reverse ? -1.0 : 1.0) * (speed < 0 ? -1 : 1)
        let du = -sin(angle) * handed
        let dv = cos(angle) * handed
        let vx = du * cos(axis) - dv * cos(tilt) * sin(axis)
        let vy = (du * sin(axis) + dv * cos(tilt) * cos(axis))*groundScale + dv*sin(tilt)*verticalScale
        let depth = (z * groundScale - y * verticalScale) / max(0.01,reach)
        return Particle(location: SIMD3(x, y, z + 14),
                        tangent: SIMD3(vx, du * sin(axis) + dv * cos(tilt) * cos(axis), dv * sin(tilt)),
                        offset: Vector2(x: x, y: y * groundScale + (z + 14) * verticalScale),
                        front: depth > 0, spin: atan2(vy,vx), facingDepth: depth,
                        foreshortening: min(1,hypot(vx,vy)), size: 1.9 + Double(index % 3) * 0.55)
    }
}

extension Battle {
    var mountedNaniteSwarms: [NaniteSwarm] {
        guard let loadout = armoryLoadout, loadout[.nanites] != nil else { return [] }
        let paired = loadout.singleMount(of: .nanites) == nil
        return loadout.weapons.compactMap { mount in
            guard mount.weapon == .nanites else { return nil }
            return NaniteSwarm(stats: combatStats(for: mount), area: armoryArea, evolution: mount.evolution,
                               slot: mount.slot, paired: paired)
        }
    }
}
