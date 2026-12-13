import Foundation

public struct ChassisAllyState: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case hacked(EnemyKind), decoy
    }

    public enum Stage: String, Equatable, Sendable {
        case landing, active, warning
    }

    public let id: Int
    public let kind: Kind
    public let stage: Stage
    public let position: Vector2
    public let heading: Double
    public let radius: Double
    public let health: Double
    public let maxHealth: Double
    public let colorHex: String
    public let phaseProgress: Double
}

struct ChassisAlliesRuntime {
    fileprivate var hackerReadyAt = 0.0
    fileprivate var decoyReadyAt = 0.0
    fileprivate var hacked: [ChassisHackedUnit] = []
    fileprivate var decoy: ChassisDecoy?
    fileprivate var contactReadyAt: [Int: Double] = [:]
}

private struct ChassisHackedUnit {
    let id: Int
    let kind: EnemyKind
    let slot: Int
    let radius: Double
    let maxHealth: Double
    let strikeDamage: Double
    let blastRadius: Double
    let blastDamage: Double
    let blastLead: Double
    let started: Double
    var position: BattlePoint
    var heading: Double
    var health: Double
    var until: Double
    var strikeAt: Double
    var offlineAt: Double?
    var commandUntil = 0.0
    var commandTargets = Set<Int>()
}

private struct ChassisDecoy {
    let id: Int
    let rank: Int
    let position: BattlePoint
    let heading: Double
    let body: Double
    let attractionRadius: Double
    let maxTargets: Int
    let maxHealth: Double
    let blastRadius: Double
    let damage: Double
    let warningDuration: Double
    let started: Double
    let activeAt: Double
    let until: Double
    var health: Double
    var targets: Set<Int>?
    var warnedAt: Double?
    var blastAt: Double?
}

extension Battle {
    var hasActiveHackedUnit: Bool {
        chassisCombat.allies.hacked.contains { $0.health > 0 && time < $0.until }
    }

    func isChassisBaiting(_ unit: Unit) -> Bool {
        guard isBaitCandidate(unit) else { return false }
        return chassisCombat.allies.decoy?.targets?.contains(unit.id) == true
            || chassisCombat.allies.hacked.contains {
                $0.health > 0 && time < min($0.until, $0.commandUntil) && $0.commandTargets.contains(unit.id)
            }
    }

    var chassisAllyVisuals: [ChassisAllyState] {
        let allies = chassisCombat.allies
        var states = allies.hacked.map { unit in
            ChassisAllyState(
                id: unit.id, kind: .hacked(unit.kind), stage: unit.offlineAt == nil ? .active : .warning,
                position: unit.position.vector, heading: unit.heading, radius: unit.radius, health: unit.health,
                maxHealth: unit.maxHealth, colorHex: robot.data.accentHex,
                phaseProgress: progress(from: unit.offlineAt ?? unit.started, until: unit.until)
            )
        }
        if let decoy = allies.decoy {
            let stage: ChassisAllyState.Stage = time < decoy.activeAt ? .landing : decoy.warnedAt == nil ? .active : .warning
            let fraction: Double
            switch stage {
            case .landing: fraction = progress(from: decoy.started, until: decoy.activeAt)
            case .active: fraction = progress(from: decoy.activeAt, until: decoy.until)
            case .warning: fraction = progress(from: decoy.warnedAt ?? time, until: decoy.blastAt ?? time)
            }
            states.append(ChassisAllyState(
                id: decoy.id, kind: .decoy, stage: stage, position: decoy.position.vector,
                heading: decoy.heading, radius: decoy.body, health: decoy.health, maxHealth: decoy.maxHealth,
                colorHex: "#f1afcc", phaseProgress: fraction
            ))
        }
        return states
    }

    func advanceChassisAllies(_ dt: Double, build: ChassisBuild) {
        var allies = chassisCombat.allies
        advanceDecoy(build, allies: &allies)
        advanceHacker(dt, build: build, allies: &allies)
        if allies.contactReadyAt.count > 180 { allies.contactReadyAt = allies.contactReadyAt.filter { $0.value > time } }
        chassisCombat.allies = allies
    }

