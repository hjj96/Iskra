import Foundation

/// A patrol has one specialist. Its silhouette, warning, motion and opening
/// all come from a single clock and a single locked firing solution.
public enum VanguardKind: String, CaseIterable, Sendable {
    case ram, fork, rotor

    public var name: String {
        switch self {
        case .ram: "Таран"
        case .fork: "Вилка"
        case .rotor: "Ротор"
        }
    }

    var base: EnemyKind {
        switch self {
        case .ram: .brute
        case .fork: .gunner
        case .rotor: .skitter
        }
    }

    var spec: (radius: Double, speed: Double, hull: Double, power: Double, wind: Double, recovery: Double) {
        switch self {
        case .ram: (20, 57, 78, 13, 0.84, 1.48)
        case .fork: (17, 74, 65, 9, 0.80, 1.30)
        case .rotor: (16, 93, 59, 11, 0.96, 1.18)
        }
    }
}

public struct VanguardPose: Equatable, Sendable {
    public enum Phase: String, Sendable { case pursue, aim, strike, vent }
    public let kind: VanguardKind
    public let phase: Phase
    public let progress: Double
    public let cycle: Double
    public let side: Double
    public let isArmored: Bool
    /// Frozen world-space aim point, shared by the floor warning and the rotor charge.
    public let target: Vector2
}

struct VanguardPattern {
    let order: [VanguardKind]
    let flank: Double
    let angle: Double
    var arrival: Double
    var index = 0

    init(seed: UInt64) {
        // Avoid consuming any campaign random draws to select the opening.
        let variant = Int(seed % 6)
        var cards = VanguardKind.allCases
        let first = cards.remove(at: variant / 2)
        if variant % 2 == 1 { cards.reverse() }
        self.order = [first] + cards
        self.flank = (seed / 6).isMultiple(of: 2) ? -1 : 1
        self.angle = Double(seed / 12 % 64) * (.pi / 32)
        self.arrival = 18 + Double(seed % 7)
    }

    var next: VanguardKind { order[index % order.count] }

    mutating func complete(at time: Double) {
        index += 1
        arrival = time + (time < 60 ? 26 : 31) + Double(index * 17 % 7)
    }
}

struct VanguardDrive {
    let kind: VanguardKind
    var side: Double
    var phase = VanguardPose.Phase.pursue
    var age = 0.0
    var span: Double
    var cycle = 0.0
    // A deployed patrol can hold a locked firing lane against a single
    // light bolt. A burst, heavy recoil or crowd control breaks the lock.
    var strain = 0.0
    mutating func absorbs(_ impulse: Double) -> Bool {
        guard phase == .aim || phase == .strike, impulse > 0 else { return false }
        strain += impulse
        guard strain < (kind == .ram ? 86 : 67) else {
            if phase == .aim || kind == .ram { interrupt() }
            return false
        }
        return true
    }
    var direction = BattlePoint(x: 0, y: -1)
    var target = BattlePoint.zero
    var origin = BattlePoint.zero

    init(_ kind: VanguardKind, side: Double, delay: Double) {
        self.kind = kind
        self.side = side
        self.span = delay
    }

    var progress: Double { min(1, age / max(0.001, span)) }

    var pose: VanguardPose {
        VanguardPose(kind: kind, phase: phase, progress: progress, cycle: cycle, side: side,
                     isArmored: kind == .ram && phase != .vent, target: target.vector)
    }

    var anchored: Bool { phase != .pursue }
    var rush: BattlePoint? { kind == .ram && phase == .strike ? direction : nil }

    mutating func enter(_ next: VanguardPose.Phase, _ duration: Double) {
        phase = next
        strain = 0
        span = duration
        age = 0
    }

    mutating func interrupt() {
        guard phase == .aim || phase == .strike else { return }
        enter(.vent, kind.spec.recovery)
    }

    func multiplier(from bearing: BattlePoint) -> Double {
        if phase == .vent { return kind == .ram ? 2.15 : 1.45 }
        // A sidestep around the nose also bypasses the Brute's inherited armor.
        guard kind == .ram else { return 1 }
        return bearing.dot(direction) > 0.58 ? 0.58 : 1.43
    }

