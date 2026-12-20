import Foundation

/// A behaviour belongs to the mounted parts. Selecting a skin in the workshop
/// cannot grant its move, and a bonus does not require the ninth chassis rank.
public enum EvolutionMove: String, CaseIterable, Identifiable, Codable, Sendable {
    case fort, trapper, serpent, interceptor, carousel, lancet, lighthouse

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fort: "Подвижный форт"
        case .trapper: "Ткач"
        case .serpent: "Змеиный привод"
        case .interceptor: "Перехватчик"
        case .carousel: "Карусель"
        case .lancet: "Ланцет"
        case .lighthouse: "Маяк"
        }
    }

    public var instruction: String {
        switch self {
        case .fort: "Отпустите движение после рывка. Щит остановит один снаряд спереди."
        case .trapper: "Пересеките путь врагов рывком. Нить замедлит первые три цели."
        case .serpent: "Резко поверните на ходу. Хвост оттолкнёт врагов рядом с ним."
        case .interceptor: "Сразу после рывка сделайте второй короткий рывок в любом направлении."
        case .carousel: "Включите форсаж. Дополнительные руки раскроются для залпа веером."
        case .lancet: "Двигайтесь прямо на врага. После разгона выстрел пробьёт до четырёх целей."
        case .lighthouse: "Остановитесь на 0,6 с. Три ближайшие цели получат на 15% больше урона от орудий."
        }
    }

    public var family: ChassisFamily? {
        switch self {
        case .fort: .fort
        case .trapper: .trapper
        case .serpent: nil
        case .interceptor: .interceptor
        case .carousel: .carousel
        case .lancet: .lancet
        case .lighthouse: .lighthouse
        }
    }
}

public extension ChassisBuild {
    var evolutionMove: EvolutionMove? {
        if hasBranch(.legs, .g) { return .serpent }
        if hasBranch(.legs, .c), hasBranch(.back, .b) { return .trapper }
        guard let family = resolvedFormAppearance.family, let move = EvolutionMove(rawValue: family.rawValue),
              family.definition.requirements.allSatisfy({ hasBranch($0.part, $0.branch, minimumRank: $0.rank) })
        else { return nil }
        return move
    }
}

public struct EvolutionPose: Equatable, Sendable {
    public let move: EvolutionMove
    public let strength: Double
    public let heading: Double
    public let origin: Vector2
    public let target: Vector2
    public let phase: Double
    public let extraDash: Bool
    public let web: SpiderDriveWeb?
    public let activation: Int
    /// The rig uses these local, unprojected joints. The ground trail is world-space.
    public internal(set) var tailJoints: [Vector2] = []
    public internal(set) var tailTrail: [Vector2] = []
    public internal(set) var marks: [Vector2] = []
    public internal(set) var turnDashInFlight = false
}

struct EvolutionCombat {
    private(set) var move: EvolutionMove?
    private(set) var web = SpiderDriveCombat()
    private(set) var start = BattlePoint.zero
    private(set) var end = BattlePoint.zero
    private(set) var heading = 0.0
    private(set) var until = -1.0
    private(set) var began = -1.0
    private(set) var activation = 0
    private(set) var charge = 0.0
    private var nextAt = 0.0
    private var anchor: BattlePoint?
    private var followUp = false
    private var canBrace = false
    private var previousTravel: BattlePoint?
    private var lastMoving = -1.0
    private var tail = SerpentineTail()
    private var tailSide = 1.0
    private var tailContacts = Set<Int>()
    private var tailJoints: [Vector2] = []
    private var tailTrail: [Vector2] = []
    private var fanActive = false
    private var markedIDs: [Int] = []

    mutating func fit(_ newMove: EvolutionMove?) {
        guard move != newMove else { return }
        let count = activation
        self = EvolutionCombat()
        activation = count
        move = newMove
    }

    func hasExtraDash(at time: Double) -> Bool {
        move == .interceptor && time < until && !followUp
    }

