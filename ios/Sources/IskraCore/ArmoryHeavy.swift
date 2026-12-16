import Foundation

public struct SiegeAimCue: Equatable, Sendable {
    public let slot: MountSlot
    public let origin: Vector2
    public let target: Vector2
    public let heading: Double
    public let isLocked: Bool
    public let progress: Double
}

extension Battle {
    var weaponEffectsForPresentation: [WeaponEffectState] {
        let orbital = armory.fields.filter { $0.mount.evolution == .lance && $0.behavior == .timedBlast }
        guard !orbital.isEmpty else { return armory.effects }
        // The effect clock can run during a transformation. Use the actual field
        // clock for these targeting marks so they hold until their own impacts.
        let ordinary = armory.effects.filter { !($0.kind == .warning && $0.evolution == .lance) }
        return ordinary + orbital.map { field in
            WeaponEffectState(id: field.id, weapon: .rail, slot: field.mount.slot, evolution: .lance,
                              usesMountedOrigin: false, kind: .warning, position: field.center.vector,
                              target: field.center.vector, heading: 0, radius: field.radius,
                              time: visualTime - field.age, duration: field.duration)
        }
    }

    var siegeAimCues: [SiegeAimCue] {
        guard let mounts = armoryLoadout?.weapons, mounts.contains(where: { $0.evolution == .siegeSlug }) else { return [] }
        return mounts.compactMap(siegeAimCue)
    }

    private func siegeAimCue(_ mount: EquippedWeapon) -> SiegeAimCue? {
        guard mount.evolution == .siegeSlug,
              let state = armory.weapons[mount.slot], state.shots > 0, state.fired == 0, state.pulse > 0 else { return nil }
        let stats = mount.stats
        let origin = muzzle(for: mount, direction: state.aim)
        let reach = stats.number("range")
        return SiegeAimCue(slot: mount.slot, origin: origin.vector, target: (origin + state.aim * reach).vector,
                           heading: state.aim.direction, isLocked: state.pulse <= stats.number("lockTime"),
                           progress: min(1, max(0, 1 - state.pulse / stats.number("windup"))))
    }

    private func heavyTarget(_ mount: EquippedWeapon, range: Double) -> Int? {
        let candidates = targets(from: position, within: range, preferAir: mount.evolution == .longrail)
        if mount.weapon == .rail, let cold = preferredIcebreakerTarget(in: candidates) { return cold }
        if mount.evolution == .siegeSlug, bossIsRecovering,
           let boss = candidates.first(where: { units[$0].isBossActor }) {
            return boss
        }
        if mount.evolution == .longrail, let designated = candidates.first(where: {
            armory.designations[units[$0].id, default: 0] > time || units[$0].freezeUntil > time
        }) {
            return designated
        }
        return candidates.first
    }

