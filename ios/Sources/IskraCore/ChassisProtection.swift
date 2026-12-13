import Foundation

extension Battle {
    func interceptChassisDamage() -> Bool {
        guard let build = chassisBuild else { return false }
        if let phoenix = build.parameters(for: .phoenix), chassisReady(.phoenix) {
            awaitChassis(.phoenix, after: phoenix.number("cooldown"))
            immunity = max(immunity, phoenix.number("shieldInvulnerability"))
            emitChassis(.phoenix, .shield, from: position, radius: 60, duration: 0.4)
            if phoenix.number("damage") > 0 {
                chassisBlast(.phoenix, at: position, radius: phoenix.number("radius") * chassisArea,
                             damage: phoenix.number("damage") * chassisPower, knockback: phoenix.number("knockback"))
            }
            return true
        }
        if let bastion = build.parameters(for: .bastion), bastion.number("absorbChance") > 0,
           random.next() < bastion.number("absorbChance") {
            immunity = max(immunity, 0.3)
            emitChassis(.bastion, .shield, from: position, radius: 40, duration: 0.25)
            return true
        }
        return false
    }

    func reactChassisDamage(attacker: Int? = nil) {
        guard let build = chassisBuild else { return }
        if let bastion = build.parameters(for: .bastion) {
            if let attacker, units.indices.contains(attacker), units[attacker].health > 0 {
                applyWeaponDamage(bastion.number("thorns") * chassisPower, to: attacker, critical: false, source: .chassis(.bastion))
                shove(attacker, direction: (units[attacker].position - position).normalized(or: facing),
                      force: bastion.number("knockback"))
            }
            if bastion.number("damage") > 0, chassisReady(.bastion) {
                chassisBlast(.bastion, at: position, radius: bastion.number("radius") * chassisArea,
                             damage: bastion.number("damage") * chassisPower, knockback: bastion.number("pulseKnockback"))
                awaitChassis(.bastion, after: bastion.number("cooldown"))
            }
        }
        if health > 0, chassisBraceProgress >= 1, let brace = build.parameters(for: .stabilizer),
           brace.number("radius") > 0, chassisReady(.stabilizer) {
            chassisBlast(.stabilizer, at: position, radius: brace.number("radius"), damage: 0,
                         knockback: brace.number("knockback"), groundOnly: true)
            awaitChassis(.stabilizer, after: brace.number("releaseCooldown"))
        }
    }

    func reviveThroughChassis() -> Bool {
        guard let phoenix = chassisBuild?.parameters(for: .phoenix), phoenix.number("reviveHealth") > 0,
              !chassisCombat.phoenixUsed else { return false }
        chassisCombat.phoenixUsed = true
        health = maxHealth * phoenix.number("reviveHealth")
        immunity = max(immunity, phoenix.number("reviveInvulnerability"))
        emitChassis(.phoenix, .blast, from: position, radius: 380, duration: 0.8)
        for target in targets(from: position, within: 300) where units[target].serpentJoint == nil {
            applyWeaponDamage(units[target].isBossActor ? 300 : 9_999, to: target, critical: false)
        }
        return true
    }

    var chassisBonusRadarReward: Int { Int(chassisBuild?.parameters(for: .radarPulse)?.number("extraRewards") ?? 0) }

    func updateChassisDefenseUtilities(_ build: ChassisBuild) {
        if let radar = build.parameters(for: .radarPulse), chassisReady(.radarPulse) {
            if chassisCombat.ready[.radarPulse] != nil {
                for index in loot.indices where loot[index].kind == .experience { loot[index].pulled = true }
                emitChassis(.radarPulse, .blast, from: position, radius: 600, duration: 0.9)
            }
            awaitChassis(.radarPulse, after: radar.number("cooldown"))
        }
        updateChassisCascade(build)
        if chassisCombat.tacticalMarks.count > 16 {
            chassisCombat.tacticalMarks = chassisCombat.tacticalMarks.filter { $0.value > time }
        }
        if chassisCombat.exposure.count > 16 {
            chassisCombat.exposure = chassisCombat.exposure.filter { $0.value > time }
        }
        if chassisCombat.interruption.count > 16 {
            chassisCombat.interruption = chassisCombat.interruption.filter { $0.value > time }
        }
    }

    func chassisMarkedDamageMultiplier(at index: Int) -> Double {
        let id = units[index].id
        if chassisCombat.tacticalMarks[id, default: 0] > time || armory.designations[id, default: 0] > time { return 1.15 }
        return 1
    }

    func chassisExtraCriticalChance(at index: Int) -> Double {
        guard chassisCombat.fieldMarks[units[index].id, default: 0] > time else { return 0 }
        return chassisBuild?.parameters(for: .slowField)?.number("crit", default: 0.10) ?? 0
    }