    // Called after the enemy's incapacitation checks. Assigned machines use bait approach instead of their usual attack AI.
    func advanceChassisBait(at unitIndex: Int, dt: Double) -> Bool {
        let unit = units[unitIndex]
        if var decoy = chassisCombat.allies.decoy, decoy.targets?.contains(unit.id) == true, isBaitCandidate(unit) {
            let reachesBait = approachChassisBait(unitIndex, at: decoy.position, radius: decoy.body, dt: dt)
            if reachesBait, decoy.blastAt == nil,
               chassisCombat.allies.contactReadyAt[unit.id, default: 0] <= time {
                chassisCombat.allies.contactReadyAt[unit.id] = time + 0.55
                decoy.health = max(0, decoy.health - unit.damage)
                if decoy.health <= 0 { warnDecoy(&decoy) }
                chassisCombat.allies.decoy = decoy
            }
            return true
        }
        if let ally = chassisCombat.allies.hacked.first(where: {
            $0.health > 0 && $0.commandUntil > time && $0.commandTargets.contains(unit.id)
        }), isBaitCandidate(unit) {
            _ = approachChassisBait(unitIndex, at: ally.position, radius: ally.radius, dt: dt)
            return true
        }
        return false
    }

    private func progress(from start: Double, until end: Double) -> Double {
        max(0, min(1, (time - start) / max(end - start, 1e-8)))
    }

    private func ordinaryGroundUnit(_ unit: Unit) -> Bool {
        unit.health > 0 && !unit.isBossPart && unit.fieldElite == nil
            && unit.speed > 0 && unit.kind?.isAirborne != true && unit.kind != .egg
    }

    private func isMagnetized(_ unit: Unit) -> Bool {
        armory.weapons[.magnet]?.held.contains(unit.id) == true || airliftedMagnetUnits.contains(unit.id)
    }

    private func isBaitCandidate(_ unit: Unit) -> Bool {
        ordinaryGroundUnit(unit) && unit.charge == nil && !isMagnetized(unit)
    }

    private func baitCandidates(at point: BattlePoint, within radius: Double) -> [Int] {
        let unavailable = airliftedMagnetUnits.union(armory.weapons[.magnet]?.held ?? [])
        return units.indices.filter {
            let unit = units[$0]
            return ordinaryGroundUnit(unit) && unit.charge == nil && !unavailable.contains(unit.id)
                && (unit.position - point).length <= radius
        }
            .sorted { left, right in
                let a = (units[left].position - point).length
                let b = (units[right].position - point).length
                return a == b ? units[left].id < units[right].id : a < b
            }
    }

    private func approachChassisBait(_ index: Int, at target: BattlePoint, radius: Double, dt: Double) -> Bool {
        let unit = units[index]
        let difference = target - unit.position
        let distance = difference.length
        let reach = radius + unit.radius + 2
        guard distance > reach else { return true }
        let slow = time < unit.slowUntil ? unit.slow : 0
        let direction = difference.normalized(or: facing)
        let stride = min(distance - reach, unit.speed * (1 - slow) * prototypeEnemyMovementMultiplier * dt)
        units[index].heading = direction.direction
        units[index].position = resolveWorldPosition(unit.position + direction * stride, radius: unit.radius * 0.85,
                                                     arenaRadius: unit.radius)
        return false
    }

    private func advanceDecoy(_ build: ChassisBuild, allies: inout ChassisAlliesRuntime) {
        guard let stage = build.parameters(for: .decoy) else {
            allies.decoy = nil
            allies.contactReadyAt.removeAll(keepingCapacity: true)
            return
        }
        if var decoy = allies.decoy {
            guard time >= decoy.activeAt else { return }
            if decoy.targets == nil { assignTargets(&decoy) }
            if time >= decoy.until - decoy.warningDuration { warnDecoy(&decoy) }
            if let blastAt = decoy.blastAt, time >= blastAt {
                allies.decoy = nil
                emitChassis(.decoy, .blast, from: decoy.position, radius: decoy.blastRadius, duration: 0.32)
                for index in units.indices where ordinaryGroundUnit(units[index])
                    && (units[index].position - decoy.position).length <= decoy.blastRadius {
                    applyWeaponDamage(decoy.damage * chassisPower, to: index, critical: false)
                }
            } else {
                allies.decoy = decoy
            }
            return
        }
        guard time >= allies.decoyReadyAt, dashRemaining <= 0 else { return }
        let body = stage.number("body")
        let spot = resolveWorldPosition(position - facing * 18, radius: body, arenaRadius: body)
        let attraction = stage.number("radius")
        guard baitCandidates(at: spot, within: attraction).count >= 2 else { return }
        let active = time + stage.number("landTime")
        let health = stage.number("hp")
        allies.decoy = ChassisDecoy(
            id: issueID(), rank: build[.back].rank, position: spot, heading: facing.direction,
            body: body, attractionRadius: attraction, maxTargets: Int(stage.number("count")), maxHealth: health,
            blastRadius: stage.number("blast"), damage: stage.number("damage"), warningDuration: stage.number("warningTime"),
            started: time, activeAt: active, until: active + stage.number("life"), health: health
        )
        allies.decoyReadyAt = time + stage.number("cooldown")
        emitChassis(.decoy, .shot, from: position, to: spot, radius: body, duration: stage.number("landTime"), emitter: "decoyOutlet")
    }