    static let radius = 53.0
    static let forkWidth = 37.0
    static let reach = 410.0

    // Both barrels belong to the same chassis. Fan them out toward two
    // fixed points at the pilot's original range, leaving a gap in the middle.
    func forkAxis(_ sign: Double) -> (start: BattlePoint, aim: BattlePoint) {
        let start = origin + direction * 13 + direction.perpendicular * (sign * 13)
        let mark = target + direction.perpendicular * (sign * Self.forkWidth)
        return (start, (mark - start).normalized(or: direction))
    }

    func appendCues(id: Int, reach: Double, into output: inout [TelegraphState]) {
        guard phase == .aim else { return }
        switch kind {
        case .ram:
            let path = TelegraphShape.lane(start: origin.vector, end: target.vector, width: reach * 2)
            output.append(.init(id: id, shape: path, progress: progress, isActive: false, kind: .attack, vanguard: kind))
        case .fork:
            for sign in [-1.0, 1.0] {
                let ray = forkAxis(sign)
                let end = ray.start + ray.aim * Self.reach
                let lane = TelegraphShape.lane(start: ray.start.vector, end: end.vector, width: 7)
                output.append(.init(id: sign < 0 ? id : -id, shape: lane, progress: progress, isActive: false, kind: .needle, vanguard: kind))
            }
        case .rotor:
            output.append(.init(id: id, shape: .circle(center: target.vector, radius: Self.radius),
                                progress: progress, isActive: false, kind: .detonation, vanguard: kind))
        }
    }
}

extension Battle {
    func advanceVanguardDirector(bossPresent: Bool, bossDueIn: Double) {
        guard var patrol = vanguardPattern, time >= patrol.arrival else { return }
        guard !bossPresent && bossDueIn > 12 else {
            patrol.arrival = time + 7
            vanguardPattern = patrol
            return
        }
        guard units.count < 64, !units.contains(where: {
            $0.health > 0 && ($0.vanguard != nil || $0.fieldElite != nil)
        }) else { return }
        let side = patrol.index.isMultiple(of: 2) ? patrol.flank : -patrol.flank
        let bearing = patrol.angle + side * Double(patrol.index) * 2.4
        let point = spawnPoint(angle: bearing)
        let entry = resolveWorldPosition(point, radius: 18, arenaRadius: 20)
        guard (entry - position).length >= 150 else { return }
        deployVanguard(patrol.next, at: entry, side: side)
        patrol.complete(at: time)
        vanguardPattern = patrol
    }

    func deployVanguard(_ kind: VanguardKind, at point: BattlePoint, side: Double, delay: Double = 0.62,
                        trialHealth: Double? = nil) {
        let spec = kind.spec
        let growth = 1 + min(6, time / 84)
        // Bounded scaling. A strong build keeps its advantage.
        let health = trialHealth ?? max(spec.hull * growth, min(155 * growth, estimatedDamagePerSecond * 2.7))
        let aim = (position - point).normalized(or: BattlePoint(x: 0, y: 1))
        var drive = VanguardDrive(kind, side: side, delay: delay)
        drive.direction = aim
        units.append(Unit(id: issueID(), kind: kind.base, boss: nil, maxHealth: health, speed: spec.speed,
                          radius: spec.radius, damage: spec.power * (1 + min(0.65, time / 1000)), position: point,
                          heading: aim.direction, health: health, shotCooldown: 0, bornAt: time, vanguard: drive))
    }

