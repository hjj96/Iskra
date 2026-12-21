import Foundation

/// A carried enemy stays an enemy mesh. The magnetic field follows that
/// mesh through the hold, orbit and release, including a moving camera.
public struct MagneticCapture: Equatable, Sendable {
    public enum Phase: Sendable { case held, rail, orbit, launched }
    public let slot: MountSlot
    public let phase: Phase
    public let axis: Double
    public let progress: Double
    public let lift: Double
}

extension Battle {
    func magneticCaptures(shots: [Shot]) -> [Int: MagneticCapture] {
        guard let loadout = armoryLoadout, loadout[.magnet] != nil else { return [:] }
        var frames: [Int: MagneticCapture] = [:]
        for mount in loadout.weapons where mount.weapon == .magnet {
            guard let state = armory.weapons[mount.slot], !state.held.isEmpty else { continue }
            let storm = mount.evolution == .magstorm
            let rail = mount.evolution == .magRail
            let cycle = storm ? max(0.1, mount.stats.number("cycle", default: 3)) : 0.62
            let remaining = storm ? state.cooldown : state.active
            let progress = min(1, max(0, 1 - remaining / cycle))
            for id in state.held {
                let raised = storm ? 8.0 : (rail ? 15.0 : 11.0) * min(1, progress * 4)
                frames[id] = MagneticCapture(slot: mount.slot, phase: storm ? .orbit : rail ? .rail : .held,
                                             axis: state.aim.direction, progress: progress, lift: raised)
            }
        }
        for shot in shots {
            guard let f = shot.armory, let id = f.throwID else { continue }
            let progress = min(1, max(0, shot.age / 0.55))
            let raised = f.mount.evolution == .magstorm ? 8.0 : f.mount.evolution == .magRail ? 15.0 : 11.0
            let elevation = raised * max(0, 1 - progress * progress) + sin(.pi * progress) * 7
            frames[id] = MagneticCapture(slot: f.mount.slot, phase: .launched, axis: shot.velocity.direction,
                                         progress: progress, lift: elevation)
        }
        return frames
    }

    /// The magnetic head sits outside the wrist. Give arcs from duplicate
    /// mounts separate halves and stagger large groups across two ranks.
    private func carryPosition(_ index: Int, offset: Int, count: Int, mount: EquippedWeapon,
                               aim: BattlePoint, elapsed: Double) -> BattlePoint {
        let left = mount.slot == .armL || mount.slot == .shL
        let sign = left ? 1.0 : -1.0
        let twin = armoryLoadout?.singleMount(of: .magnet) == nil
        let shoulder = mount.slot == .shL || mount.slot == .shR
        let rail = mount.evolution == .magRail
        // Every contributing wrist uses the same moving frame, even when
        // opposite crowds were acquired on the first tick.
        let direction = twin && !rail ? playerOrientationForMounts : aim.direction
        let side = twin ? (shoulder ? 1.99 : 0.71) : 0.17
        let countInRow = count > 4 ? (count + 1 - offset % 2) / 2 : count
        let seat = count > 4 ? offset / 2 : offset
        let gap = countInRow <= 1 ? 0.0 : (Double(seat) - Double(countInRow - 1) * 0.5)
        let outside = count > 4 && !offset.isMultiple(of: 2)
        let spacing = twin ? (countInRow > 3 ? 0.345 : 0.47) : 0.57
        let yaw = direction + sign * (side + gap * spacing + (outside ? 0.074 : 0))
        let rank = outside ? 34.0 : 0.0
        let reach = (twin ? 62.0 : 53.0) + units[index].radius + rank + (twin && shoulder ? 11 : 0)
        let pulse = elapsed * 8 + Double(offset) * .pi / 3
        let wobble = rail ? -6 * sin(elapsed * 4) : cos(pulse) * 4
        return position + BattlePoint(angle: yaw) * (reach + wobble)
    }
}