    mutating func beginDash(from position: BattlePoint, direction: BattlePoint, time: Double) -> Bool {
        anchor = position
        heading = direction.direction
        followUp = hasExtraDash(at: time)
        if move == .fort || move == .interceptor { until = -1 }
        canBrace = false
        charge = 0
        return followUp
    }

    mutating func land(at position: BattlePoint, time: Double) {
        guard let launch = anchor else { return }
        anchor = nil
        switch move {
        case .trapper:
            guard (position - launch).length >= 16 else { break }
            web.place(from: launch, between: launch, and: position, mount: .legs, at: time)
            signal(from: launch, to: position, at: time, duration: 2.45)
        case .interceptor:
            if !followUp {
                signal(from: launch, to: position, at: time, duration: 0.82)
            } else {
                // A free turn can never generate a further turn.
                until = -1
                followUp = false
            }
        case .fort:
            canBrace = true
            began = time
        default: break
        }
    }

    mutating func signal(from p: BattlePoint, to q: BattlePoint, at time: Double, duration: Double) {
        activation &+= 1
        start = p
        end = q
        began = time
        until = time + duration
        if (q-p).length > 0.001 { heading = (q-p).direction }
    }

    mutating func brake(at position: BattlePoint, moving: Bool, time: Double) {
        if moving {
            until = -1
            if time - began > 0.32 { canBrace = false }
        } else if canBrace {
            canBrace = false
            guard time - began <= 0.32 else { return }
            signal(from: position, to: position + BattlePoint(angle: heading) * 28, at: time, duration: 1.65)
        }
    }

    /// Intersect the actual deployed plate, including fast bullets which cross
    /// the complete shield between consecutive simulation ticks.
    mutating func intercept(from a: BattlePoint, to b: BattlePoint, radius: Double, at time: Double) -> BattlePoint? {
        guard move == .fort, time < until else { return nil }
        let normal = BattlePoint(angle: heading)
        let d0 = (a - end).dot(normal), d1 = (b - end).dot(normal)
        guard d0 > d1, d0 >= -radius, d1 <= radius else { return nil }
        let point = a + (b - a) * max(0, min(1, (d0 - radius) / (d0 - d1)))
        guard abs((point - end).dot(normal.perpendicular)) <= 31 + radius else { return nil }
        until = time
        return point
    }

    mutating func catchThread(in units: [Unit], time: Double) -> [Int] {
        let hits = web.catchTargets(in: units, at: time)
        if let thread = web.web { until = thread.endsAt }
        else { until = -1 }
        return hits.map { $0.0 }
    }

    /// Only actual travel contributes. Tapping the stick back and forth while
    /// pinned to an obstacle cannot produce a free sweep or a charged round.
    mutating func turn(at p: BattlePoint, travel: BattlePoint, heading: Double, scale: Double, time: Double) -> Bool {
        tail.advance(to: p.vector, heading: heading)
        let rest = tail.joints(heading: heading, scale: scale)
        if travel.length > 0.25, travel.length < 24 {
            let direction = travel.normalized()
            if let prior = previousTravel, time - lastMoving <= 0.14, time >= nextAt,
               prior.dot(direction) < 0.43, let joint = rest.last {
                tailSide = prior.x * direction.y - prior.y * direction.x < 0 ? -1 : 1
                tailContacts.removeAll(keepingCapacity: true)
                tailTrail.removeAll(keepingCapacity: true)
                nextAt = time + 1.35
                signal(from: p, to: p + BattlePoint(x: joint.x, y: joint.y), at: time, duration: 0.34)
            }
            previousTravel = direction
            lastMoving = time
        } else if time - lastMoving > 0.14 || travel.length >= 24 {
            previousTravel = nil
        }
        guard time < until, travel.length < 70 else {
            until = -1
            tailJoints = rest
            if !tailTrail.isEmpty { tailTrail.removeAll(keepingCapacity: true) }
            return false
        }
        let phase = (time - began) / (until - began)
        tailJoints = SerpentineTail.swing(rest, phase: phase, side: tailSide)
        if let tip = tailJoints.last {
            start = p
            end = p + BattlePoint(x: tip.x, y: tip.y)
            self.heading = (end - p).direction
            tailTrail.append(end.vector)
            if tailTrail.count > 10 { tailTrail.removeFirst() }
        }
        return true
    }