    /// Movement is in world units. The attack clock pauses with a world freeze.
    /// Stun, freeze rays and knockback can cancel the tell, never leave a ghost shot.
    func advanceVanguard(at index: Int, dt: Double, movementStep: Double, toward aim: BattlePoint,
                         distance: Double, visible: Bool, damage: (Double) -> Void) {
        guard var drive = units[index].vanguard else { return }
        let unit = units[index]
        let origin = unit.position
        var motion = BattlePoint.zero
        let step = unit.movementSpeed(at: time) * movementStep
        drive.strain = max(0, drive.strain - 42 * dt)
        drive.age += dt
        drive.cycle += dt
        if drive.phase == .aim, (drive.origin - origin).length > 2.5 { drive.interrupt() }

        switch drive.phase {
        case .pursue:
            drive.direction = aim
            let lateral = aim.perpendicular * drive.side
            let reach: Double
            switch drive.kind {
            case .ram:
                reach = 171
                motion = aim * step
            case .fork:
                reach = 217
                let correct = max(-0.88, min(1, (distance - 158) / 42))
                motion = (aim * correct + lateral * (visible ? 0.73 : 0.1)).clamped(radius: 1) * step
                if !visible || (distance < 85 && drive.progress == 1) {
                    motion = aim * (distance < 85 ? -step : step)
                }
            case .rotor:
                reach = 148
                let adjust = max(-0.35, min(1, (distance - 89) / 64))
                motion = (aim * adjust + lateral * (distance > 156 ? 0.35 : 0.96)).clamped(radius: 1) * step
                if !visible { motion = aim * step }
            }
            if visible, drive.progress == 1, distance <= reach, drive.kind != .fork || distance >= 85 {
                motion = .zero
                drive.origin = origin
                drive.target = drive.kind == .ram ? origin + aim * min(232, distance + 65) : position
                drive.enter(.aim, drive.kind.spec.wind)
                if drive.absorbs(unit.impulse.length) { units[index].impulse = .zero }
            }
        case .aim:
            if drive.progress >= 1 {
                switch drive.kind {
                case .ram:
                    drive.enter(.strike, 0.49)
                case .fork:
                    for side in [-1.0, 1.0] {
                        let barrel = drive.forkAxis(side)
                        addShot(side: .hostile, from: barrel.start, direction: barrel.aim, speed: 239,
                                damage: unit.damage, life: VanguardDrive.reach / 239, radius: 4.5,
                                guardable: true, hostileVisual: .needle)
                    }
                    drive.enter(.strike, 0.18)
                case .rotor:
                    let spot = TelegraphShape.circle(center: drive.target.vector, radius: VanguardDrive.radius)
                    enemyCombatCues.append(EnemyCombatCue(id: issueID(), kind: .detonation, shape: spot,
                                                         started: time, duration: 0.3, vanguard: .rotor))
                    if (position - drive.target).length <= VanguardDrive.radius { damage(unit.damage) }
                    drive.enter(.strike, 0.21)
                }
            }
        case .strike:
            if drive.kind == .ram {
                let left = max(0, (drive.target - origin).dot(drive.direction))
                let speed = unit.movementSpeed(at: time, baseSpeed: 475)
                motion = drive.direction * min(left, speed * movementStep)
                if left < 0.5 { drive.age = drive.span }
            }
            if drive.progress >= 1 { drive.enter(.vent, drive.kind.spec.recovery) }
        case .vent:
            if drive.progress >= 1 {
                drive.side = -drive.side
                drive.enter(.pursue, drive.kind == .rotor ? 1.87 : 1.42)
            }
        }
        if motion != .zero {
            let at = resolveWorldPosition(origin + motion, radius: unit.radius * 0.85, arenaRadius: unit.radius)
            if drive.rush != nil && (at - origin).length < motion.length * 0.6 {
                drive.enter(.vent, drive.kind.spec.recovery)
            }
            units[index].position = at
        }
        units[index].heading = drive.direction.direction
        units[index].vanguard = drive
    }
}

/// A bounded, deterministic separation pass for walkers. Keep the physics order
/// stable for replay, and never steer a dash, a locked shot or a boss part.
struct WalkerFlow {
    private struct Walker {
        var index: Int
        var position: BattlePoint
        let radius: Double
        let pinned: Bool
        /// Only used in front of the pilot. An inward push against the
        /// contact circle has to become a slide, or two ranks pile up.
        var normal = BattlePoint.zero
        var shift = BattlePoint.zero