extension Battle {
    func useMagnet(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime,
                   walkingDirection: BattlePoint, dt: Double = 1.0 / 60) {
        let held = state.held.compactMap { id in
            units.firstIndex { $0.id == id && $0.health > 0 }
        }
        state.held = held.map { units[$0].id }
        let area = stats.number("area", default: 1) * armoryArea
        let range = stats.number("range") * area
        if mount.evolution == .magstorm {
            runMagneticStorm(mount, stats, &state, held: held, range: range, area: area, dt: dt)
            return
        }
        let isLinear = mount.evolution == .magRail
        if !held.isEmpty {
            if state.active > 0 {
                let guided = usesMountTracking && !replaysPreviousArmory
                let aim = isLinear || guided ? state.aim : facing
                if guided { state.swivel.track(aim, for: 0.12) }
                let origin = muzzle(for: mount, direction: aim)
                let elapsed = 0.62 - state.active
                for (offset, index) in held.enumerated() {
                    let spread = held.count > 1 ? (Double(offset) / Double(held.count - 1) - 0.5) * 1.2 : 0
                    let anchor = origin + BattlePoint(angle: aim.direction + spread) * 26
                    let wobble = BattlePoint(angle: elapsed * 9 + Double(offset) * 2 * .pi / Double(held.count))
                    let heldPoint = guided
                        ? carryPosition(index, offset: offset, count: held.count, mount: mount, aim: aim, elapsed: elapsed)
                        : anchor + wobble * 12
                    pullMagnetUnit(index, toward: heldPoint, rate: elapsed < 0.35 ? 9 : 16, dt: dt)
                    if state.pulse <= 0 {
                        emitWeapon(.arc, mount, from: origin, to: units[index].position, radius: 2, duration: 0.16)
                    }
                }
                if state.pulse <= 0 { state.pulse = 0.12 }
            } else {
                let unavailable = Set(state.held).union(airliftedMagnetUnits)
                for index in held {
                    let origin = units[index].position
                    let aim: BattlePoint
                    if isLinear {
                        aim = state.aim
                    } else if let target = targets(from: origin, within: 460, excluding: unavailable).first {
                        aim = (units[target].position - origin).normalized(or: facing)
                    } else {
                        aim = facing
                    }
                    throwMagnetUnit(index, with: mount, stats: stats, direction: aim, area: area)
                }
                if usesMountTracking && !replaysPreviousArmory {
                    animateMount(mount, action: .recoil(nil), heading: state.aim.direction, duration: 0.18)
                }
                state.held.removeAll()
            }
            return
        }

        guard state.cooldown <= 0 else { return }
        let eligible = magnetCandidates(within: range, groundOnly: isLinear, excluding: magnetizedRaidUnits)
        let count = isLinear ? 1 : Int(stats.number("amount", default: 1))
        state.held = eligible.prefix(count).map { units[$0].id }
        guard !state.held.isEmpty else {
            state.cooldown = 0.25
            return
        }
        state.aim = walkingDirection.normalized(or: facing)
        if usesMountTracking && !replaysPreviousArmory {
            if !isLinear {
                state.aim = (units[eligible[0]].position - position).normalized(or: facing)
                for other in MountSlot.allCases where other != mount.slot {
                    guard let paired = armory.weapons[other], !paired.held.isEmpty,
                          paired.evolution == nil else { continue }
                    state.aim = paired.aim
                    break
                }
            }
            animateMount(mount, action: .ignite, heading: state.aim.direction, duration: 0.18)
        }
        state.active = 0.62
        state.cooldown = stats.number("cd")
        state.pulse = 0
        attractMagnetLoot(within: range * 1.6)
        emitWeapon(.zone, mount, from: position, radius: range, duration: 0.30)
    }