    /// The three outer links can sweep an enemy only once per turn, even if a
    /// different segment crosses it later. The inner two are at the player's feet.
    mutating func strikesTail(_ id: Int, at relative: BattlePoint, radius: Double) -> Bool {
        guard !tailContacts.contains(id), tailJoints.count == SerpentineTail.linkCount + 1 else { return false }
        let reach = 10 + radius
        for i in 2..<SerpentineTail.linkCount {
            let a = tailJoints[i], b = tailJoints[i + 1]
            let delta = BattlePoint(x: b.x-a.x, y: b.y-a.y)
            let offset = relative - BattlePoint(x: a.x, y: a.y)
            let t = min(1, max(0, offset.dot(delta) / max(0.001, delta.dot(delta))))
            let d = offset - delta * t
            if d.dot(d) <= reach * reach {
                tailContacts.insert(id)
                return true
            }
        }
        return false
    }

    mutating func advanceLance(dt: Double, travel: BattlePoint, time: Double) -> Bool {
        guard travel.length > 0.35, time >= nextAt else { charge = 0; return false }
        let direction = travel.direction
        let delta = abs(atan2(sin(direction - heading), cos(direction - heading)))
        if delta > 0.52 { charge = 0 }
        if time >= until { heading = direction }
        charge = min(1, charge + dt / 0.40)
        return charge >= 1
    }

    mutating func fireLance(from p: BattlePoint, to q: BattlePoint, at time: Double) {
        charge = 0
        nextAt = time + 1.8
        signal(from: p, to: q, at: time, duration: 0.22)
    }

    mutating func spread(from p: BattlePoint, direction: Double, active: Bool, time: Double) {
        if active && !fanActive { signal(from: p, to: p + BattlePoint(angle: direction), at: time, duration: 0.45) }
        fanActive = active
        if active { until = time + 0.24 }
    }

    mutating func scanReady(dt: Double, stopped: Bool, time: Double) -> Bool {
        guard stopped, time >= nextAt else { charge = 0; return false }
        charge = min(1, charge + dt / 0.6)
        guard charge >= 1 - 1e-8 else { return false }
        // Throttle an empty scan without charging a full cooldown.
        nextAt = time + 0.16
        return true
    }

    mutating func scan(from point: BattlePoint, at time: Double, first: BattlePoint, targets: [Int]) {
        markedIDs = targets
        charge = 0
        signal(from: point, to: first, at: time, duration: 2.4)
        nextAt = time + 4
    }

    func pose(time: Double, units: [Unit] = []) -> EvolutionPose? {
        guard let move else { return nil }
        let active = time < until
        let phase = active ? min(1, max(0, (time - began) / max(0.001, until - began))) : 0
        let strength: Double
        switch move {
        case .lighthouse: strength = active ? min(1, phase * 14, (1-phase) * 9) : charge * 0.55
        case .lancet: strength = active ? 1 - phase : charge
        case .carousel: strength = active ? max(0, min(1, (time - began) / 0.22, (until - time) / 0.23)) : 0
        default: strength = active ? min(1, (time - began) / 0.11, (until - time) / 0.18) : 0
        }
        let marks: [Vector2]
        if move == .lighthouse, active {
            marks = markedIDs.compactMap { id in
                units.first { $0.id == id && $0.health > 0 && $0.phaseUntil <= time }?.position.vector
            }
        } else { marks = [] }
        return EvolutionPose(move: move, strength: max(0, strength), heading: heading,
                             origin: start.vector, target: end.vector, phase: phase,
                             extraDash: hasExtraDash(at: time), web: web.web, activation: activation,
                             tailJoints: tailJoints, tailTrail: tailTrail, marks: marks, turnDashInFlight: followUp)
    }