    func fireHeavy(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        let rail = mount.weapon == .rail
        let range = stats.number("reach", default: stats.number("range", default: stats.number("length")))
        let windup = stats.number("windup", default: mount.weapon == .rail && mount.evolution == nil ? 0.22 : 0)
        if state.shots == 0 {
            guard state.cooldown <= 0, let target = heavyTarget(mount, range: range) else { return }
            state.shots = mount.evolution == .lance ? 1 : Int(stats.number("amount", default: 1))
            state.fired = 0
            state.targetID = units[target].id
            state.aim = armoryAim(at: units[target].position)
            state.cooldown = stats.number("cd") + windup
            state.pulse = windup
            if windup > 0 {
                let origin = muzzle(for: mount, direction: state.aim)
                animateMount(mount, action: .charge(0), heading: state.aim.direction, duration: windup)
                emitWeapon(.warning, mount, from: origin, to: origin + state.aim * range,
                           radius: rail ? stats.number("width") / 2 : 2, duration: windup, mountedOrigin: true)
            }
        }
        if state.pulse > stats.number("lockTime"), let target = state.targetID,
           let tracked = units.first(where: { $0.id == target && $0.health > 0 }) {
            state.aim = (tracked.position - position).normalized(or: state.aim)
        }
        if mount.weapon == .cannon { state.swivel.track(state.aim) }
        guard state.pulse <= 0 else { return }
        if state.fired > 0 && rail, let next = heavyTarget(mount, range: range) { state.aim = armoryAim(at: units[next].position) }
        let origin = muzzle(for: mount, direction: state.aim)
        if rail {
            let lance = mount.evolution == .lance
            let strength = stats.number(lance ? "rail" : "dmg") * weaponPower
            let length = stats.number("length")
            let width = stats.number("width") * armoryArea
            let icebreaker = linkStrength(.icebreak)
            animateMount(mount, action: .recoil(.chamber(state.fired % 2)), heading: state.aim.direction, duration: 0.15)
            emitWeapon(.beam, mount, from: origin, to: origin + state.aim * length, radius: width / 2, duration: 0.24,
                       mountedOrigin: true, link: icebreaker > 0 ? .icebreak : nil)
            for index in enemiesAlong(from: origin, direction: state.aim, length: length, width: width) {
                let target = units[index]
                hitWithIcebreaker(mount, damage: strength, at: index, strength: icebreaker,
                                  direction: state.aim, knockback: stats.number("kb"), stun: stats.number("stun"))
                if units[index].health < target.health {
                    emitWeapon(.impact, mount, from: target.position, to: target.position + state.aim * 12,
                               radius: 8, duration: 0.18, link: icebreaker > 0 ? .icebreak : nil,
                               altitude: target.radius * 0.5 * WeaponProjectileStyle.rocketHeightProjection)
                }
            }
            if lance {
                let radius = stats.number("radius") * armoryArea
                for (offset, target) in targets(from: position, within: 520).prefix(Int(stats.number("amount"))).enumerated() {
                    addField(WeaponField(id: issueID(), mount: mount, behavior: .timedBlast,
                                         center: units[target].position, duration: 0.60 + Double(offset) * 0.08, radius: radius,
                                         damage: stats.number("dmg") * weaponPower))
                }
            }
        } else {
            let extra = state.fired > 0
            fireProjectile(mount, style: .shell, from: origin, direction: state.aim, speed: stats.number("speed"),
                           damage: stats.number("dmg") * weaponPower * (extra ? 0.60 : 1), life: 0.97,
                           radius: mount.evolution == .siegeSlug ? 8 : 6, pierce: Int(stats.number("pierce")),
                           mountPort: extra ? .chamber(1) : .chamber(0)) { flight in
                flight.splash = stats.number("blast") * armoryArea
                flight.splashDamage = stats.number("blastDmg") * weaponPower * (extra ? 0.60 : 1)
                flight.knockback = 120
            }
            if mount.evolution == .twinchamber && !extra && state.reserve <= 0 {
                state.reserve = 4.5
                state.shots += 1
            }
        }
        state.shots -= 1
        state.fired += 1
        state.pulse = rail ? 0.14 : 0.30
    }

    func lobGrenades(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        let followup = state.shots > 0
        if followup {
            guard state.pulse <= 0 else { return }
            state.shots = 0
        } else {
            guard state.cooldown <= 0 else { return }
        }
        let candidates = targets(from: position, within: stats.number("range"), groundOnly: true)
        guard !candidates.isEmpty else { return }
        let blast = stats.number("blast") * armoryArea
        let damage = stats.number("dmg") * weaponPower
        let duration = stats.number("flight")
        let pinpoint = mount.evolution == .pinpoint
        let legal = followup && candidates.count > 1 ? candidates.filter { units[$0].id != state.targetID } : candidates
        let chosen = legal.max { first, second in
            if pinpoint { return units[first].health < units[second].health }
            let a = units[first].position
            let b = units[second].position
            let aCount = candidates.filter { (units[$0].position - a).length <= blast }.count
            let bCount = candidates.filter { (units[$0].position - b).length <= blast }.count
            return aCount < bCount
        } ?? candidates[0]
        let enemy = units[chosen]
        let leadScale = pinpoint ? 0.91 * prototypeGrenadeLeadMultiplier : 0.62
        let lead = BattlePoint(angle: enemy.heading) * (enemy.speed * duration * leadScale)
        let point = (enemy.position + lead).contained(in: Self.halfArena - 12)
        let direction = armoryAim(at: point)
        let source = muzzle(for: mount, direction: direction, port: followup ? 5 : 0)
        let gap = point - source
        let radius = blast * (followup ? 0.70 : 1)
        let focus = stats.number("focus") * armoryArea
        emitWeapon(.warning, mount, from: point, radius: radius, duration: duration, focusRadius: focus)
        fireProjectile(mount, style: .grenade, from: source, direction: gap.normalized(or: direction),
                       speed: max(1, gap.length / duration), damage: 0, life: duration, radius: 5,
                       mountedOrigin: !followup, mountPort: followup ? .chamber(1) : nil) { flight in
            flight.endpoint = point
            flight.flightDuration = duration
            flight.splash = radius
            flight.splashDamage = damage * (followup ? 0.6 : 1)
            flight.minFocusRadius = focus
            flight.outerDamage = stats.number("outerDamage", default: 1)
            flight.knockback = stats.number("centerPush")
        }
        if !followup {
            state.cooldown = stats.number("cd")
            if mount.evolution == .barrage {
                state.shots = 1
                state.pulse = 0.29
                state.targetID = enemy.id
            }
        }
    }
}
