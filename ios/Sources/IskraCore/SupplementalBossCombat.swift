import Foundation

enum SupplementalBossMove {
    case scythes, whirl, reaperDash, coreBrood, coreSweep

    var title: String {
        switch self {
        case .scythes: "Косы-бумеранги"
        case .whirl: "Вихрь клинков"
        case .reaperDash: "Рывок Жнеца"
        case .coreBrood: "Выпуск Искровиков"
        case .coreSweep: "Вращающиеся лучи"
        }
    }

    var hint: String {
        switch self {
        case .scythes: "Уходите от кос на вылете и на обратном пути"
        case .whirl: "Уходите между цепочками снарядов"
        case .reaperDash: "Шагните поперёк полос рывка"
        case .coreBrood: "Отойдите от Ядра, затем атакуйте открытый реактор"
        case .coreSweep: "Двигайтесь в просвете между лучами"
        }
    }
}

enum SupplementalBossCombat {
    static func speed(of boss: BossID) -> Double {
        switch boss {
        case .dockkeeper: 54
        case .warden: 56
        case .reaper: 92
        case .core: 26
        default: boss.data.moveSpeed
        }
    }

    static func duration(of boss: BossID) -> Double {
        switch boss {
        case .dockkeeper: 68
        case .warden: 65
        case .reaper: 60
        case .hammer: 55
        case .core: 140
        default: 60
        }
    }

    static func preferredRange(of boss: BossID) -> Double {
        switch boss {
        case .dockkeeper: 128
        case .warden: 94
        case .reaper: 190
        case .core: 200
        default: boss.data.preferredRange
        }
    }

    static func footwork(for boss: BossID, toward axis: BattlePoint, distance: Double) -> BattlePoint {
        if boss == .reaper {
            let forward = distance > 230 ? 1.0 : distance < 150 ? -0.7 : 0
            return axis * forward - axis.perpendicular * 0.6
        }
        return distance > preferredRange(of: boss) ? axis : .zero
    }

    static func cooldown(_ base: Double, phase: Int, enraged: Bool) -> Double {
        base * [1, 0.86, 0.72][phase - 1] * (enraged ? 0.6 : 1)
    }

    static func reaperLanes(from start: BattlePoint, direction: BattlePoint, distance: Double, phase: Int) -> [SignatureMark] {
        let offsets = phase == 3 ? [0] + CampaignBossFollowUps.reaperDashGhostOffsets : [0]
        return offsets.map { offset in
            let origin = start + direction.perpendicular * offset
            return SignatureMark(shape: .lane(start: origin, end: origin + direction * distance,
                                              width: 28 * (offset == 0 ? 1.4 : 1.2)), hits: false)
        }
    }

    static func plan(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, phase: Int, turn: Int,
                     enraged: Bool, clockwise: Bool) -> RustBossCombat.Plan? {
        let axis = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let distance = (target - start).length
        var plan: RustBossCombat.Plan
        switch boss {
        case .dockkeeper, .warden:
            guard distance < (boss == .dockkeeper ? 245 : 360 * 0.81) else { return nil }
            plan = RustBossCombat.plan(boss == .dockkeeper ? .shutters : .pulseVolley, from: start, toward: target,
                                       phase: phase, baseIndex: turn, chargeTravel: 0, volleyHeading: 0)
            plan.program.completionCooldown = cooldown(boss == .dockkeeper ? 2.65 : 2.7, phase: phase, enraged: enraged)
        case .reaper:
            switch turn % 3 {
            case 1:
                let marks = [-1.0, 1.0].map { side in
                    let heading = BattlePoint(angle: axis.direction - side * 0.25)
                    return SignatureMark(shape: .lane(start: start, end: start + heading * 112, width: 23), hits: false)
                }
                plan = RustBossCombat.Plan(warning: 0.30, recovery: 0,
                    program: BossSignature(beats: [marks], impactDuration: 0.50, damageScale: 0, supplementalMove: .scythes))
            case 2:
                let mark = SignatureMark(shape: .ring(center: start, inner: 28, outer: 60), hits: false)
                plan = RustBossCombat.Plan(warning: 0.36, recovery: 1.10, openingDamage: 1.30,
                    program: BossSignature(beats: [[mark]], impactDuration: 2.2, damageScale: 0, supplementalMove: .whirl))
            default:
                let range = min(560, distance + 190)
                let marks = reaperLanes(from: start, direction: axis, distance: range, phase: phase)
                plan = RustBossCombat.Plan(warning: 0.65, recovery: 0,
                    program: BossSignature(beats: [marks], impactDuration: range / 760, damageScale: 0, slide: range,
                                           supplementalMove: .reaperDash))
            }
            plan.program.completionCooldown = max(0, cooldown(2.6, phase: phase, enraged: enraged) - plan.program.impactDuration)
        case .core where phase == 1:
            let mark = SignatureMark(shape: .circle(center: start, radius: 60), hits: false, cue: .support)
            plan = RustBossCombat.Plan(warning: 0.35, recovery: 1.30, openingDamage: 1.30,
                program: BossSignature(beats: [[mark]], impactDuration: 0.20, damageScale: 0,
                                       supplementalMove: .coreBrood, completionCooldown: 6))
        case .core where phase == 2:
            let marks = [0.0, .pi].map { offset in
                let end = start + BattlePoint(angle: axis.direction + 1.1 + offset) * 720
                return SignatureMark(shape: .lane(start: start, end: end, width: 30), hits: false)
            }
            plan = RustBossCombat.Plan(warning: 1, recovery: 1.30, openingDamage: 1.30,
                program: BossSignature(beats: [marks], impactDuration: 3.2, damageScale: 0, rotatesCoreBeams: true,
                                       supplementalMove: .coreSweep, completionCooldown: 2.5, rotationDirection: clockwise ? -1 : 1))
        default:
            return nil
        }
        return plan
    }
}

struct SupplementalScythe {
    static let loopDuration = 1.4

    static func loopCount(phase: Int) -> Int { phase >= 2 ? 2 : 1 }

    static func flightTime(phase: Int) -> Double { Double(loopCount(phase: phase)) * loopDuration }

    let host: Int
    let side: ReaperScytheSide
    let loops: Int
    var origin: BattlePoint
    var heading: Double
    var progress = 0.0
    private var loop = 0

    init(host: Int, side: ReaperScytheSide, loops: Int, origin: BattlePoint, heading: Double) {
        self.host = host
        self.side = side
        self.loops = loops
        self.origin = origin
        self.heading = heading
    }

    var presentation: ReaperScytheFlightState {
        ReaperScytheFlightState(ownerID: host, side: side, progress: progress / Double(loops),
                               duration: Double(loops) * Self.loopDuration)
    }

    mutating func advance(_ dt: Double, hostPosition: BattlePoint, target: BattlePoint) -> BattlePoint? {
        progress += dt / Self.loopDuration
        let currentLoop = Int(progress)
        guard currentLoop < loops else { return nil }
        let acrossSign = Double(side.rawValue)
        if currentLoop != loop {
            loop = currentLoop
            origin = hostPosition
            heading = (target - hostPosition).direction - acrossSign * 0.25
        }
        let part = progress - Double(loop)
        let axis = BattlePoint(angle: heading)
        let reach = sin(.pi * part) * 300
        let across = -acrossSign * sin(2 * .pi * part) * 135
        let anchor = origin + (hostPosition - origin) * (part * part)
        return anchor + axis * reach + axis.perpendicular * across
    }
}