    func reactToChassisCritical(at index: Int, damage: Double) {
        guard let tactical = chassisBuild?.parameters(for: .tacticalAI) else { return }
        let defender = units[index]
        chassisCombat.tacticalMarks[defender.id] = time + tactical.number("mark")
        emitChassis(.tacticalAI, .impact, from: defender.position, radius: defender.radius + 3, duration: 0.18)
        if tactical.number("chainChance") > 0, random.next() < tactical.number("chainChance"),
           let next = targets(from: defender.position, within: 110, excluding: [defender.id]).first {
            emitChassis(.tacticalAI, .arc, from: defender.position, to: units[next].position, radius: 2, duration: 0.23)
            applyWeaponDamage(damage * 0.42, to: next, critical: false, source: .chassis(.tacticalAI))
        }
    }

    func reactToChassisDeath(_ unit: Unit) {
        guard let stage = chassisBuild?.parameters(for: .cascade) else { return }
        for index in chassisCombat.cascades.indices where chassisCombat.cascades[index].markedID == unit.id {
            if chassisCombat.cascades[index].expiresAt <= time { continue }
            chassisCombat.cascades[index].source = unit.position
            chassisCombat.cascades[index].readyAt = time + stage.number("delay")
        }
    }

    private func updateChassisCascade(_ build: ChassisBuild) {
        guard let stage = build.parameters(for: .cascade) else { return }
        chassisCombat.cascades.removeAll { $0.expiresAt <= time }
        let count = chassisCombat.cascades.count
        var remove = Set<Int>()
        for index in 0 ..< count {
            var chain = chassisCombat.cascades[index]
            guard let source = chain.source, chain.readyAt <= time else { continue }
            let limit = Int(stage.number("maxTargets"))
            if chain.depth >= Int(stage.number("depth")) {
                let radius = stage.number("blast")
                if radius > 0 {
                    emitChassis(.cascade, .blast, from: source, radius: radius, duration: 0.32)
                    for target in chassisGround(from: source, radius: radius).filter({ !chassisCombat.cascadeSeen.contains(units[$0].id) })
                        .prefix(max(0, limit - chassisCombat.cascadeSeen.count)) {
                        chassisCombat.cascadeSeen.insert(units[target].id)
                        applyWeaponDamage(stage.number("blastDamage") * chassisPower, to: target, critical: false)
                    }
                }
                remove.insert(index)
                continue
            }
            guard chassisCombat.cascadeSeen.count < limit, let target = chassisGround(from: source, radius: stage.number("jump"))
                .first(where: { !chassisCombat.cascadeSeen.contains(units[$0].id) }) else {
                remove.insert(index)
                continue
            }
            chain.depth += 1
            chain.markedID = units[target].id
            chassisCombat.cascadeSeen.insert(chain.markedID)
            chain.source = nil
            let damage = stage.number("damage") * pow(stage.number("falloff"), Double(chain.depth)) * chassisPower
            emitChassis(.cascade, .arc, from: source, to: units[target].position, radius: 2.4, duration: 0.24)
            applyWeaponDamage(damage, to: target, critical: false)
            chassisCombat.cascades[index] = chain
        }
        for index in remove.sorted(by: >) { chassisCombat.cascades.remove(at: index) }
        guard chassisCombat.cascades.isEmpty, chassisReady(.cascade) else { return }
        let targets = chassisGround(from: position, radius: stage.number("range")).prefix(Int(stage.number("marks")))
        let marked = Set(targets.map { units[$0].id })
        chassisCombat.cascadeSeen = marked
        for target in targets {
            chassisCombat.cascades.append(ChassisCascade(markedID: units[target].id, depth: 0,
                                                        expiresAt: time + stage.number("life"), readyAt: 0))
            emitChassis(.cascade, .zone, from: units[target].position, radius: units[target].radius + 5, duration: 0.40)
        }
        if !marked.isEmpty {
            emitChassis(.cascade, .shot, from: position + facing * 10, to: position + facing * 26,
                        radius: 5, duration: 0.16, emitter: "cascadeEmitter")
            awaitChassis(.cascade, after: stage.number("cooldown"))
        }
    }

    func advanceChassisFlight(_ shot: inout Shot, dt: Double) {
        guard let flight = shot.chassis, flight.homing > 0 else { return }
        let target = units.first { $0.id == flight.targetID && $0.health > 0 }?.position
            ?? targets(from: shot.position, within: 420).first.map { units[$0].position }
        guard let target else { return }
        let direction = (target - shot.position).direction
        let gap = direction - shot.velocity.direction
        let turn = atan2(sin(gap), cos(gap))
        let maxTurn = flight.homing * dt
        shot.velocity = BattlePoint(angle: shot.velocity.direction + max(-maxTurn, min(maxTurn, turn))) * shot.velocity.length
    }

    func resolveChassisImpact(_ shot: Shot, at point: BattlePoint, target: Int) -> Bool {
        guard let flight = shot.chassis else { return false }
        applyWeaponDamage(shot.damage, to: target)
        shove(target, direction: shot.velocity.normalized(or: facing), force: flight.knockback)
        emitChassis(flight.mechanic, .impact, from: point, radius: max(4, shot.radius), duration: 0.16)
        return true
    }
}
