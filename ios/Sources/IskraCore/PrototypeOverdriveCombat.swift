import Foundation

public enum PrototypeOverdriveVisualKind: String, Equatable, Sendable {
    case lightning, wave, fire, timeDial, impact
}

public struct PrototypeOverdriveVisual: Identifiable, Equatable, Sendable {
    public let id: Int
    public let overdrive: PrototypeOverdriveID
    public let kind: PrototypeOverdriveVisualKind
    public let position: Vector2
    public let target: Vector2
    public let radius: Double
    public let time: Double
    public let duration: Double
    public let colorHex: String
    public let secondaryColorHex: String?
}

public struct PrototypeOverdriveViewport: Equatable, Sendable {
    public let center: Vector2
    public let halfExtent: Vector2

    public init(center: Vector2, halfExtent: Vector2) {
        self.center = center
        self.halfExtent = halfExtent
    }

    fileprivate func contains(_ point: BattlePoint, inset: Double) -> Bool {
        let local = point - BattlePoint(x: center.x, y: center.y)
        return abs(local.x) < halfExtent.x - inset && abs(local.y) < halfExtent.y - inset
    }
}

struct PrototypeOverdriveCombat {
    var viewport: PrototypeOverdriveViewport?
    fileprivate var effect: PrototypeOverdriveEffect?
    fileprivate var nextPulseAt = 0.0
    fileprivate var effects = [PrototypeOverdriveVisual]()
    fileprivate var quakes = [PrototypeQuakeWave]()
    fileprivate var fire = [PrototypeFirePatch]()
    fileprivate var dial: PrototypeOverdriveVisual?

    func visuals(at time: Double) -> [PrototypeOverdriveVisual] {
        let visuals = effects.filter { time >= $0.time && time - $0.time < $0.duration }
        guard let dial, time >= dial.time, time - dial.time < dial.duration else { return visuals }
        return visuals + [dial]
    }

    fileprivate mutating func emit(_ effect: PrototypeOverdriveVisual) {
        if effects.count >= 128 { effects.removeFirst() }
        effects.append(effect)
    }
}

private struct PrototypeQuakeWave {
    let center: BattlePoint
    let ageAt: Double
    let radius: Double
    let duration: Double
    let damage: Double
    let knockback: Double
    let stunDuration: Double
    var struck = Set<Int>()
}

private struct PrototypeFirePatch {
    let center: BattlePoint
    let expiresAt: Double
    let radius: Double
    let damage: Double
    let burn: Double
    let interval: Double
    var nextDamageAt: Double
}

extension Battle {
    var prototypeSwarm: PrototypeOverdriveEffect.Swarm? {
        guard case .swarm(let swarm) = robot.prototype.overdrive.effect else { return nil }
        return swarm
    }

    var prototypeEnemyMovementMultiplier: Double {
        guard overdriveRemaining > 0, case .avatar(let avatar) = robot.prototype.overdrive.effect else { return 1 }
        return avatar.enemyMovementMultiplier
    }

    var prototypeGrenadeLeadMultiplier: Double {
        guard overdriveRemaining > 0, case .avatar(let avatar) = robot.prototype.overdrive.effect else { return 1 }
        return avatar.grenadeLeadMultiplier
    }

    var prototypeWalkingMultiplier: Double {
        overdriveRemaining > 0 ? PrototypeOverdrive.moveSpeedMultiplier : 1
    }

    func beginPrototypeOverdrive(_ state: inout PrototypeOverdriveCombat, effect suppliedEffect: PrototypeOverdriveEffect? = nil) {
        let effect = suppliedEffect ?? robot.prototype.overdrive.effect
        state.effect = effect
        state.nextPulseAt = time
        if case .avatar(let avatar) = effect {
            state.dial = prototypeVisual(.avatar, .timeDial, from: position, radius: avatar.ringRadius,
                                         duration: overdriveRemaining + 0.32,
                                         colorHex: avatar.ringColorHex, secondaryColorHex: avatar.dialColorHex)
        } else {
            state.dial = nil
        }
    }

