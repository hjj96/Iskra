import Foundation

extension Battle {
    /// One release per stroke. Give the wrist time to open before the next
    /// tooth ring exits. A salvo must never spawn pointing through the pilot.
    func releaseBlade(_ mount: EquippedWeapon, stats: WeaponStats, state: inout MountedWeaponRuntime) {
        let first = state.shots == 0
        guard first ? state.cooldown <= 0 : state.pulse <= 0 else { return }
        let mill = mount.evolution == .sawmill
        let relay = mount.evolution == .relaySaw
        let left = mount.slot == .armL
        let reach = stats.number("range", default: 310) + 55
        var targets = targets(from: position, within: reach)
        if first {
            spreadPairedFire(mount, among: &targets)
            guard readyDirectFire(mount, state: &state, candidates: &targets), let index = targets.first else { return }
            state.aim = armoryAim(at: units[index].position)
            state.targetID = units[index].id
            state.shots = max(1, Int(stats.number("amount", default: 1)))
            state.fired = 0
            state.cooldown = stats.number("cd")
        }

        let joint = directConvergence(mount, sight: state.aim)
        let origin = muzzle(for: mount, direction: joint)
        let fan: Double = switch state.fired {
        case 0: 0
        case 1: 0.31
        case 2: -0.26
        default: 0.58
        }
        let bore = BattlePoint(angle: joint.direction + (left ? fan : -fan))
        var sight = bore
        var pick: Int?
        var best = first ? -Double.infinity : 0.90
        for index in targets.prefix(16) {
            let unit = units[index]
            let delta = unit.position - origin
            let toward = delta.normalized(or: joint)
            // Do not turn back for a target that crossed the wrist.
            guard toward.dot(joint) > 0.43 else { continue }
            let preferred = first && unit.id == state.targetID
            let score = toward.dot(bore) + (preferred ? 2 : 0) - delta.length * 0.00012
            guard score > best else { continue }
            best = score
            pick = unit.id
            sight = toward
            if preferred { break }
        }
        let aim = directConvergence(mount, sight: sight)
        let area = stats.number("area", default: 1) * armoryArea
        let launched = fireProjectile(mount, style: .disc, from: origin, direction: aim,
                                      speed: stats.number("speed"), damage: stats.number("dmg") * weaponPower,
                                      life: stats.number("dur", default: 3.2) * armoryDuration,
                                      radius: stats.number("size", default: 12) * sqrt(area),
                                      pierce: mill ? 99 : Int(stats.number("bounces", default: 1)) + 1) { flight in
            flight.targetID = pick
            flight.returns = relay
            flight.ricochet = mill ? 0 : stats.number("seek", default: 210)
            flight.ricochetAccelerates = relay
            flight.bounceWalls = mill
            flight.corrosion = stats.number("corrode")
            flight.knockback = 22
        }
        if launched {
            animateMount(mount, action: .recoil(nil), heading: aim.direction, duration: 0.114)
            state.swivel.track(aim, for: 0.15)
        }
        state.shots -= 1
        state.fired += 1
        state.pulse = mill ? 0.105 : 0.090
    }

    /// The Sawmill bounces against the visible playfield. A viewport that
    /// pans across an in-flight rotor can steer it inwards, never teleport it.
    func reflectMill(_ shot: inout Shot, flight: WeaponFlight, dt: Double) {
        let view = combatViewport
        let center = view?.center ?? position.vector
        let half = view?.halfExtent ?? Vector2(x: 200, y: 540)
        let padding = 1.24 * shot.radius
        let extent = Self.halfArena - padding
        let xMin = max(-extent, center.x - half.x + padding)
        let xMax = min(extent, center.x + half.x - padding)
        let yMin = max(-extent, center.y - half.y + padding)
        let yMax = min(extent, center.y + half.y - padding)
        let next = shot.position + shot.velocity * dt
        var normal = BattlePoint.zero
        if next.x < xMin, shot.velocity.x < 0 { normal.x = 1 }
        else if next.x > xMax, shot.velocity.x > 0 { normal.x = -1 }
        if next.y < yMin, shot.velocity.y < 0 { normal.y = 1 }
        else if next.y > yMax, shot.velocity.y > 0 { normal.y = -1 }
        if normal.x != 0 { shot.velocity.x = -shot.velocity.x }
        if normal.y != 0 { shot.velocity.y = -shot.velocity.y }
        guard normal != .zero else { return }
        emitWeapon(.impact, flight.mount, from: shot.position - normal * shot.radius * 0.88,
                   radius: shot.radius * 0.82, duration: 0.17, impactAxis: shot.velocity)
    }
}
