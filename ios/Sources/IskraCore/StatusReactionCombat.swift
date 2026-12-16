import Foundation

struct StatusReactionRuntime {
    var discovered = Set<StatusReaction>()
    var pulses = [StatusReactionPulse]()
    var readyAt: [Int: Double] = [:]
    var captionAt: [StatusReaction: Double] = [:]
    var pools = [ThermitePool]()
}

struct ThermitePool {
    let center: BattlePoint
    let radius: Double
    let expiresAt: Double
    var nextTick: Double
}

extension Unit {
    func combatStatuses(at time: Double) -> Set<EnemyCombatStatus> {
        var statuses = Set<EnemyCombatStatus>()
        if burn.map({ $0.until > time }) == true { statuses.insert(.burn) }
        if chilledUntil > time { statuses.insert(.chill) }
        if frost > 0 { statuses.insert(.frost) }
        if freezeUntil > time { statuses.insert(.frozen) }
        if corrosionUntil > time { statuses.insert(.corrode) }
        if shockUntil > time { statuses.insert(.shock) }
        return statuses
    }
}

extension Battle {
    public var discoveredStatusReactions: Set<StatusReaction> { reactionCombat.discovered }

    public var statusReactionEvents: [StatusReactionPulse] {
        reactionCombat.pulses.filter { visualTime < $0.impactTime + $0.duration }
    }

    func canReceiveCombatStatus(at index: Int) -> Bool {
        let unit = units[index]
        return (unit.health > 0 || unit.lastStatusHitAt == time) && unit.phaseUntil <= time
            && !unit.isFieldCache && unit.serpentJoint == nil
    }

    func applyBurn(_ damage: Double, mount: EquippedWeapon? = nil, to index: Int, deathBlast: Double = 0,
                   fromReaction: Bool = false, scalesWithPrototype: Bool = false) {
        guard damage > 0, canReceiveCombatStatus(at: index) else { return }
        let unit = units[index]
        if !fromReaction {
            if isReactionCold(unit), triggerStatusReaction(.thermo, at: index) { return }
            if unit.burn?.until ?? 0 <= time {
                if unit.corrosionUntil > time { triggerStatusReaction(.thermite, at: index) }
                else if unit.shockUntil > time { triggerStatusReaction(.plasma, at: index) }
            }
        }
        let existing = units[index].burn.flatMap { $0.until > time ? $0 : nil }
        let duration = time + 2.6
        let newest = WeaponBurn(mount: mount, damage: damage, until: duration, nextTick: existing?.nextTick ?? time,
                                deathBlast: deathBlast, scalesWithPrototype: scalesWithPrototype)
        if var previous = existing, effectiveStatusBurn(previous) > effectiveStatusBurn(newest) {
            previous.until = max(previous.until, duration)
            units[index].burn = previous
        } else {
            units[index].burn = newest
        }
    }

    func effectiveStatusBurn(_ burn: WeaponBurn) -> Double {
        burn.damage * (burn.scalesWithPrototype ? prototypeDamageMultiplier : 1)
    }

    @discardableResult
    func applyStatusChill(_ slow: Double, frost: Double = 0, freezeDuration: Double = 1.5, to index: Int,
                          movementDuration: Double = 1.2, permitsFrost: Bool = true,
                          fromReaction: Bool = false) -> Bool {
        guard slow > 0 || frost > 0, canReceiveCombatStatus(at: index) else { return false }
        let wasChilled = units[index].chilledUntil > time
        noteWeaponChill(at: index)
        applySlow(slow, until: time + movementDuration, to: index)
        if !fromReaction && !wasChilled {
            let unit = units[index]
            if unit.shockUntil > time { triggerStatusReaction(.superconductor, at: index) }
            else if unit.isBossActor, unit.burn?.until ?? 0 > time { triggerStatusReaction(.thermo, at: index) }
            else if unit.isBossActor, unit.corrosionUntil > time { triggerStatusReaction(.brittle, at: index) }
        }
        guard !units[index].isBossActor else { return false }
        if permitsFrost { units[index].frost += frost }
        if !fromReaction, units[index].frost >= 50 {
            if units[index].burn?.until ?? 0 > time, triggerStatusReaction(.thermo, at: index) { return false }
            if units[index].corrosionUntil > time, triggerStatusReaction(.brittle, at: index) { return false }
        }
        guard units[index].frost >= 100 else { return false }
        units[index].frost = 0
        units[index].freezeUntil = max(units[index].freezeUntil, time + freezeDuration)
        units[index].brittle = armoryLoadout?.weapons.contains(where: { $0.evolution == .zero }) == true
        return true
    }