    func advancePrototypeOverdrive(_ dt: Double, state: inout PrototypeOverdriveCombat) {
        state.effects.removeAll { visualTime - $0.time >= $0.duration }
        if overdriveRemaining > 0 {
            switch state.effect {
            case .storm(let storm):
                if time + 1e-8 >= state.nextPulseAt {
                    state.nextPulseAt += storm.interval
                    strikePrototypeStorm(storm, state: &state)
                }
            case .quake(let quake):
                if time + 1e-8 >= state.nextPulseAt {
                    state.nextPulseAt += quake.interval
                    startPrototypeQuake(quake, dt: dt, state: &state)
                }
            case .firestorm(let firestorm):
                if time + 1e-8 >= state.nextPulseAt {
                    state.nextPulseAt += firestorm.interval
                    startPrototypeFirestorm(firestorm, state: &state)
                }
            case .avatar:
                if let dial = state.dial {
                    state.dial = PrototypeOverdriveVisual(id: dial.id, overdrive: dial.overdrive, kind: dial.kind,
                                                           position: position.vector, target: position.vector, radius: dial.radius,
                                                           time: dial.time, duration: dial.duration, colorHex: dial.colorHex,
                                                           secondaryColorHex: dial.secondaryColorHex)
                }
            case .boost, .swarm, nil:
                break
            }
        } else {
            state.effect = nil
            state.dial = nil
        }
        advancePrototypeQuakes(state: &state)
        advancePrototypeFire(state: &state)
    }

    private func prototypeVisual(_ style: PrototypeOverdriveID, _ kind: PrototypeOverdriveVisualKind,
                                 from point: BattlePoint, to end: BattlePoint? = nil, radius: Double, duration: Double,
                                 delay: Double = 0, colorHex: String, secondaryColorHex: String? = nil) -> PrototypeOverdriveVisual {
        PrototypeOverdriveVisual(id: issueID(), overdrive: style, kind: kind, position: point.vector,
                                 target: (end ?? point).vector, radius: radius, time: visualTime + delay,
                                 duration: duration, colorHex: colorHex, secondaryColorHex: secondaryColorHex)
    }

    private func strikePrototypeStorm(_ storm: PrototypeOverdriveEffect.Storm, state: inout PrototypeOverdriveCombat) {
        let view = state.viewport ?? PrototypeOverdriveViewport(center: position.vector, halfExtent: .init(x: 440, y: 380))
        let visible = units.indices.filter {
            let enemy = units[$0]
            return enemy.health > 0 && !enemy.isFieldCache && enemy.phaseUntil <= time
                && view.contains(enemy.position, inset: storm.targetScreenInset)
        }
        guard !visible.isEmpty else { return }
        let first = visible[Int(random.next() * Double(visible.count))]
        let center = units[first].position
        let spread = sin(time * 61.31 + Double(units[first].id) * 0.73) * storm.strikeHorizontalSpread
        var source = center + BattlePoint(x: spread, y: storm.strikeHeight)
        var seen = Set<Int>()
        var candidate: Int? = first
        for hop in 0...storm.jumps {
            guard let target = candidate else { break }
            let point = units[target].position
            let timeOffset = Double(hop) * storm.visibleChainDelay
            state.emit(prototypeVisual(.storm, .lightning, from: source, to: point, radius: hop == 0 ? 1.6 : 1.3,
                                       duration: hop == 0 ? 0.20 : 0.17, delay: timeOffset, colorHex: storm.colorHex))
            state.emit(prototypeVisual(.storm, .impact, from: point, radius: 9, duration: 0.16,
                                       delay: timeOffset, colorHex: storm.colorHex))
            seen.insert(units[target].id)
            let hit = applyWeaponDamage(storm.damage * weaponPower, to: target)
            let stun = random.next() < storm.stunChance ? storm.stunDuration : 0
            if let hit { shove(hit, direction: (point - position).normalized(or: facing), force: storm.knockback, stun: stun) }
            source = point
            candidate = targets(from: point, within: storm.jumpRange, excluding: seen).first {
                (units[$0].position - point).length <= storm.jumpRange
            }
        }
    }