    func addCheckpointState(to digest: inout BattleCheckpointSignature) {
        digest.add(move?.rawValue ?? "")
        digest.add(start.vector); digest.add(end.vector); digest.add(heading)
        digest.add(until); digest.add(began); digest.add(nextAt); digest.add(charge)
        digest.add(activation); digest.add(lastMoving); digest.add(fanActive ? 1 : 0)
        digest.add(anchor?.vector ?? .zero); digest.add(previousTravel?.vector ?? .zero)
        digest.add(followUp ? 1 : 0); digest.add(canBrace ? 1 : 0)
        web.addCheckpointState(to: &digest)
        if move == .lighthouse {
            digest.add(markedIDs.count)
            for id in markedIDs { digest.add(id) }
        }
        if move == .serpent {
            tail.addCheckpointState(to: &digest)
            digest.add(tailSide)
            digest.add(tailContacts.count)
            for id in tailContacts.sorted() { digest.add(id) }
        }
    }
}

extension Battle {
    func advanceEvolution(dt: Double, movement: BattlePoint, travel: BattlePoint, dashing: Bool) {
        guard let move = evolutionCombat.move else { return }
        switch move {
        case .fort:
            if !dashing { evolutionCombat.brake(at: position, moving: movement.length > 0.14, time: time) }
        case .trapper:
            guard evolutionCombat.web.web != nil else { return }
            for index in evolutionCombat.catchThread(in: units, time: time) {
                let heavy = units[index].isBossActor
                applySlow(heavy ? 0.15 : 0.67, until: time + (heavy ? 0.42 : 1.1), to: index)
                emitChassis(.spiderSting, .impact, from: units[index].position, radius: 9, duration: 0.16)
                electrifyThread(target: index, from: evolutionCombat.start)
            }
        case .serpent:
            let size = ChassisGait.modelScale(robot: robot, formScale: chassisBuild?.form.scale ?? 1)
            guard evolutionCombat.turn(at: position, travel: travel, heading: lowerChassisHeading,
                                       scale: size, time: time) else { return }
            for i in units.indices where units[i].health > 0 && !units[i].isFieldCache && !units[i].isBossActor &&
                units[i].kind?.isAirborne != true && units[i].serpentJoint == nil && units[i].phaseUntil <= time {
                let delta = units[i].position - position
                let envelope = 31 * size + 10 + units[i].radius
                guard delta.dot(delta) <= envelope * envelope,
                      evolutionCombat.strikesTail(units[i].id, at: delta, radius: units[i].radius) else { continue }
                shove(i, direction: delta.normalized(or: facing),
                      force: 206, stun: 0.15)
                _ = applyWeaponDamage(10 * chassisPower, to: i, critical: false)
            }
        case .interceptor: break
        case .lighthouse:
            guard evolutionCombat.scanReady(dt: dt, stopped: !dashing && movement.length < 0.12 && travel.length < 0.25,
                                            time: time) else { return }
            let enemies = targets(from: position, within: 225).prefix(3)
            guard let first = enemies.first else { return }
            let ids = enemies.map { units[$0].id }
            evolutionCombat.scan(from: position, at: time, first: units[first].position, targets: ids)
            for id in ids {
                armory.designations[id] = max(armory.designations[id, default: 0], time + 2.4)
            }
        case .carousel:
            evolutionCombat.spread(from: position, direction: facing.direction, active: overdriveRemaining > 0, time: time)
        case .lancet:
            guard evolutionCombat.advanceLance(dt: dt, travel: dashing ? .zero : travel, time: time) else { return }
            let direction = travel.normalized()
            // Scan once, allocating no target list while waiting for an opening.
            var closest = 342.0
            var barrel: BattlePoint?
            for unit in units where unit.health > 0 && !unit.isFieldCache && unit.phaseUntil <= time {
                let delta = unit.position - position
                let distance = delta.length
                guard distance > 0.01, distance <= closest, delta.dot(direction) > distance * 0.929 else { continue }
                barrel = delta * (1 / distance)
                closest = distance
            }
            guard let barrel else { return }
            let origin = position + barrel * 15
            let flight = ChassisFlight(mechanic: .heavyArms, emitter: "lancet", launch: origin, knockback: 26)
            guard addShot(side: .player, from: origin, direction: barrel, speed: 610, damage: 22 * chassisPower,
                          life: 0.72, radius: 3.4, pierce: 4, chassis: flight) else { return }
            evolutionCombat.fireLance(from: origin, to: origin + barrel * 45, at: time)
            emitChassis(.heavyArms, .shot, from: origin, to: origin + barrel * 24, radius: 3.5,
                        duration: 0.14, emitter: "lancet")
        }
    }
}