    func applyCorrosion(_ amount: Double, to index: Int, fromReaction: Bool = false) {
        guard amount > 0, canReceiveCombatStatus(at: index) else { return }
        let unit = units[index]
        let fresh = unit.corrosionUntil <= time
        units[index].corrosion = max(fresh ? 0 : unit.corrosion, amount)
        units[index].corrosionUntil = max(unit.corrosionUntil, time + 2.5)
        guard fresh, !fromReaction else { return }
        if unit.burn?.until ?? 0 > time { triggerStatusReaction(.thermite, at: index) }
        else if isReactionCold(unit) { triggerStatusReaction(.brittle, at: index) }
        else if unit.shockUntil > time { triggerStatusReaction(.short, at: index) }
    }

    func applyStatusShock(_ duration: Double, to index: Int) {
        guard duration > 0, canReceiveCombatStatus(at: index) else { return }
        let unit = units[index]
        units[index].shockUntil = max(unit.shockUntil, time + duration)
        if !unit.isBossActor { units[index].stun = max(unit.stun, duration) }
        if unit.corrosionUntil > time { triggerStatusReaction(.short, at: index) }
        else if unit.chilledUntil > time || unit.freezeUntil > time { triggerStatusReaction(.superconductor, at: index) }
        else if unit.burn?.until ?? 0 > time { triggerStatusReaction(.plasma, at: index) }
    }

    private func isReactionCold(_ unit: Unit) -> Bool {
        unit.freezeUntil > time || unit.frost >= 50 || (unit.isBossActor && unit.chilledUntil > time)
    }

    @discardableResult
    private func triggerStatusReaction(_ kind: StatusReaction, at index: Int) -> Bool {
        guard canReceiveCombatStatus(at: index) else { return false }
        let unit = units[index]
        guard reactionCombat.readyAt[unit.id, default: 0] <= time else { return false }
        let cooldown: Double = unit.isBossActor || unit.fieldElite?.isLieutenant == true ? 2 : unit.fieldElite == nil ? 0.6 : 1
        reactionCombat.readyAt[unit.id] = time + cooldown
        reactionCombat.discovered.insert(kind)

        let origin = unit.position
        let area = armoryArea
        var points: [Vector2] = []
        let radius: Double
        var poolRadius: Double?
        switch kind {
        case .thermo:
            radius = 56 * area
            units[index].burn = nil
            units[index].freezeUntil = 0
            units[index].frost = 0
            units[index].brittle = false
            if units[index].slowUntil <= units[index].chilledUntil {
                units[index].slowUntil = min(units[index].slowUntil, time + 0.3)
            }
            units[index].chilledUntil = min(units[index].chilledUntil, time + 0.3)
            hitByReaction(.thermo, at: index, share: 0.30, flat: 40)
            for neighbor in reactionTargets(from: origin, within: radius, excluding: [unit.id]) {
                points.append(units[neighbor].position.vector)
                if let hit = hitByReaction(.thermo, at: neighbor, share: 0.10, flat: 14) {
                    shove(hit, direction: (units[hit].position - position).normalized(), force: 120)
                }
            }
        case .plasma:
            radius = 120
            if let burn = units[index].burn { units[index].burn?.until = min(burn.until, time + 0.5) }
            hitByReaction(.plasma, at: index, share: 0.06, flat: 16)
            for neighbor in reactionTargets(from: origin, within: radius, excluding: [unit.id]).prefix(4) {
                points.append(units[neighbor].position.vector)
                if let hit = hitByReaction(.plasma, at: neighbor, share: 0.05, flat: 14) {
                    applyBurn(5 * reactionBurnPower, to: hit, fromReaction: true)
                }
            }
        case .thermite:
            radius = 34 * area
            units[index].corrosionUntil = 0
            hitByReaction(.thermite, at: index, share: 0.12, flat: 26)
            if reactionCombat.pools.filter({ $0.expiresAt > time }).count < 12 {
                reactionCombat.pools.append(ThermitePool(center: origin, radius: radius, expiresAt: time + 2.4, nextTick: time))
                poolRadius = radius
            }
        case .superconductor:
            radius = 150
            var visited: Set<Int> = [unit.id]
            var current = origin
            if let hit = hitByReaction(.superconductor, at: index, share: 0.05, flat: 14) {
                applyStatusChill(0.4, frost: 40, freezeDuration: 1.2, to: hit, fromReaction: true)
            }
            for _ in 0..<5 {
                let nearby = reactionTargets(from: current, within: radius, excluding: visited)
                guard let next = nearby.min(by: { coldChainDistance($0, from: current) < coldChainDistance($1, from: current) }),
                      coldChainDistance(next, from: current) < radius * radius else { break }
                let unit = units[next]
                current = unit.position
                visited.insert(unit.id)
                points.append(current.vector)
                if let hit = hitByReaction(.superconductor, at: next, share: 0.05, flat: 16) {
                    applyStatusChill(0.4, frost: 40, freezeDuration: 1.2, to: hit, fromReaction: true)
                }
            }
        case .brittle:
            radius = 64 * area
            units[index].freezeUntil = 0
            units[index].frost = 0
            units[index].brittle = false
            units[index].corrosionUntil = 0
            hitByReaction(.brittle, at: index, share: 0.35, flat: 36)
            for neighbor in reactionTargets(from: origin, within: radius, excluding: [unit.id]) {
                points.append(units[neighbor].position.vector)
                if let hit = hitByReaction(.brittle, at: neighbor, share: 0.06, flat: 12) {
                    applyStatusChill(0.3, frost: 25, to: hit, fromReaction: true)
                }
            }
        case .short:
            radius = 70 * area
            units[index].corrosionUntil = 0
            hitByReaction(.short, at: index, share: 0.10, flat: 30)
            for neighbor in reactionTargets(from: origin, within: radius, excluding: [unit.id]) {
                points.append(units[neighbor].position.vector)
                hitByReaction(.short, at: neighbor, share: 0.04, flat: 30)
            }
        }

        let caption = reactionCombat.captionAt[kind, default: 0] <= time
        if caption { reactionCombat.captionAt[kind] = time + 0.33 }
        reactionCombat.pulses.append(StatusReactionPulse(id: issueID(), reaction: kind, origin: origin.vector,
                                                         targetPoints: points, radius: radius, impactTime: visualTime,
                                                         duration: poolRadius == nil ? 0.9 : 2.4, showsCaption: caption,
                                                         poolRadius: poolRadius, poolDuration: poolRadius.map { _ in 2.4 }))
        return true
    }

