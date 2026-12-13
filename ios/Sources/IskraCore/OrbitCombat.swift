import Foundation

enum OrbitCombat {
    static let hiveSupportLimit = 5

    static func plan(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, phase: Int,
                     hiveSupportBudget: Int = hiveSupportLimit,
                     pathReach: (BattlePoint, BattlePoint, Double, Double) -> Double,
                     freePosition: (BattlePoint, Double) -> BattlePoint) -> BossSignature? {
        let axis = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let across = axis.perpendicular * -1
        let distance = (target - start).length
        let radius = MapID.orbit.bossDefinition(boss).radius

        func lane(_ origin: BattlePoint, along: Double, side: Double, turn: Double = 0,
                  length: Double, width: Double) -> AttackShape {
            let origin = origin + axis * along + across * side
            return .lane(start: origin, end: origin + BattlePoint(angle: axis.direction - turn) * length, width: width)
        }

        func safe(side: Double, radius: Double) -> SignatureMark {
            SignatureMark(shape: .safe(center: target + across * side, radius: radius), hits: false)
        }

        switch boss {
        case .hive:
            let lanes = [-69.0, 69.0].map { side in
                SignatureMark(shape: lane(start, along: 20, side: side, length: distance + 106, width: 40))
            }
            let launch = (phase == 3 ? [-84.0, 84.0] : [-84.0]).prefix(max(0, hiveSupportBudget)).map { side in
                let point = freePosition(start + axis * (distance * 0.34) + across * side, 29)
                return SignatureMark(shape: .circle(center: point, radius: 19), hits: false, reinforcement: .wingdrone)
            }
            let screen = lanes + [safe(side: 0, radius: 29)]
            return BossSignature(beats: launch.isEmpty ? [screen] : [screen, launch], interval: 0.81)
        case .arachna:
            let along = min(150, max(47, distance * 0.53))
            let center = start + axis * along
            let radius = min(174, max(141, 127 + distance * 0.16))
            let field = SignatureField(duration: phase == 1 ? 1.26 : 1.53, pull: phase == 3 ? 54 : 43, kind: .gravityWell)
            let well = SignatureMark(shape: .circle(center: center, radius: radius), hits: false, field: field)
            let collapse = SignatureMark(shape: .circle(center: center, radius: phase == 3 ? 70 : 58))
            return BossSignature(beats: [[well], [collapse]], interval: 0.97)
        case .dockkeeper:
            func shutter(side: Double, width: Double, duration: Double) -> SignatureMark {
                SignatureMark(shape: lane(target, along: -104, side: side, length: 220, width: width),
                              field: SignatureField(duration: duration, kind: .shutter))
            }
            let duration = phase == 1 ? 0.65 : 0.88
            let outer = [shutter(side: -68, width: 34, duration: duration),
                         shutter(side: 68, width: 34, duration: duration), safe(side: 0, radius: 28)]
            let inner = [shutter(side: 0, width: phase == 3 ? 53 : 44, duration: 1.08),
                         safe(side: -68, radius: 24), safe(side: 68, radius: 24)]
            return BossSignature(beats: [outer, inner], interval: 1.12)
        case .reaper:
            func course(_ origin: BattlePoint, turn: Double, range: Double) -> (BattlePoint, Double) {
                let direction = BattlePoint(angle: axis.direction - turn)
                return (direction, pathReach(origin, direction, radius + 2, range))
            }
            func pass(from origin: BattlePoint, direction: BattlePoint, range: Double) -> SignatureMark {
                SignatureMark(shape: .lane(start: origin, end: origin + direction * range, width: 51),
                              hits: false, sweeps: true)
            }
            let range = min(363, max(190, distance + 89))
            var out = course(start, turn: 0, range: range)
            if out.1 < 72 {
                let alternate = [-0.46, 0.46].map { course(start, turn: $0, range: range) }.max { $0.1 < $1.1 }
                if let alternate, alternate.1 > out.1 { out = alternate }
            }
            guard out.1 >= 32 else { return nil }
            var beats = [[pass(from: start, direction: out.0, range: out.1)]]
            if phase >= 2 {
                let exit = start + out.0 * out.1
                let sweep = phase == 3 ? 0.41 : 0.19
                if let back = [-1.0, 1.0].map({ course(exit, turn: .pi + sweep * $0, range: out.1 - 18) })
                    .max(by: { $0.1 < $1.1 }), back.1 >= 42 {
                    beats.append([pass(from: exit, direction: back.0, range: back.1)])
                }
            }
            return BossSignature(beats: beats, interval: 1.03, impactDuration: 0.42, damageScale: 0)
        case .warden:
            let radius = min(295, max(83, distance))
            let half = phase == 3 ? 24.0 : 20.0
            let energy = SignatureMark(shape: .circle(center: target, radius: phase >= 2 ? 56 : 49))
            let drive = SignatureMark(shape: lane(target, along: -104, side: 0, turn: phase == 2 ? -0.46 : 0.46, length: 234, width: 48))
            let thrust = SignatureMark(shape: .ring(center: start, inner: radius - half, outer: radius + half))
            return BossSignature(beats: [[energy], [drive], [thrust]], interval: 1.02)
        default:
            return nil
        }
    }
}

