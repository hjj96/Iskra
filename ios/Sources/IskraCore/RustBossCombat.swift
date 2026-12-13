import Foundation

enum RustBossMove: Equatable {
    case hook, shutters, hotSeam, pulseVolley
    case hiveGrid, hiveSpiral, hiveBays, hiveRing, hiveVolley, hiveCharge

    var isSignature: Bool { self == .hook || self == .hotSeam || self == .hiveGrid }
}

/// A campaign signature and the chassis's ordinary attack series have separate clocks.
struct RustBossCycle {
    let boss: BossID
    private(set) var phase: Int
    private(set) var signatureTime = 1.0
    private(set) var baseTime = 2.5
    private var baseIndex = 0

    init(boss: BossID, phase: Int) {
        self.boss = boss
        self.phase = phase
    }

    mutating func advance(_ dt: Double, phase: Int, active: RustBossMove?, distance: Double, enraged: Bool = false,
                          startAllowed: Bool) -> (RustBossMove, Int)? {
        if self.phase != phase {
            self.phase = phase
            baseTime = 1.4
        }
        guard active?.isSignature != true else { return nil }
        signatureTime = max(0, signatureTime - dt)
        guard active == nil else {
            if boss == .hive, active != .hiveBays { baseTime = max(0, baseTime - dt) }
            return nil
        }
        guard startAllowed else { return nil }
        baseTime = max(0, baseTime - dt)
        if signatureTime <= 1e-8, distance <= 320 {
            signatureTime = boss.data.attackCooldown
            let move: RustBossMove = boss == .dockkeeper ? .hook : boss == .warden ? .hotSeam : .hiveGrid
            return (move, baseIndex)
        }
        if baseTime > 1e-8 { return nil }
        let cadence = [1.0, 0.86, 0.72][phase - 1] * (enraged ? 0.6 : 1)
        switch boss {
        case .dockkeeper where distance < 245:
            baseIndex += 1
            baseTime = 2.65 * cadence
            return (.shutters, baseIndex)
        case .warden where distance < 360 * 0.81:
            baseIndex += 1
            baseTime = 2.7 * cadence
            return (.pulseVolley, baseIndex)
        case .hive:
            let next = RustBossCombat.nextHiveMove(after: baseIndex, phase: phase)
            baseIndex = next.turn
            baseTime = 3.2 * cadence
            return (next.move, baseIndex)
        default:
            return nil
        }
    }
}

enum RustBossCombat {
    static let shutterHalfWidth = 52.0
    static let shutterHalfDepth = 78.0
    static let shutterOffset = 64.0
    static let shutterClosed = 0.62
    static let shutterReopenDuration = 0.14
    static let wardenPulsePortOffset = 26.0
    static let wardenPulseImpact = 0.22
    static let hiveChargeSpeed = 330.0
    static let hiveChargeDuration = 0.75
    static let hiveBayOrder = [0, 3, 1, 4, 2, 5]
    static let hiveBayRadius = 31.0

    static func nextHiveMove(after turn: Int, phase: Int) -> (move: RustBossMove, turn: Int) {
        let next = (turn + 1) % (phase >= 3 ? 5 : 4)
        let moves: [RustBossMove] = [.hiveVolley, .hiveSpiral, .hiveBays, .hiveRing, .hiveCharge]
        return (moves[next], next)
    }

    static func hasCycle(_ boss: BossID) -> Bool {
        boss == .dockkeeper || boss == .warden || boss == .hive
    }

    struct Plan {
        let warning: Double
        let recovery: Double
        var openingDamage: Double?
        var program: BossSignature
    }

    struct ShutterPair {
        private let middle: BattlePoint
        private let startsOn: DockkeeperShutterSide

        init(toward target: BattlePoint, turn: Int) {
            startsOn = turn.isMultiple(of: 2) ? .right : .left
            middle = target - BattlePoint(x: Self.horizontalOffset(for: startsOn), y: 0)
        }