    private func runMagneticStorm(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime,
                                  held: [Int], range: Double, area: Double, dt: Double) {
        let cycle = stats.number("cycle", default: 3)
        if state.fired == 0 {
            state.fired = 1
            state.cooldown = cycle
            state.aim = BattlePoint(x: 1, y: 0)
        }
        var orbital = held
        let inFlight = magnetizedRaidUnits
        if state.pulse <= 0, orbital.count < Int(stats.number("amount")) {
            state.pulse = 0.18
            let unavailable = Set(state.held).union(inFlight)
            if let next = magnetCandidates(within: range, groundOnly: false, excluding: unavailable).first {
                orbital.append(next)
                state.held.append(units[next].id)
            }
            attractMagnetLoot(within: stats.number("range") * 1.3)
        }
        let orbitRadius = stats.number("orbit") * area
        let rotation = state.aim.direction + stats.number("rot") * dt / outputCooldown * (overdriveRemaining > 0 ? 2 : 1)
        state.aim = BattlePoint(angle: rotation)
        let origin = muzzle(for: mount, direction: facing)
        let collisionDamage = stats.number("dmg") * weaponPower * 0.5
        let unavailable = Set(state.held).union(inFlight)
        for (offset, index) in orbital.enumerated() {
            let angle = rotation + Double(offset) * 2 * .pi / Double(orbital.count)
            let anchor = position + BattlePoint(angle: angle) * orbitRadius
            pullMagnetUnit(index, toward: anchor, rate: 16, dt: dt)
            if state.reserve <= 0 {
                let center = units[index].position
                let reach = units[index].radius + 6
                emitWeapon(.arc, mount, from: origin, to: center, radius: 2, duration: 0.34)
                for target in targets(from: center, within: reach, excluding: unavailable) {
                    applyWeaponDamage(collisionDamage, to: target, source: .weapon(mount.weapon))
                    let direction = (units[target].position - center).normalized(or: facing)
                    shove(target, direction: direction, force: 180)
                }
            }
        }
        if state.reserve <= 0 {
            state.reserve = 0.35
            if !orbital.isEmpty { emitWeapon(.zone, mount, from: position, radius: orbitRadius, duration: 0.39) }
        }
        guard state.cooldown <= 0 else { return }
        state.cooldown += cycle
        guard !orbital.isEmpty else { return }
        for index in orbital {
            let outward = (units[index].position - position).normalized(or: facing)
            throwMagnetUnit(index, with: mount, stats: stats, direction: outward, area: area)
        }
        if usesMountTracking && !replaysPreviousArmory {
            animateMount(mount, action: .recoil(nil), heading: facing.direction, duration: 0.18)
        }
        state.held.removeAll()
        emitWeapon(.blast, mount, from: position, radius: orbitRadius, duration: 0.40)
    }

    private func magnetCandidates(within range: Double, groundOnly: Bool, excluding unavailable: Set<Int>) -> [Int] {
        targets(from: position, within: range, groundOnly: groundOnly, excluding: unavailable).filter {
            let unit = units[$0]
            let plated = unit.vanguard.map { $0.phase == .aim || $0.phase == .strike } ?? false
            return !plated && !unit.isBossPart && unit.fieldElite == nil && unit.kind != .egg && unit.kind != .coreNode
                && (unit.position - position).length <= range
        }
    }

    private func attractMagnetLoot(within range: Double) {
        for index in loot.indices where !loot[index].pulled && (loot[index].position - position).length < range {
            loot[index].pulled = true
        }
    }

    private func pullMagnetUnit(_ index: Int, toward anchor: BattlePoint, rate: Double, dt: Double) {
        let blended = units[index].position + (anchor - units[index].position) * (1 - exp(-dt * rate))
        units[index].position = blended.contained(in: Self.halfArena - units[index].radius)
        units[index].heading += 12 * dt
        units[index].impulse = .zero
        units[index].stun = max(units[index].stun, 0.04)
    }

    private func throwMagnetUnit(_ index: Int, with mount: EquippedWeapon, stats: WeaponStats,
                                 direction: BattlePoint, area: Double) {
        let enemy = units[index]
        let speed = stats.number("speed")
        let damage = stats.number("dmg") * weaponPower
        let splash = stats.number("blast") * area
        let slam = stats.number("slam", default: stats.number("dmg") * 0.8) * weaponPower
        fireProjectile(mount, style: .thrown, from: enemy.position, direction: direction, speed: speed, damage: damage,
                       life: 0.55, radius: enemy.radius + 4, pierce: 20, muzzleFlash: false) { flight in
            flight.throwID = enemy.id
            flight.slamDamage = slam
            flight.splash = splash
            flight.splashDamage = damage * 0.6
            flight.knockback = 240
            flight.link = linkStrength(.meteor) > 0 ? .meteor : nil
        }
        emitWeapon(.beam, mount, from: enemy.position, to: enemy.position + direction * 55, radius: 2, duration: 0.19)
    }
}