    func advanceStatusReactionPools() {
        reactionCombat.pulses.removeAll { visualTime >= $0.impactTime + $0.duration }
        if reactionCombat.readyAt.count > 180 { reactionCombat.readyAt = reactionCombat.readyAt.filter { $0.value > time } }
        reactionCombat.pools.removeAll { time >= $0.expiresAt }
        for index in reactionCombat.pools.indices where reactionCombat.pools[index].nextTick <= time + 1e-8 {
            let pool = reactionCombat.pools[index]
            reactionCombat.pools[index].nextTick += 0.3
            for target in reactionTargets(from: pool.center, within: pool.radius, excluding: []) {
                if let hit = applyWeaponDamage(5 * weaponPower, to: target, critical: false, source: .reaction(.thermite)) {
                    applyBurn(4 * reactionBurnPower, to: hit, fromReaction: true)
                    applyCorrosion(0.2, to: hit, fromReaction: true)
                }
            }
        }
    }

    @discardableResult
    private func hitByReaction(_ kind: StatusReaction, at index: Int, share: Double, flat: Double) -> Int? {
        let unit = units[index]
        let flatDamage = flat * weaponPower * (1 + time / 60 * 0.12)
        let damage = unit.isBossActor ? flatDamage * 1.5 : max(flatDamage, unit.maxHealth * share * (unit.fieldElite == nil ? 1 : 0.25))
        return applyWeaponDamage(damage, to: index, critical: false, source: .reaction(kind))
    }

    private var reactionBurnPower: Double { 1 + chassisAttributes[.burn] + prototypeInnateAttributes[.burn] }

    private func coldChainDistance(_ index: Int, from point: BattlePoint) -> Double {
        let unit = units[index]
        let offset = unit.position - point
        return offset.dot(offset) * (unit.chilledUntil > time ? 0.5 : 1)
    }

    private func reactionTargets(from origin: BattlePoint, within radius: Double, excluding: Set<Int>) -> [Int] {
        units.indices.filter { index in
            let unit = units[index]
            return unit.health > 0 && unit.phaseUntil <= time && !unit.isFieldCache && !excluding.contains(unit.id)
                && (unit.position - origin).length <= radius + unit.radius
        }.sorted { left, right in
            let a = units[left], b = units[right]
            // v34 visits 64-point grid cells row-first in y-down space, then visits large units.
            if (a.radius > 22) != (b.radius > 22) { return a.radius <= 22 }
            if a.radius > 22 { return left < right }
            let rowA = floor(-a.position.y / 64), rowB = floor(-b.position.y / 64)
            if rowA != rowB { return rowA < rowB }
            let colA = floor(a.position.x / 64), colB = floor(b.position.x / 64)
            return colA == colB ? left < right : colA < colB
        }
    }
}
