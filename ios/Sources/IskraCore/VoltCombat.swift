import Foundation

/// A normal bolt relays through a line. Storm has three independent lanes.
/// A ball pierces and emits a star at each contact, with no recursive hits.
struct VoltPattern {
    let lanes: Int
    let contacts: Int
    let jumps: Int
    let jumpRadius: Double
    let impactScale: Double
    let jumpScale: Double
    let speed: Double
    let radius: Double
    let interval: Double

    init(mount: EquippedWeapon, stats: WeaponStats, area: Double) {
        let ball = mount.evolution == .longcurve
        let storm = mount.evolution == .triad
        let size = sqrt(max(0.01, stats.number("area", default: 1) * area))
        lanes = storm ? 3 : 1
        contacts = ball ? 4 : 1
        jumps = storm ? 2 : min(3, mount.stage)
        jumpRadius = (ball ? 84 : 72) * size
        impactScale = stats.number("outboundScale", default: 1)
        jumpScale = (ball ? 0.42 : 0.64) * stats.number("returnScale", default: 1)
        speed = stats.number("speed") * (ball ? 0.66 : 1.24)
        radius = (ball ? 9 : storm ? 4.5 : 4) * size
        interval = stats.number("cd") * (storm || ball ? 0.74 : 0.58)
    }
}

extension Battle {
    func fireVolt(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        guard state.cooldown <= 0 else { return }
        let range = stats.number("range")
        var candidates = targets(from: position, within: range)
        spreadPairedFire(mount, among: &candidates)
        guard readyDirectFire(mount,state:&state,candidates:&candidates), let index = candidates.first else { return }
        let target = units[index].position
        let forward = armoryAim(at: target)
        let origin = muzzle(for: mount, direction: forward)
        let axis = directConvergence(mount,sight:(target-origin).normalized(or:forward))
        state.swivel.track(axis)
        let heading = axis.direction
        let form = VoltPattern(mount: mount, stats: stats, area: armoryArea)
        let damage = stats.number("dmg") * weaponPower * (form.lanes == 3 ? 0.72 : 1)
        // Start on axis. A full projectile pool must not leave only a side lane.
        for lane in 0..<form.lanes {
            let angle = heading + (lane == 0 ? 0 : lane == 1 ? -0.215 : 0.215)
            guard fireProjectile(mount, style: .bolt, from: origin, direction: .init(angle: angle),
                                 speed: form.speed, damage: damage, life: (range + 18) / form.speed,
                                 radius: form.radius, pierce: form.contacts, muzzleFlash: lane == 0,
                                 mountPort: lane == 0 ? nil : .voltWing(left: lane == 1),
                                 setup: {
                                     $0.launch = origin
                                     $0.projectedAim = ProjectileAim(from: origin, at: units[index], speed: form.speed,
                                                                     radius: form.radius)
                                 }) else { break }
            state.cooldown = form.interval
        }
    }

    /// The arc ledger is local to this contact, so nearby robots cannot
    /// ping-pong a chain or let one snake absorb every jump via its joints.
    func conductVolt(_ mount: EquippedWeapon, from start: Int, damage: Double, pattern: VoltPattern) {
        let root = units[start]
        var visited = [root.serpentJoint?.parent ?? root.id]
        var origin = root.position
        var height = root.impactHeight
        var strength = damage * pattern.jumpScale
        for hop in 0..<pattern.jumps {
            var next: Int?
            var shortest = Double.infinity
            for index in units.indices {
                let target = units[index]
                guard target.health > 0, target.phaseUntil <= time, !target.isFieldCache,
                      !visited.contains(target.serpentJoint?.parent ?? target.id) else { continue }
                let delta = target.position - origin
                let distanceSquared = delta.dot(delta)
                let reach = pattern.jumpRadius + target.radius
                guard distanceSquared < shortest, distanceSquared <= reach * reach else { continue }
                next = index
                shortest = distanceSquared
            }
            guard let index = next else { break }
            let target = units[index]
            let multiplier = techniqueMultiplier(.returnCut, for: target)
            guard applyWeaponDamage(strength * multiplier, to: index, source: .weapon(.volt)) != nil else { break }
            visited.append(target.serpentJoint?.parent ?? target.id)
            if multiplier > 1 { showTechnique(.returnCut, at: target.position) }
            let radial = pattern.contacts > 1
            emitWeapon(.arc, mount, from: origin, to: target.position, radius: radial ? 3.4 : 2.8,
                       duration: 0.19, altitude: height, targetAltitude: target.impactHeight,
                       visualDelay: radial ? 0 : 0.028 * Double(hop))
            if !radial {
                origin = target.position
                height = target.impactHeight
                strength *= 0.82
            }
        }
    }
}