        func activeSide(at beat: Int) -> DockkeeperShutterSide {
            beat.isMultiple(of: 2) ? startsOn : startsOn == .left ? .right : .left
        }

        func center(on side: DockkeeperShutterSide) -> BattlePoint {
            middle + BattlePoint(x: Self.horizontalOffset(for: side), y: 0)
        }

        func shape(on side: DockkeeperShutterSide) -> AttackShape {
            let center = center(on: side)
            let depth = BattlePoint(x: 0, y: RustBossCombat.shutterHalfDepth)
            return .lane(start: center - depth, end: center + depth, width: 2 * RustBossCombat.shutterHalfWidth)
        }

        private static func horizontalOffset(for side: DockkeeperShutterSide) -> Double {
            side == .left ? -RustBossCombat.shutterOffset : RustBossCombat.shutterOffset
        }
    }

    static func plan(_ move: RustBossMove, from origin: BattlePoint, toward target: BattlePoint, phase: Int,
                     baseIndex: Int, chargeTravel: Double, volleyHeading: Double,
                     bayRadius: Double = hiveBayRadius, wardenPulsePortReach: Double = wardenPulsePortOffset) -> Plan {
        let axis = (target - origin).normalized(or: BattlePoint(x: 1, y: 0))
        let across = axis.perpendicular * -1
        let distance = (target - origin).length
        let mirror = baseIndex.isMultiple(of: 2) ? -1.0 : 1.0
        let rank = Double(phase)
        var plan: Plan

        func lane(_ start: BattlePoint, in direction: BattlePoint, length: Double, width: Double) -> AttackShape {
            .lane(start: start, end: start + direction * length, width: width)
        }

        switch move {
        case .hook:
            let radius = BossID.dockkeeper.data.radius
            let mark = SignatureMark(shape: lane(origin + axis * radius, in: axis,
                                                 length: max(125, distance + 58 - radius), width: 33 + rank * 5))
            plan = Plan(warning: 1.24, recovery: 1.46, openingDamage: 1.29,
                        program: BossSignature(beats: [[mark]], impactDuration: 0.29, damageScale: 0.72))
        case .shutters:
            let pair = ShutterPair(toward: target, turn: baseIndex)
            let beats = (0..<phase).map { pass in
                [SignatureMark(shape: pair.shape(on: pair.activeSide(at: pass)), hits: false, cue: .shutter)]
            }
            let warning = [1.15, 1.10, 1.05][phase - 1]
            plan = Plan(warning: warning, recovery: 1.65, openingDamage: 1.30,
                        program: BossSignature(beats: beats, interval: warning, impactDuration: shutterClosed, damageScale: 1.10))
            plan.program.dockkeeperShutterPair = pair
        case .hotSeam:
            let radius = BossID.warden.data.radius
            let heat = SignatureField(duration: 2.45 + rank * 0.30, damageScale: 0.39, kind: .hotSeam)
            let mark = SignatureMark(shape: lane(origin + axis * (radius * 0.85), in: axis,
                                                 length: max(210, distance + 88 - radius), width: 32 + rank * 6), field: heat)
            plan = Plan(warning: 1.29, recovery: 1.62, openingDamage: 1.26,
                        program: BossSignature(beats: [[mark]], damageScale: 0.72))
        case .pulseVolley:
            let offsets: [[Double]] = [[0], [0, 0.50], [-0.48, 0, 0.48]]
            let beats = offsets[phase - 1].map { angle in
                let direction = BattlePoint(angle: axis.direction - angle * mirror)
                return [SignatureMark(shape: lane(origin + direction * wardenPulsePortReach, in: direction, length: 360, width: 48))]
            }
            let warning = [0.98, 0.89, 0.80][phase - 1]
            plan = Plan(warning: warning, recovery: 1.35, openingDamage: 1.30,
                        program: BossSignature(beats: beats, interval: warning, impactDuration: wardenPulseImpact, damageScale: 1.20))
        case .hiveGrid:
            let safe = target - axis * 55 + across * ((phase == 2 ? -1 : 1) * 44)
            let cell = SignatureMark(shape: .safe(center: safe.contained(in: Battle.halfArena - 19), radius: 19), hits: false)
            let transverse = [-105.0, 69].map { along in
                SignatureMark(shape: lane(target + axis * along - across * 124, in: across, length: 248, width: 28 + rank * 3))
            }
            let longitudinal = [-88.0, 0, 88].map { side in
                SignatureMark(shape: lane(target - axis * 131 + across * side, in: axis, length: 262, width: 31 + rank * 3))
            }
            plan = Plan(warning: 1.32, recovery: 1.76,
                        program: BossSignature(beats: [transverse + [cell], longitudinal + [cell]], interval: 0.86))
        case .hiveSpiral:
            let arms = phase == 1 ? 2 : 3
            let direction = axis.direction
            let marks = (0..<arms).map { arm in
                let ray = BattlePoint(angle: direction - 0.45 + Double(arm) * 2 * .pi / Double(arms))
                return SignatureMark(shape: lane(origin + ray * 48.3, in: ray, length: 24, width: 12), hits: false, cue: .hiveFire)
            }
            plan = Plan(warning: 0.62, recovery: 0,
                        program: BossSignature(beats: [marks], impactDuration: 2.6, damageScale: 0))
            plan.program.rustHeading = direction
        case .hiveBays:
            let marks = (0..<(3 + phase)).map { slot in
                let center = origin + hiveBayDirection(at: slot, heading: axis.direction) * bayRadius
                return SignatureMark(shape: .circle(center: center, radius: 9), hits: false, cue: .support)
            }
            plan = Plan(warning: 0.42, recovery: 0.32, openingDamage: 1.35,
                        program: BossSignature(beats: [marks], impactDuration: 1.36, damageScale: 0))
            plan.program.rustHeading = axis.direction
        case .hiveRing:
            let mark = SignatureMark(shape: .ring(center: target, inner: 212, outer: 244), hits: false, cue: .support)
            plan = Plan(warning: 1.0 / 60, recovery: 0,
                        program: BossSignature(beats: [[mark]], impactDuration: 0.23, damageScale: 0))
        case .hiveVolley:
            let mark = SignatureMark(shape: .ring(center: origin, inner: 47, outer: 60), hits: false, cue: .hiveFire)
            plan = Plan(warning: 0.58, recovery: 0,
                        program: BossSignature(beats: [[mark], [mark]], interval: 0.50, impactDuration: 1.0 / 60, damageScale: 0))
            plan.program.rustHeading = volleyHeading
        case .hiveCharge:
            let width = 2 * (BossID.hive.data.radius + Battle.playerRadius - 3)
            let mark = SignatureMark(shape: lane(origin, in: axis, length: chargeTravel, width: width), hits: false, sweeps: true)
            plan = Plan(warning: 0.80, recovery: 0,
                        program: BossSignature(beats: [[mark]], impactDuration: hiveChargeDuration, damageScale: 0))
        }
        plan.program.rustMove = move
        return plan
    }

    static func shutterCenter(_ shape: AttackShape) -> BattlePoint? {
        guard case .lane(let start, let end, _) = shape else { return nil }
        return (start + end) * 0.5
    }

    static func orbitWardenPortReach(for radius: Double) -> Double {
        wardenPulsePortOffset * orbitWardenScale(for: radius)
    }

    static func orbitWardenPortHeight(for radius: Double) -> Double {
        24 * orbitWardenScale(for: radius)
    }

    private static func orbitWardenScale(for radius: Double) -> Double { radius / 36 * 1.4 }

    static func hiveBayDirection(at slot: Int, heading: Double) -> BattlePoint {
        BattlePoint(angle: heading + .pi + Double(hiveBayOrder[slot]) * .pi / 3)
    }
}