    private func assignTargets(_ decoy: inout ChassisDecoy) {
        decoy.targets = Set(baitCandidates(at: decoy.position, within: decoy.attractionRadius)
            .prefix(decoy.maxTargets).map { units[$0].id })
    }

    private func warnDecoy(_ decoy: inout ChassisDecoy) {
        guard decoy.blastAt == nil else { return }
        let at = min(decoy.until, time + decoy.warningDuration)
        decoy.warnedAt = time
        decoy.blastAt = at
        if decoy.rank == 5 { assignTargets(&decoy) }
        emitChassis(.decoy, .warning, from: decoy.position, radius: decoy.blastRadius, duration: max(0.01, at - time))
    }

    private func advanceHacker(_ dt: Double, build: ChassisBuild, allies: inout ChassisAlliesRuntime) {
        guard let stage = build.parameters(for: .hacker) else {
            allies.hacked.removeAll(keepingCapacity: true)
            return
        }
        for index in allies.hacked.indices.reversed() {
            var ally = allies.hacked[index]
            if ally.health > 0, time < ally.until { moveHackedUnit(&ally, dt, build: build) }
            if ally.health <= 0 || time >= min(ally.until, ally.commandUntil) { ally.commandTargets.removeAll() }
            if ally.health <= 0, ally.blastRadius > 0, ally.offlineAt == nil {
                ally.offlineAt = time
                ally.until = min(ally.until, time + ally.blastLead)
                emitChassis(.hacker, .warning, from: ally.position, radius: ally.blastRadius,
                            duration: max(0.01, ally.until - time))
            }
            if time < ally.until, ally.health > 0 || ally.offlineAt != nil {
                allies.hacked[index] = ally
            } else {
                allies.hacked.remove(at: index)
                retireHackedUnit(ally)
            }
        }
        guard allies.hacked.count < Int(stage.number("count")), time >= allies.hackerReadyAt,
              let index = hackerCandidate(stage), let kind = units[index].kind else { return }
        let unit = units.remove(at: index)
        if unit.freezeUntil > time { showTechnique(.frozenCapture, at: unit.position) }
        let occupied = Set(allies.hacked.map(\.slot))
        let slot = (0 ..< 3).first { !occupied.contains($0) } ?? 0
        let health = stage.number("hp")
        var ally = ChassisHackedUnit(
            id: unit.id, kind: kind, slot: slot, radius: kind.data.radius * stage.number("scale"),
            maxHealth: health, strikeDamage: stage.number("strike"), blastRadius: stage.number("blastRadius"),
            blastDamage: stage.number("blastDamage"), blastLead: stage.number("blastLead"), started: time,
            position: unit.position, heading: unit.heading, health: health, until: time + stage.number("life"), strikeAt: time + 0.36
        )
        if let command = build.parameters(for: .hackerCommand) {
            issueHackerCommand(&ally, command: command, allies: allies)
        }
        allies.hacked.append(ally)
        allies.hackerReadyAt = time + stage.number("cooldown")
        if unit.freezeUntil > time { showTechnique(.frozenCapture, at: unit.position) }
        emitChassis(.hacker, .beam, from: position, to: unit.position, radius: 2, duration: 0.23, emitter: "hackEmitter")
        emitChassis(.hacker, .impact, from: unit.position, radius: unit.radius + 16, duration: 0.34)
    }

    private func hackerCandidate(_ stage: WeaponStats) -> Int? {
        let kinds: Set<EnemyKind> = [.skitter, .brute, .gunner, .charger, .mini, .shielder]
        let range = stage.number("range")
        let unavailable = airliftedMagnetUnits.union(armory.weapons[.magnet]?.held ?? [])
        return targets(from: position, within: range, groundOnly: true).first { index in
            let unit = units[index]
            guard let kind = unit.kind, kinds.contains(kind), ordinaryGroundUnit(unit), !unavailable.contains(unit.id),
                  (unit.position - position).length <= range else { return false }
            let minimum = stage.number("captureHp")
            let fraction = unit.maxHealth * stage.number("captureShare")
            let limit = min(minimum * stage.number("maxCaptureScale"), max(minimum, fraction))
            let multiplier = unit.freezeUntil > time ? stage.number("frozenCaptureScale") : 1
            return unit.health <= limit * multiplier
        }
    }