struct CampaignHiveRoutine {
    static let hatchUnseal = 0.42
    static let hatchOpen = 1.36
    static let hatchSeal = 0.32
    static let firstHatchLaunch = 0.14
    static let hatchLaunchInterval = 0.18

    private(set) var rotation = 0.0
    private var spiralVelocity = BattlePoint.zero
    private var spiralHeading = 0.0
    private var spiralPulse = 0.0

    mutating func turn(_ dt: Double, move: RustBossMove? = nil, isFiring: Bool = false) {
        rotation += Self.rotationSpeed(move: move, isFiring: isFiring) * dt
    }

    static func rotationSpeed(move: RustBossMove?, isFiring: Bool) -> Double {
        switch (move, isFiring) {
        case (.hiveBays, _): 0
        case (.hiveSpiral, true): 2.2
        case (.hiveCharge, true): 4
        default: 0.6
        }
    }

    mutating func begin(_ move: RustBossMove, toward direction: BattlePoint) {
        if move == .hiveSpiral {
            spiralVelocity = .zero
            spiralPulse = 0
        } else if move == .hiveCharge {
            spiralHeading = direction.direction
        }
    }

    mutating func advanceSpiral(toward target: BattlePoint, speed: Double, dt: Double, phase: Int) -> Double? {
        let distance = target.length
        if distance > 200 {
            spiralVelocity = target.normalized() * speed
        } else if distance < 115 {
            spiralVelocity = target.normalized() * (-0.5 * speed)
        } else {
            spiralVelocity = spiralVelocity * pow(0.95, dt * 60)
        }
        spiralPulse -= dt
        guard spiralPulse <= 1e-8 else { return nil }
        spiralPulse = phase == 3 ? 0.075 : 0.09
        spiralHeading -= 0.45
        return spiralHeading
    }

    func spiralMovement(seconds: Double) -> BattlePoint {
        spiralVelocity * seconds
    }

    func plan(_ move: RustBossMove, from origin: BattlePoint, phase: Int, radius: Double,
              volleyHeading: Double) -> RustBossCombat.Plan? {
        var plan: RustBossCombat.Plan
        switch move {
        case .hiveSpiral:
            let arms = phase == 1 ? 2 : 3
            let marks = Self.fireMarks(from: origin, radius: radius, heading: spiralHeading - 0.45,
                                       count: arms, length: 24, width: 2)
            plan = RustBossCombat.Plan(warning: 0.62, recovery: 0,
                                       program: BossSignature(beats: [marks], impactDuration: 2.60, damageScale: 0))
        case .hiveBays:
            let marks = (0..<6).map { slot in
                let ray = RustBossCombat.hiveBayDirection(at: slot, heading: rotation)
                let start = origin + ray * Self.bayRadius(for: radius)
                return SignatureMark(shape: .lane(start: start, end: start + ray * 10, width: 8), hits: false, cue: .hiveHatch)
            }
            plan = RustBossCombat.Plan(warning: Self.hatchUnseal, recovery: Self.hatchSeal, openingDamage: 1.35,
                                       program: BossSignature(beats: [marks], impactDuration: Self.hatchOpen, damageScale: 0))
            plan.program.rustHeading = rotation
        case .hiveVolley:
            let marks = Self.volleyMarks(from: origin, radius: radius, phase: phase, heading: volleyHeading)
            plan = RustBossCombat.Plan(warning: 0.58, recovery: 0,
                                       program: BossSignature(beats: [marks, []], interval: 0.50,
                                                              impactDuration: 1.0 / 60, damageScale: 0))
            plan.program.rustHeading = volleyHeading
        default:
            return nil
        }
        plan.program.rustMove = move
        return plan
    }