    private func startPrototypeQuake(_ quake: PrototypeOverdriveEffect.Quake, dt: Double, state: inout PrototypeOverdriveCombat) {
        let radius = quake.radius * armoryArea
        state.emit(prototypeVisual(.quake, .wave, from: position, radius: radius, duration: quake.ringDuration,
                                   colorHex: quake.colorHex))
        state.quakes.append(PrototypeQuakeWave(center: position, ageAt: time - dt, radius: radius,
                                               duration: quake.ringDuration, damage: quake.damage * overdriveBasePower,
                                               knockback: quake.knockback, stunDuration: quake.stunDuration))
    }

    private func advancePrototypeQuakes(state: inout PrototypeOverdriveCombat) {
        let waves = state.quakes
        state.quakes.removeAll(keepingCapacity: true)
        for var wave in waves {
            let age = time - wave.ageAt
            let progress = min(1, age / wave.duration)
            let front = wave.radius * (1 - pow(1 - progress, 3))
            for target in targets(from: wave.center, within: front) {
                let enemy = units[target]
                let distance = (enemy.position - wave.center).length
                guard distance + enemy.radius >= front - 18, wave.struck.insert(enemy.id).inserted else { continue }
                applyWeaponDamage(wave.damage * prototypeDamageMultiplier, to: target)
                shove(target, direction: (enemy.position - position).normalized(or: facing),
                      force: wave.knockback, stun: wave.stunDuration)
            }
            if progress < 1 { state.quakes.append(wave) }
        }
    }

    private func startPrototypeFirestorm(_ storm: PrototypeOverdriveEffect.Firestorm, state: inout PrototypeOverdriveCombat) {
        let angle = time * storm.angularSpeed
        let burnMultiplier = 1 + robot.prototype.innateStats[.burn] + chassisAttributes[.burn]
        for index in 0..<storm.count {
            let port = angle + Double(index) * 2 * .pi / Double(storm.count)
            let point = position + BattlePoint(angle: port) * storm.orbitRadius
            state.emit(prototypeVisual(.firestorm, .fire, from: point, radius: storm.patchRadius,
                                       duration: storm.patchDuration, colorHex: "#ff6a2b", secondaryColorHex: "#ffc56b"))
            state.fire.append(PrototypeFirePatch(center: point, expiresAt: time + storm.patchDuration,
                                                 radius: storm.patchRadius, damage: storm.damage * overdriveBasePower,
                                                 burn: storm.burn * burnMultiplier, interval: storm.damageInterval,
                                                 nextDamageAt: time))
        }
    }

    private func advancePrototypeFire(state: inout PrototypeOverdriveCombat) {
        let flames = state.fire
        state.fire.removeAll(keepingCapacity: true)
        for var patch in flames where patch.expiresAt > time {
            if time + 1e-8 >= patch.nextDamageAt {
                patch.nextDamageAt += patch.interval
                for target in targets(from: patch.center, within: patch.radius) {
                    if let hit = applyWeaponDamage(patch.damage * prototypeDamageMultiplier, to: target, critical: false) {
                        applyBurn(patch.burn, to: hit, scalesWithPrototype: true)
                    }
                }
            }
            state.fire.append(patch)
        }
    }

    var prototypeDamageMultiplier: Double {
        chassisSiegeMultiplier * (overdriveRemaining > 0 ? PrototypeOverdrive.damageMultiplier : 1)
    }

    private var overdriveBasePower: Double { weaponPower / prototypeDamageMultiplier }
}