        func steering(_ impulse: BattlePoint) -> BattlePoint {
            let inward = -impulse.dot(normal)
            guard inward > 0 else { return impulse }
            let tangent = normal.perpendicular
            let side = impulse.dot(tangent)
            // Perfectly radial rows have no preferred exit. Use a stable
            // tie break only in this degenerate case, never a random draw.
            let turn = abs(side) < 0.0001 ? (index.isMultiple(of:2) ? 1.0 : -1.0) : (side > 0 ? 1.0 : -1.0)
            return tangent * (side + turn * inward * 0.58)
        }
    }
    private var line = [Walker]()

    mutating func solve(_ units: [Unit], time: Double, dt: Double, carried: Set<Int>, excluding: Int?,
                        pilot: BattlePoint, padding: Double, airborne: Bool) {
        line.removeAll(keepingCapacity: true)
        var largest = 0.0
        for index in units.indices {
            let item = units[index]
            guard item.health > 0, item.id != excluding, !item.isBossPart, !item.isFieldCache,
                  item.phaseUntil <= time, !carried.contains(item.id),
                  let kind = item.kind, !kind.isAirborne else { continue }
            // An immobilised unit retains its silhouette. Advancing enemies
            // flow past it without sliding a frozen body or a primed cannon.
            let fixed = item.speed <= 0 || item.stun > 0 || item.freezeUntil > time ||
                item.kamikazeRemaining != nil || item.charge != nil || item.needleTarget != nil ||
                item.waveRushUntil > time || item.vanguard?.anchored == true ||
                kind == .egg || kind == .coreNode || kind == .nest
            let reach = item.radius * (kind == .skitter || kind == .mini ? 1.54 : 1.26)
            largest = max(largest, reach)
            var moving = Walker(index: index, position: item.position, radius: reach, pinned: fixed)
            if !fixed && !airborne {
                let outward = item.position - pilot
                let rim = item.bodyReach(padding: padding)
                let near = rim + min(2.5, dt * item.speed)
                if outward.dot(outward) < near * near {
                    moving.normal = outward.normalized()
                    if outward.dot(outward) < rim * rim {
                        moving.position = pilot + moving.normal * rim
                    }
                }
            }
            line.append(moving)
        }
        guard line.count > 1 else { return }
        line.sort {
            $0.position.x == $1.position.x ? $0.index < $1.index : $0.position.x < $1.position.x
        }
        // Floor depth is foreshortened. Solve in an ellipse so a second
        // row of feet clears the shell ahead of it in the isometric view.
        let depth = 1.19
        let limit = min(4.2, dt * 148)
        let absorb = 0.5 * (1 - exp(-108 * dt))
        for i in line.indices {
            let a = line[i]
            var delta = a.shift
            for j in (i + 1)..<line.count {
                let b = line[j]
                let gap = b.position - a.position
                if gap.x >= largest + a.radius { break }
                if a.pinned && b.pinned { continue }
                let space = b.radius + a.radius
                guard abs(gap.y) < space * depth else { continue }
                let y = gap.y / depth
                let d2 = gap.x * gap.x + y * y
                guard d2 < space * space else { continue }
                let d = sqrt(d2)
                let axis = d > 0.001 ? gap * (1 / d) : BattlePoint(angle: Double(a.index * 31 + b.index) * 2.4)
                let push = axis * min(limit, (space - d) * absorb)
                if !a.pinned { delta = delta + a.steering(push * (b.pinned ? -2 : -2 * b.radius / space)) }
                if !b.pinned { line[j].shift = b.shift + b.steering(push * (a.pinned ? 2 : 2 * a.radius / space)) }
            }
            line[i].shift = delta.clamped(radius: limit)
        }
    }

    func apply(_ move: (Int, BattlePoint) -> Void) {
        for walker in line where walker.shift != .zero { move(walker.index, walker.position + walker.shift) }
    }
}

extension Battle {
    func separateWalkers(dt: Double, carried: Set<Int>) {
        walkerFlow.solve(units, time: time, dt: dt, carried: carried, excluding: workshopTrial?.movingTarget,
                         pilot: position, padding: chassisPadding,
                         airborne: dashRemaining > 0 && chassisCombat.spiderLeap != nil)
        walkerFlow.apply { index, point in
            let radius = units[index].radius
            units[index].position = resolveWorldPosition(point, radius: radius * 0.85, arenaRadius: radius)
        }
    }
}