    static func volleyMarks(from origin: BattlePoint, radius: Double, phase: Int, heading: Double) -> [SignatureMark] {
        fireMarks(from: origin, radius: radius, heading: heading, count: 12 + phase * 6, length: 9, width: 1.45)
    }

    private static func fireMarks(from origin: BattlePoint, radius: Double, heading: Double, count: Int,
                                  length: Double, width: Double) -> [SignatureMark] {
        (0..<count).map { arm in
            let ray = BattlePoint(angle: heading + Double(arm) * 2 * .pi / Double(count))
            let start = origin + ray * (radius * 1.15)
            return SignatureMark(shape: .lane(start: start, end: start + ray * length, width: width), hits: false, cue: .hiveFire)
        }
    }

    static func bayRadius(for radius: Double) -> Double {
        RustBossCombat.hiveBayRadius * scale(for: radius)
    }

    static func bayMouthOffset(for radius: Double, outward: BattlePoint, time: Double) -> Double {
        let pitch = 0.42
        let lift = (6.8 + sin(time * 1.4) * 2) * scale(for: radius)
        return lift * cos(pitch) + bayRadius(for: radius) * outward.y * (sin(pitch) - 0.74)
    }

    private static func scale(for radius: Double) -> Double { radius / 42 * 1.45 }
}

struct CampaignReaperWhirl {
    // The stored approach speed includes the encounter's idle stance multiplier.
    static let orbitMovementFactor = 0.45 * 1.14 / 1.06
    private static let volleyIntervals = [0.20, 0.15, 0.12]
    private var heading = 0.0
    private var pulse = 0.0

    mutating func begin() {
        pulse = 0
    }

    mutating func advance(_ dt: Double, phase: Int) -> Double? {
        pulse -= dt
        guard pulse <= 0 else { return nil }
        pulse = Self.volleyIntervals[phase - 1]
        heading -= 0.7
        return heading
    }
}

struct OrbitRaid {
    enum Phase {
        case approach, windup, strike, scatter, retreat
    }

    struct Pilot {
        let id: Int
        let side: Double
        let tail: Double
    }

    struct Lane {
        let id: Int
        let actors: [Int]
        let shape: AttackShape
    }

    let leader: Int
    let pilots: [Pilot]
    let maxPasses: Int
    var phase = Phase.approach
    var clock = 0.0
    var limit = 1.05
    var regroupDuration = 1.45
    var heading: BattlePoint
    var passes = 0
    var lanes = [Lane]()
    var struck = false

    mutating func begin(_ phase: Phase, duration: Double) {
        self.phase = phase
        clock = 0
        limit = duration
    }
}

extension Battle {
    @discardableResult
    func startOrbitRaid(from start: BattlePoint, direction: BattlePoint, passes: Int, operation: OperationRaidSchedule? = nil,
                        pairsPerSide: Int = 1, introDuration: Double? = nil, actorCeiling: Int = 68) -> Int? {
        guard orbitRaid == nil, operation != nil || units.count < actorCeiling else { return nil }
        deployEnemy(.saucer, at: start, healthOverride: operation?.health)
        guard let leaderIndex = units.indices.last else { return nil }
        units[leaderIndex].isRaidLeader = true
        let leader = units[leaderIndex].id
        let tails = (operation?.pairsPerSide ?? pairsPerSide) == 2 ? [18.0, 41.0] : [18.0]
        var wingmates = [OrbitRaid.Pilot]()
        for side in [-1.0, 1.0] {
            for tail in tails {
                let center = start + direction.perpendicular * (side * 82) - direction * tail
                deployEnemy(.wingdrone, at: center)
                if let id = units.last?.id { wingmates.append(OrbitRaid.Pilot(id: id, side: side, tail: tail)) }
            }
        }
        var raid = OrbitRaid(leader: leader, pilots: wingmates, maxPasses: passes, heading: direction)
        if operation != nil {
            raid.limit = 2.6
            raid.regroupDuration = 2.4
        } else if let introDuration {
            raid.limit = introDuration
        }
        orbitRaid = raid
        return leader
    }
}