    private func issueHackerCommand(_ ally: inout ChassisHackedUnit, command: WeaponStats, allies: ChassisAlliesRuntime) {
        var occupied = allies.decoy?.targets ?? []
        for unit in allies.hacked where unit.health > 0 && unit.commandUntil > time {
            occupied.formUnion(unit.commandTargets)
        }
        let selected = baitCandidates(at: ally.position, within: command.number("radius"))
            .lazy.map { self.units[$0].id }.filter { !occupied.contains($0) }.prefix(Int(command.number("maxTargets")))
        ally.commandTargets = Set(selected)
        if !ally.commandTargets.isEmpty {
            ally.commandUntil = time + command.number("duration")
            emitChassis(.hackerCommand, .zone, from: ally.position, radius: ally.radius + 23, duration: 0.34)
        }
    }

    private func moveHackedUnit(_ ally: inout ChassisHackedUnit, _ dt: Double, build: ChassisBuild) {
        let target = nearestHackStrike(from: ally.position)
        let offset = [0.0, -0.95, 0.95][ally.slot]
        let enemy = target.map { units[$0] }
        let direction = enemy.map { (position - $0.position).normalized(or: facing).direction } ?? (facing.direction + .pi)
        let stand = enemy.map { ally.radius + $0.radius + 3 } ?? (32 + ally.radius)
        let destination = (enemy?.position ?? position) + BattlePoint(angle: direction + offset) * stand
        let difference = destination - ally.position
        let oldPosition = ally.position
        let playerSpeed = (robot.data.moveSpeed + 150 * (permanentUpgrades.moveSpeed + build.stats[.speed])) * build.moveSpeedMultiplier
        let speed = (ally.position - position).length > 104 ? max(168, playerSpeed * 1.12) : 124
        let step = min(difference.length, speed * dt)
        if difference.length > 0.1 {
            ally.position = resolveWorldPosition(ally.position + difference.normalized() * step, radius: ally.radius * 0.85,
                                                 arenaRadius: ally.radius)
        }
        if let enemy {
            ally.heading = (enemy.position - ally.position).normalized(or: facing).direction
        } else if (oldPosition - ally.position).length > 0.2 {
            ally.heading = (ally.position - oldPosition).direction
        }
        guard let target, let enemy, time >= ally.strikeAt,
              (enemy.position - ally.position).length <= ally.radius + enemy.radius + 9 else { return }
        ally.strikeAt = time + 1.1
        emitChassis(.hacker, .beam, from: ally.position, to: enemy.position, radius: 1.15, duration: 0.12)
        applyWeaponDamage(ally.strikeDamage * chassisPower * (enemy.boss == nil ? 1 : 0.35), to: target, critical: false)
        if units[target].health > 0, enemy.stun <= 0, enemy.freezeUntil <= time {
            ally.health = max(0, ally.health - max(2, enemy.damage))
        }
    }

    private func nearestHackStrike(from origin: BattlePoint) -> Int? {
        var closest: Int?
        var nearest = 150.0 * 150
        for index in units.indices {
            let unit = units[index]
            guard unit.health > 0, unit.kind?.isAirborne != true, unit.kind != .egg,
                  (unit.position - position).length <= 230 else { continue }
            let distance = (unit.position - origin).length
            let score = distance * distance + (unit.boss == nil ? 0 : 120 * 120)
            if score < nearest {
                nearest = score
                closest = index
            }
        }
        return closest
    }

    private func retireHackedUnit(_ ally: ChassisHackedUnit) {
        guard ally.blastRadius > 0 else {
            emitChassis(.hacker, .impact, from: ally.position, radius: ally.radius * 1.45, duration: 0.28)
            return
        }
        emitChassis(.hacker, .blast, from: ally.position, radius: ally.blastRadius, duration: 0.33)
        let nearby = targets(from: ally.position, within: ally.blastRadius, groundOnly: true).filter {
            ordinaryGroundUnit(units[$0]) && (units[$0].position - ally.position).length <= ally.blastRadius
        }
        for index in nearby.prefix(4) {
            applyWeaponDamage(ally.blastDamage * chassisPower, to: index, critical: false)
        }
    }
}
