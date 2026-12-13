import Foundation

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
                let aim = isLinear ? state.aim : facing
                let origin = muzzle(for: mount, direction: aim)
                let elapsed = 0.62 - state.active
                for (offset, index) in held.enumerated() {
                    let spread = held.count > 1 ? (Double(offset) / Double(held.count - 1) - 0.5) * 1.2 : 0
                    let anchor = origin + BattlePoint(angle: aim.direction + spread) * 26
                    let wobble = BattlePoint(angle: elapsed * 9 + Double(offset) * 2 * .pi / Double(held.count))
                    pullMagnetUnit(index, toward: anchor + wobble * 12, rate: elapsed < 0.35 ? 9 : 16, dt: dt)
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
                state.held.removeAll()
            }
            return
        }

        guard state.cooldown <= 0 else { return }
        let eligible = magnetCandidates(within: range, groundOnly: isLinear, excluding: airliftedMagnetUnits)
        let count = isLinear ? 1 : Int(stats.number("amount", default: 1))
        state.held = eligible.prefix(count).map { units[$0].id }
        guard !state.held.isEmpty else {
            state.cooldown = 0.25
            return
        }
        state.aim = walkingDirection.normalized(or: facing)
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
        let inFlight = airliftedMagnetUnits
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
        state.held.removeAll()
        emitWeapon(.blast, mount, from: position, radius: orbitRadius, duration: 0.40)
    }

    private func magnetCandidates(within range: Double, groundOnly: Bool, excluding unavailable: Set<Int>) -> [Int] {
        targets(from: position, within: range, groundOnly: groundOnly, excluding: unavailable).filter {
            let unit = units[$0]
            return !unit.isBossPart && unit.fieldElite == nil && unit.kind != .egg && unit.kind != .coreNode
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
