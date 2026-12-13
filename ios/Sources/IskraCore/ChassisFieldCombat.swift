import Foundation

extension Battle {
    func addChassisField(_ field: ChassisCombatField) {
        chassisCombat.fields.append(field)
        let radius = field.behavior == .mine ? field.trigger : field.radius
        let kind: WeaponEffectKind = field.behavior == .grenade ? .warning : field.behavior == .wave ? .blast : .zone
        emitChassis(field.mechanic, kind, from: field.center, radius: radius, duration: field.duration, id: field.id)
    }

    func chassisBlast(_ mechanic: ChassisMechanic, at point: BattlePoint, radius: Double, damage: Double,
                      knockback: Double = 0, stun: Double = 0, groundOnly: Bool = false) {
        guard radius > 0 else { return }
        emitChassis(mechanic, .blast, from: point, radius: radius, duration: 0.32)
        for target in targets(from: point, within: radius, groundOnly: groundOnly) {
            let enhancement = mechanic == .grenade && chassisCombat.exposure[units[target].id, default: 0] > time ? 1.3 : 1
            let hit: Int
            if damage > 0 {
                guard let recipient = applyWeaponDamage(damage * enhancement, to: target, critical: false, source: .chassis(mechanic)) else { continue }
                hit = recipient
            } else {
                hit = target
            }
            shove(hit, direction: (units[hit].position - point).normalized(or: facing), force: knockback, stun: stun)
        }
    }

    func advanceChassisFields(_ dt: Double) {
        let active = chassisCombat.fields
        chassisCombat.fields.removeAll(keepingCapacity: true)
        var relaySources = [ChassisCombatField]()
        for var field in active {
            field.age += dt
            if field.behavior == .grenade && field.age >= field.duration {
                chassisBlast(field.mechanic, at: field.center, radius: field.radius, damage: field.damage, groundOnly: true)
                continue
            }
            if field.behavior == .mine && field.age >= field.delay,
               field.trigger == 0 || !chassisGround(from: field.center, radius: field.trigger, ordinaryOnly: false).isEmpty {
                chassisCombat.effects.removeAll { $0.id == field.id }
                chassisBlast(field.mechanic, at: field.center, radius: field.radius, damage: field.damage, groundOnly: true)
                if field.relay > 0 { relaySources.append(field) }
                continue
            }
            if field.behavior == .wave {
                let progress = min(1, field.age / field.duration)
                let outer = field.radius * progress
                let inner = max(0, outer - 14)
                for target in targets(from: field.center, within: outer, groundOnly: true) {
                    let unit = units[target]
                    if field.behavior == .web && unit.boss != nil { continue }
                    let difference = unit.position - field.center
                    guard difference.length + unit.radius >= inner, field.struck.insert(unit.id).inserted else { continue }
                    if let hit = applyWeaponDamage(field.damage, to: target, critical: false, source: .chassis(field.mechanic)) {
                        shove(hit, direction: difference.normalized(or: facing), force: field.knockback, stun: field.stun)
                    }
                }
            } else if field.age >= field.nextTick && field.age < field.duration &&
                (field.behavior == .web || field.behavior == .slow || field.behavior == .cryo) {
                field.nextTick += field.tick
                for target in chassisGround(from: field.center, radius: field.radius, ordinaryOnly: false) {
                    let unit = units[target]
                    let slow = field.slow * (unit.isBossActor ? 0.5 : 1)
                    let duration = field.tick + 0.06
                    if field.behavior == .cryo {
                        if unit.freezeUntil > time { field.struck.insert(unit.id) }
                        if applyStatusChill(slow, frost: field.frost, freezeDuration: field.freeze, to: target,
                                            movementDuration: duration, permitsFrost: !field.struck.contains(unit.id)) {
                            field.struck.insert(unit.id)
                            emitChassis(.cryoField, .impact, from: unit.position, radius: 11, duration: 0.22)
                        }
                    } else {
                        applySlow(slow, until: time + duration, to: target)
                    }
                    if field.armedForCritical && !unit.isBossActor && field.age >= field.delay {
                        chassisCombat.fieldMarks[unit.id] = time + max(field.tick + 0.05, field.afterimage)
                    }
                }
            }
            if field.age < field.duration {
                chassisCombat.fields.append(field)
            } else if field.echo, !field.struck.isEmpty {
                addChassisField(ChassisCombatField(id: issueID(), mechanic: .cryoField, behavior: .cryo,
                                                   center: field.center, radius: field.radius * 0.72, duration: 0.85,
                                                   slow: field.slow * 0.7, frost: field.frost, freeze: field.freeze, tick: field.tick))
            }
        }
        for field in relaySources {
            let mines = chassisCombat.fields.indices.filter {
                let mine = chassisCombat.fields[$0]
                return mine.behavior == .mine && mine.trigger > 0 && mine.age >= mine.delay
                    && (mine.center - field.center).length <= field.relay
            }
            if let next = mines.min(by: {
                (chassisCombat.fields[$0].center - field.center).length
                    < (chassisCombat.fields[$1].center - field.center).length
            }) {
                chassisCombat.fields[next].trigger = 0
                chassisCombat.fields[next].delay = chassisCombat.fields[next].age + field.relayDelay
                chassisCombat.fields[next].relay = 0
            }
        }
        if chassisCombat.fieldMarks.count > 16 {
            chassisCombat.fieldMarks = chassisCombat.fieldMarks.filter { $0.value > time }
        }
    }

