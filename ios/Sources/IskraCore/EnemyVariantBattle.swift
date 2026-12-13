import Foundation

extension Battle {
    func advanceEnemyVariant(at index: Int, dt: Double, viewport: PrototypeOverdriveViewport?) {
        guard var variant = units[index].variant else { return }
        let origin = units[index].position
        let offset = position - origin
        let distance = offset.length
        let visible = viewport.map {
            abs(origin.x - $0.center.x) < $0.halfExtent.x + 20
                && abs(origin.y - $0.center.y) < $0.halfExtent.y + 20
        } ?? true
        let action = variant.action(dt: dt, distance: distance, visible: visible, random: { self.random.next() })
        units[index].variant = variant
        switch action {
        case .frostShot:
            let muzzle = needleMuzzle(units[index])
            let aim = (position - muzzle).normalized(or: BattlePoint(x: 1, y: 0))
            if addShot(side: .hostile, from: muzzle, direction: aim, speed: 190, damage: units[index].damage * 0.6,
                       life: 2.4, radius: 6, guardable: true, variantFrost: true) {
                emitVariantCue(.variantIce, shape: .circle(center: muzzle.vector, radius: 9), duration: 0.18)
            }
        case .blink(let jump):
            let radius = units[index].radius
            let landing = resolveWorldPosition(origin + offset.normalized() * jump, radius: radius * 0.85, arenaRadius: radius)
            units[index].position = landing
            emitVariantCue(.variantBlink, shape: .circle(center: origin.vector, radius: 16), duration: 0.25)
            emitVariantCue(.variantBlink, shape: .circle(center: landing.vector, radius: 16), duration: 0.25)
            emitVariantCue(.variantBlink, shape: .lane(start: origin.vector, end: landing.vector, width: 0.8), duration: 0.14)
        case nil: break
        }
    }

    func absorbEnemyVariantShield(at index: Int, amount: Double) -> Double {
        guard let absorption = units[index].variant?.absorb(amount, at: time) else { return amount }
        if absorption.broke {
            let target = units[index]
            emitVariantCue(.variantShield, shape: .circle(center: target.position.vector, radius: target.radius * 2.6), duration: 0.30)
        }
        return absorption.damage
    }

    func resolveEnemyVariantDeath(_ unit: Unit) {
        guard let variant = unit.variant?.kind, variant == .acid || variant == .volatile,
              let field = EnemyVariantField(id: issueID(), kind: variant, center: unit.position, radius: unit.radius,
                                            damage: unit.damage, time: time) else { return }
        enemyVariantFields.append(field)
    }

    func damageShieldVariantFromHazard(at index: Int, amount: Double) -> Bool {
        guard units[index].variant?.kind == .shield else { return false }
        damageUnit(at: index, amount: amount, relayAmplified: false, recordsAlert: false, countsBenchmarkDamage: false)
        return true
    }

    var enemyVariantTelegraphs: [TelegraphState] {
        enemyVariantFields.map { field in
            let isPool = field.kind == .acid
            let progress: Double
            if isPool { progress = min(1, max(0, (field.ends - time) / 0.55)) }
            else if field.detonated { progress = min(1, max(0, (time - field.started - 0.55) / 0.30)) }
            else { progress = min(1, max(0, (time - field.started) / 0.55)) }
            return TelegraphState(id: field.id, shape: .circle(center: field.center.vector, radius: field.radius + Self.playerRadius * 0.5),
                                  progress: progress, isActive: isPool || field.detonated,
                                  kind: isPool ? .variantAcid : .variantVolatile)
        }
    }

    func advanceEnemyVariantFields(hurtPlayer: (Double) -> Bool) {
        for index in enemyVariantFields.indices where enemyVariantFields[index].pulse(at: time) {
            let field = enemyVariantFields[index]
            if (field.center - position).length < field.radius + Self.playerRadius * 0.5,
               field.kind != .acid || chassisBuild?.hovers != true {
                _ = hurtPlayer(field.damage)
            }
            if field.kind == .volatile {
                for target in units.indices where units[target].health > 0 && !units[target].isBossPart && units[target].kind != .coreNode {
                    let ally = units[target]
                    guard (ally.position - field.center).length <= field.radius + ally.radius else { continue }
                    damageUnit(at: target, amount: ally.maxHealth * 0.45 + 8, relayAmplified: false, recordsAlert: false,
                               countsBenchmarkDamage: false)
                    if units[target].health < ally.health { displaceVariantTarget(ally, at: target) }
                }
            }
        }
        enemyVariantFields.removeAll { time >= $0.ends }
    }

    func emitVariantFrostImpact() {
        emitVariantCue(.variantIce, shape: .circle(center: position.vector, radius: 22), duration: 0.30)
    }

    private func displaceVariantTarget(_ unit: Unit, at index: Int) {
        let chassisResistance: Double = switch unit.kind {
        case .brute: 0.6
        case .charger: 0.4
        case .saucer: 0.72
        case .egg, .nest: 1
        default: 0
        }
        let resistance = min(1, chassisResistance + (unit.fieldElite == nil ? 0 : 0.5))
        shove(index, direction: (unit.position - position).normalized(), force: 140 * (1 - resistance))
    }

    private func emitVariantCue(_ kind: BattleTelegraphKind, shape: TelegraphShape, duration: Double) {
        enemyCombatCues.append(EnemyCombatCue(id: issueID(), kind: kind, shape: shape, started: time, duration: duration))
    }
}