public extension ChassisAssembly {
    /// This clock only moves the exhibit. It neither consumes a charge nor
    /// registers a shot, target, contact, or trophy in the paused battle.
    var demonstrationMove: EvolutionMove? {
        guard !compact, after.revealsRecipeEarly, let move = after.evolutionMove else { return nil }
        if kind == .form { return move }
        if kind == .module(.legs), !followedByForm, move == .serpent, before.evolutionMove != move {
            return move
        }
        return nil
    }

    var demonstrationStart: Double {
        kind == .form ? commitTime + (duration - commitTime) * 0.48 : commitTime
    }

    func demonstration(at time: Double, origin: Vector2, heading: Double, scale: Double,
                       reduced: Bool) -> EvolutionPose? {
        guard !reduced, time > demonstrationStart, time < duration,
              let move = demonstrationMove else { return nil }
        let phase = (time - demonstrationStart) / (duration - demonstrationStart)
        return .preview(move, phase: phase, origin: origin, heading: heading, scale: scale)
    }
}

public extension EvolutionPose {
    static func preview(_ move: EvolutionMove, phase t: Double, origin: Vector2, heading: Double,
                        scale: Double) -> Self {
        let phase = t.isFinite ? min(1, max(0, t)) : 0
        let strength = max(0, min(1, phase / 0.24, (1 - phase) / 0.26))
        let power = strength * strength * (3 - strength * 2)
        let base = BattlePoint(x: origin.x, y: origin.y)
        let forward = BattlePoint(angle: heading)
        var a = base, b = base + forward * 28
        var thread: SpiderDriveWeb?
        var links = [Vector2]()
        var trace = [Vector2]()
        switch move {
        case .trapper:
            let cross = base + forward * 17
            a = cross - forward.perpendicular * 32
            b = cross + forward.perpendicular * 32
            thread = SpiderDriveWeb(id: -1, mount: .legs, origin: base.vector, start: a.vector, end: b.vector,
                                    radius: 8, startedAt: 0, armedAt: 0.24, endsAt: 1.0,
                                    catches: phase >= 0.5 ? 1 : 0, lastCatchAt: phase >= 0.5 ? 0.5 : nil)
        case .serpent:
            let rest = SerpentineTail.rest(heading: heading, scale: scale)
            links = SerpentineTail.swing(rest, phase: phase, side: 1)
            for i in 0...6 {
                let t = max(0, phase - Double(6-i) * 0.025)
                if let tip = SerpentineTail.swing(rest, phase: t, side: 1).last {
                    b = base + BattlePoint(x: tip.x, y: tip.y)
                    trace.append(b.vector)
                }
            }
        case .lancet: b = base + forward * (26 + phase * 25)
        case .interceptor: b = base + forward * 20
        case .fort, .carousel, .lighthouse: break
        }
        return Self(move: move, strength: power, heading: move == .serpent ? (b-a).direction : heading,
                    origin: a.vector, target: b.vector, phase: phase, extraDash: false, web: thread, activation: 0,
                    tailJoints: links, tailTrail: trace,
                    marks: move == .lighthouse ? [-1.0, 0, 1].map {
                        (base + forward * (38 - abs($0) * 16) + forward.perpendicular * ($0 * 24)).vector
                    } : [])
    }
}