    func updateChassisGroundParts(_ build: ChassisBuild, walked: Double, dashing: Bool) {
        if let layer = build.parameters(for: .mineLayer) {
            chassisCombat.traveledForMines += walked
            if chassisCombat.traveledForMines >= layer.number("distance") {
                chassisCombat.traveledForMines -= layer.number("distance")
                let active = chassisCombat.fields.filter { $0.mechanic == .mineLayer }
                if active.count >= Int(layer.number("cap")), let first = active.first {
                    chassisCombat.fields.removeAll { $0.id == first.id }
                    chassisCombat.effects.removeAll { $0.id == first.id }
                }
                let drop = position - facing * 20
                addChassisField(ChassisCombatField(id: issueID(), mechanic: .mineLayer, behavior: .mine, center: drop,
                                                   radius: layer.number("radius") * chassisArea, duration: layer.number("life"),
                                                   damage: layer.number("damage") * chassisPower, delay: layer.number("arm"),
                                                   trigger: layer.number("trigger"), relay: layer.number("relay"), relayDelay: layer.number("relayDelay")))
                emitChassis(.mineLayer, .shot, from: position, to: drop, radius: 4, duration: 0.17, emitter: "mineLayerPort")
            }
        }
        guard !dashing else { return }
        if let radiator = build.parameters(for: .radiator) {
            chassisCombat.traveledForHeat = min(radiator.number("distance"), chassisCombat.traveledForHeat + walked)
            if chassisCombat.traveledForHeat >= radiator.number("distance") && chassisCombat.stationary >= radiator.number("settle") {
                let direction = facing * -1
                let source = position + direction * 10
                let radius = radiator.number("radius") * chassisArea
                let candidates = chassisGround(from: source, radius: radius, ordinaryOnly: false).filter {
                    (units[$0].position - source).normalized(or: direction).dot(direction) >= cos(radiator.number("halfAngle"))
                }.prefix(Int(radiator.number("targets")))
                if !candidates.isEmpty {
                    chassisCombat.traveledForHeat = 0
                    emitChassis(.radiator, .beam, from: source, to: source + direction * radius, radius: radius * 0.32,
                                duration: 0.42, emitter: "radiatorVent")
                    for target in candidates {
                        guard let hit = applyWeaponDamage(radiator.number("damage") * chassisPower, to: target,
                                                          critical: false, source: .chassis(.radiator)) else { continue }
                        shove(hit, direction: direction, force: radiator.number("push"))
                        applyBurn(radiator.number("burn") * (1 + chassisAttributes[.burn]), to: hit)
                    }
                }
            }
        }
        if let slow = build.parameters(for: .slowField), chassisReady(.slowField),
           !chassisGround(from: position, radius: slow.number("radius"), ordinaryOnly: false).isEmpty {
            addChassisField(ChassisCombatField(id: issueID(), mechanic: .slowField, behavior: .slow, center: position,
                                               radius: slow.number("radius"), duration: slow.number("life"),
                                               slow: slow.number("slow"), delay: slow.number("armTime", default: 0.22),
                                               armedForCritical: slow.number("crit") > 0 || slow.number("afterimageDuration") > 0,
                                               afterimage: slow.number("afterimageDuration")))
            emitChassis(.slowField, .beam, from: position - facing * 14, to: position,
                        radius: 1.7, duration: 0.19, emitter: "slowFieldEmitter")
            awaitChassis(.slowField, after: slow.number("cooldown"))
        }
        if let cryo = build.parameters(for: .cryoField), chassisReady(.cryoField),
           !chassisGround(from: position, radius: cryo.number("radius"), ordinaryOnly: false).isEmpty {
            addChassisField(ChassisCombatField(id: issueID(), mechanic: .cryoField, behavior: .cryo, center: position,
                                               radius: cryo.number("radius"), duration: cryo.number("life"), slow: cryo.number("slow"),
                                               frost: cryo.number("frost"), freeze: cryo.number("freeze"), tick: cryo.number("tick"),
                                               echo: cryo.flag("echo")))
            emitChassis(.cryoField, .beam, from: position - facing * 15, to: position,
                        radius: 2, duration: 0.19, emitter: "cryoFieldEmitter")
            awaitChassis(.cryoField, after: cryo.number("cooldown"))
        }
        if let grenade = build.parameters(for: .grenade), armoryLoadout?[.grenadeLauncher] == nil {
            updateLegacyGrenade(grenade)
        }
    }

    private func updateLegacyGrenade(_ grenade: WeaponStats) {
        let follow = chassisCombat.grenadeFollow
        if let follow, time < follow.time { return }
        guard follow != nil || chassisReady(.grenade) else { return }
        let radius = grenade.number("radius")
        let candidates = chassisGround(from: position, radius: grenade.number("range"), ordinaryOnly: false)
        let adjacent = follow.map { point in
            candidates.filter { (units[$0].position - point.target).length >= radius * 0.8 }
        } ?? candidates
        let best = adjacent.prefix(10).max { left, right in
            let a = units[left].position, b = units[right].position
            return chassisGround(from: a, radius: radius, ordinaryOnly: false).count
                < chassisGround(from: b, radius: radius, ordinaryOnly: false).count
        }
        let endpoint: BattlePoint
        if let best {
            endpoint = units[best].position + BattlePoint(angle: units[best].heading)
                * min(63, units[best].speed * grenade.number("flight") * 0.7)
        } else if let follow {
            endpoint = follow.target + facing.perpendicular * (radius * 0.82)
        } else { return }
        let size = radius * (follow == nil ? 1 : 0.70)
        let damage = grenade.number("damage") * chassisPower * (follow == nil ? 1 : 0.6)
        let delay = grenade.number("flight")
        let source = position + facing * 13 + facing.perpendicular * (follow == nil ? -14 : 14)
        emitChassis(.grenade, .arc, from: source, to: endpoint, radius: 5, duration: delay,
                    emitter: follow == nil ? "grenadePortL" : "grenadePortR")
        addChassisField(ChassisCombatField(id: issueID(), mechanic: .grenade, behavior: .grenade, center: endpoint,
                                           radius: size, duration: delay, damage: damage))
        if follow != nil {
            chassisCombat.grenadeFollow = nil
        } else {
            awaitChassis(.grenade, after: max(3.2, grenade.number("cooldown") * outputCooldown))
            if grenade.flag("follow") {
                chassisCombat.grenadeFollow = (time + grenade.number("followDelay"), endpoint)
            }
        }
    }

    func updateChassisOrbitals(_ build: ChassisBuild) {
        if let pulse = build.parameters(for: .pulseBank), chassisReady(.pulseBank) {
            let count = Int(pulse.number("count"))
            let candidates = targets(from: position, within: 500)
            for index in 0 ..< count {
                let right = index.isMultiple(of: 2)
                let side = right ? 1.0 : -1.0
                let row = index / 2
                let source = position - facing * (9 + Double(row) * 4) + facing.perpendicular * (side * 12)
                let direction = BattlePoint(angle: facing.direction + side * (0.50 + Double(row) * 0.35))
                let emitter = "cell\(right ? "R" : "L")\(row)"
                let flight = ChassisFlight(mechanic: .pulseBank, emitter: emitter, launch: source, knockback: 20,
                                           targetID: candidates.isEmpty ? nil : units[candidates[index % candidates.count]].id,
                                           homing: pulse.number("homing"))
                addShot(side: .player, from: source, direction: direction, speed: pulse.number("speed") * (1 + chassisAttributes[.projSpd]),
                        damage: pulse.number("damage") * chassisPower, life: pulse.number("life"),
                        radius: pulse.number("projectileRadius"), pierce: Int(pulse.number("pierce")), chassis: flight)
                emitChassis(.pulseBank, .shot, from: source, to: source + direction * 20, radius: 4, duration: 0.18, emitter: emitter)
            }
            awaitChassis(.pulseBank, after: pulse.number("cooldown") * outputCooldown / (overdriveRemaining > 0 ? 2 : 1))
        }
        if let halo = build.parameters(for: .passiveHalo), chassisReady(.passiveHalo) {
            let radius = halo.number("radius") * chassisArea
            let enemies = targets(from: position, within: radius)
            if !enemies.isEmpty {
                emitChassis(.passiveHalo, .zone, from: position, radius: radius, duration: 0.30)
                for enemy in enemies {
                    if let hit = applyWeaponDamage(halo.number("damage") * chassisPower, to: enemy,
                                                   critical: false, source: .chassis(.passiveHalo)) {
                        applyBurn(halo.number("burn") * (1 + chassisAttributes[.burn]), to: hit)
                    }
                }
            }
            awaitChassis(.passiveHalo, after: halo.number("cooldown"))
        }
    }
}
