import Foundation

enum CampaignBossFollowUp: Equatable {
    case shutters, lunge, webGlobs, eggClutch, leap, pulseVolley, scythes, whirl, dash

    var title: String {
        switch self {
        case .shutters: "Сборочные створки"
        case .lunge: "Бросок Проводника"
        case .webGlobs: "Выброс паутины"
        case .eggClutch: "Кладки Паучихи"
        case .leap: "Прыжок Паучихи"
        case .pulseVolley: "Серия разрядов"
        case .scythes: "Косы-бумеранги"
        case .whirl: "Вихрь клинков"
        case .dash: "Рывок Жнеца"
        }
    }

    var hint: String {
        switch self {
        case .shutters: "Уйдите в просвет и следите за следующей створкой"
        case .lunge: "Шагните поперёк броска и обходите кислотный след"
        case .webGlobs: "Уходите от мест падения паутины"
        case .eggClutch: "Разбейте кладки до вылупления Роя"
        case .leap: "Покиньте круг и проверьте следующую метку"
        case .pulseVolley: "Шагните поперёк полосы и проверьте следующий прицел"
        case .scythes: "Пропустите косы на вылете и на обратном пути"
        case .whirl: "Двигайтесь между цепочками снарядов"
        case .dash: "Шагните поперёк полос рывка"
        }
    }

    var openingTitle: String? {
        switch self {
        case .shutters: "Привод открыт"
        case .lunge: "Жвала разомкнуты"
        case .leap: "Брюшко открыто"
        case .pulseVolley: "Створки открыты"
        case .whirl: "Привод кос открыт"
        default: nil
        }
    }
}

enum CampaignBossAttackSelection: Equatable {
    case signature
    case followUp(CampaignBossFollowUp, turn: Int)
    case hive(RustBossMove, turn: Int)
}

enum CampaignBossActivity: Equatable {
    case signature, followUp
    case hive(RustBossMove)
}

/// v34 campaign signatures pause the ordinary chassis program. The signature
/// cooldown continues during ordinary attacks and is checked when the boss can walk again.
struct CampaignBossCycle {
    let actorID: Int
    let boss: BossID
    let map: MapID
    private(set) var phase: Int
    private(set) var signatureTime: Double
    private(set) var baseTime = 2.5
    private var turn = 0

    init(actorID: Int, boss: BossID, phase: Int, map: MapID, initialSignatureDelay: Double = 1) {
        self.actorID = actorID
        self.boss = boss
        self.map = map
        self.phase = phase
        signatureTime = initialSignatureDelay
    }

    mutating func advance(
        _ dt: Double, phase: Int, active: CampaignBossActivity?, distance: Double, enraged: Bool, startAllowed: Bool
    ) -> CampaignBossAttackSelection? {
        if self.phase != phase {
            self.phase = phase
            baseTime = 1.4
        }
        guard active != .signature else { return nil }
        signatureTime = max(0, signatureTime - dt)
        if case .hive(let move) = active, move != .hiveBays {
            baseTime = max(0, baseTime - dt)
        }
        guard active == nil, startAllowed else { return nil }
        if signatureTime <= 1e-8, distance <= 320 {
            signatureTime = map.bossDefinition(boss).attackCooldown
            return .signature
        }
        baseTime = max(0, baseTime - dt)
        guard baseTime <= 1e-8 else { return nil }
        let move: CampaignBossFollowUp
        switch boss {
        case .hive where map == .orbit || map == .hive:
            let next = RustBossCombat.nextHiveMove(after: turn, phase: phase)
            turn = next.turn
            baseTime = SupplementalBossCombat.cooldown(3.2, phase: phase, enraged: enraged)
            return .hive(next.move, turn: turn)
        case .dockkeeper where distance < 245: move = .shutters
        case .serpent where distance < 380: move = .lunge
        case .arachna: move = [.webGlobs, .eggClutch, .leap][turn % 3]
        case .warden where distance < 360 * 0.81: move = .pulseVolley
        case .reaper: move = [.scythes, .whirl, .dash][turn % 3]
        default: return nil
        }
        turn += 1
        baseTime = CampaignBossFollowUps.idleCooldown(for: move, phase: phase, distance: distance, enraged: enraged)
        return .followUp(move, turn: turn)
    }
}

enum CampaignBossFollowUps {
    static let firstLungeWarning = 0.80
    static let secondLungeWarning = 0.55
    static let lungeDuration = 1.10
    static let acidInterval = 0.07
    static let leapDuration = 0.70
    static let firstLeapWarning = 0.55
    static let repeatLeapWarning = 0.42
    static let arachnaLeapApex = 95 * 1.3 * cos(0.42)
    static let webThrowDuration = 0.80
    static let webFlight = 0.90
    static let webRadius = 48.0
    static let webLife = 7.0
    static let reaperDashGhostOffsets = [-95.0, 95.0]
    static let reaperDashSpeed = 760.0
    static let reaperWhirlSpinRate = 14.0
    static let neonScytheRecovery = 0.90
    private static let releaseFrame = 1.0 / 60

    static func plan(
        _ move: CampaignBossFollowUp, from origin: BattlePoint, toward target: BattlePoint, velocity: BattlePoint,
        phase: Int, turn: Int, elapsed: Double, random: () -> Double,
        enraged: Bool = false, orbitWardenRadius: Double? = nil, waitsForScytheReturn: Bool = false
    ) -> RustBossCombat.Plan {
        let direction = (target - origin).normalized(or: BattlePoint(x: 1, y: 0))
        var plan: RustBossCombat.Plan
        switch move {
        case .shutters, .pulseVolley:
            let portReach = orbitWardenRadius.map(RustBossCombat.orbitWardenPortReach(for:)) ?? RustBossCombat.wardenPulsePortOffset
            plan = RustBossCombat.plan(move == .shutters ? .shutters : .pulseVolley, from: origin, toward: target,
                                       phase: phase, baseIndex: turn, chargeTravel: 0, volleyHeading: 0,
                                       wardenPulsePortReach: portReach)
        case .scythes, .whirl, .dash:
            plan = reaperPlan(move, from: origin, direction: direction, distance: (target - origin).length,
                              phase: phase, waitsForScytheReturn: waitsForScytheReturn)
        case .lunge:
            let mark = lungeMark(from: origin, heading: direction.direction, phase: phase, enraged: enraged)
            plan = RustBossCombat.Plan(warning: firstLungeWarning, recovery: 1.10, openingDamage: 1.30,
                program: BossSignature(beats: phase == 3 ? [[mark], [mark]] : [[mark]],
                                       interval: secondLungeWarning, impactDuration: lungeDuration, damageScale: 0))
            plan.program.rustHeading = direction.direction
        case .webGlobs:
            let marks = (0..<(phase == 1 ? 3 : 5)).map { _ in
                let center = target + BattlePoint(x: roll(random(), in: -120...120), y: -roll(random(), in: -120...120))
                return SignatureMark(shape: .circle(center: center, radius: webRadius), hits: false,
                                     field: SignatureField(duration: webLife, kind: .web))
            }
            plan = RustBossCombat.Plan(warning: releaseFrame, recovery: 0,
                program: BossSignature(beats: [marks], impactDuration: webThrowDuration - releaseFrame, damageScale: 0))
        case .eggClutch:
            let count = phase == 1 ? 4 : 6
            let delay = phase == 1 ? 2.4 : 1.6
            let egg = CryoEgg(delay: delay, hatchling: elapsed > 540 ? .mini : .skitter, count: 3)
            let marks = (0..<count).map { index in
                let heading = -(Double(index) * 2 * .pi / Double(count) + roll(random(), in: -0.3...0.3))
                let range = BossID.arachna.data.radius * 1.6 + roll(random(), in: 0...40)
                return SignatureMark(shape: .circle(center: origin + BattlePoint(angle: heading) * range, radius: 9),
                                     hits: false, egg: egg)
            }
            plan = RustBossCombat.Plan(warning: releaseFrame, recovery: 0,
                program: BossSignature(beats: [marks], impactDuration: 0.70 - releaseFrame, damageScale: 0))
        case .leap:
            let mark = leapMark(toward: target, velocity: velocity)
            plan = RustBossCombat.Plan(warning: firstLeapWarning, recovery: 1.25, openingDamage: 1.35,
                program: BossSignature(beats: Array(repeating: [mark], count: phase == 3 ? 3 : 1),
                                       interval: repeatLeapWarning, impactDuration: leapDuration, damageScale: 0))
        }
        plan.program.campaignFollowUp = move
        return plan
    }

    static func idleCooldown(for move: CampaignBossFollowUp, phase: Int, distance: Double, enraged: Bool) -> Double {
        let factor = [1.0, 0.86, 0.72][phase - 1] * (enraged ? 0.6 : 1)
        let delay = switch move {
        case .shutters: 2.65 * factor
        case .lunge: 5 * factor
        case .pulseVolley: 2.7 * factor
        case .webGlobs: 3.2 * factor - webThrowDuration
        case .eggClutch: 3.2 * factor - 0.70
        case .leap: 3.2 * factor - firstLeapWarning - leapDuration - (phase == 3 ? 2 * (repeatLeapWarning + leapDuration) : 0)
        case .scythes: 2.6 * factor - 0.50
        case .whirl: 2.6 * factor - 2.20
        case .dash: 2.6 * factor - 0.65 - reaperDashReach(distance) / reaperDashSpeed
        }
        return max(0, delay)
    }

    static func lungeBoost(phase: Int, enraged: Bool) -> Double { (phase == 3 ? 1.3 : 1) * (enraged ? 1.15 : 1) }

    static func lungeMark(from origin: BattlePoint, heading: Double, phase: Int, enraged: Bool) -> SignatureMark {
        let radius = BossID.serpent.data.radius
        let reach = 330 * lungeBoost(phase: phase, enraged: enraged) + radius
        let end = origin + BattlePoint(angle: heading) * reach
        return SignatureMark(shape: .lane(start: origin, end: end, width: radius * 2), hits: false)
    }

    static func lungeWindHeading(
        from origin: BattlePoint, heading: Double, toward target: BattlePoint, age: Double, remaining: Double, dt: Double
    ) -> Double {
        guard remaining > 0.26 else { return heading }
        let desired = (target - origin).direction - sin(age * 2.2) * 0.5
        let difference = atan2(sin(desired - heading), cos(desired - heading))
        return heading + max(-3 * dt, min(3 * dt, difference))
    }

    static func leapMark(toward target: BattlePoint, velocity: BattlePoint) -> SignatureMark {
        let body = BossID.arachna.data.radius
        let center = (target + velocity * 0.4).contained(in: Battle.halfArena - body)
        return SignatureMark(shape: .circle(center: center, radius: body * 2.1 + Battle.playerRadius * 0.5), hits: false)
    }

    static func leapPosition(from origin: BattlePoint, to target: BattlePoint, elapsed: Double) -> BattlePoint {
        origin + (target - origin) * max(0, min(1, elapsed / leapDuration))
    }

    private static func reaperDashReach(_ distance: Double) -> Double { min(560, distance + 190) }

    private static func reaperPlan(
        _ move: CampaignBossFollowUp, from origin: BattlePoint, direction: BattlePoint, distance: Double, phase: Int,
        waitsForScytheReturn: Bool
    ) -> RustBossCombat.Plan {
        switch move {
        case .scythes:
            let marks = [-1.0, 1.0].map { side in
                let heading = BattlePoint(angle: direction.direction - side * 0.25)
                return SignatureMark(shape: .lane(start: origin, end: origin + heading * 112, width: 23), hits: false)
            }
            let flightTime = waitsForScytheReturn ? SupplementalScythe.flightTime(phase: phase) : 0.50
            return RustBossCombat.Plan(warning: releaseFrame,
                recovery: waitsForScytheReturn ? neonScytheRecovery : 0,
                openingDamage: waitsForScytheReturn ? 1.30 : nil,
                program: BossSignature(beats: [marks], impactDuration: flightTime - releaseFrame, damageScale: 0,
                                       supplementalMove: .scythes))
        case .whirl:
            let mark = SignatureMark(shape: .ring(center: origin, inner: 28, outer: 60), hits: false)
            return RustBossCombat.Plan(warning: releaseFrame, recovery: 1.10, openingDamage: 1.30,
                program: BossSignature(beats: [[mark]], impactDuration: 2.2 - releaseFrame, damageScale: 0, supplementalMove: .whirl))
        default:
            let range = reaperDashReach(distance)
            let lanes = SupplementalBossCombat.reaperLanes(from: origin, direction: direction, distance: range, phase: phase)
            return RustBossCombat.Plan(warning: 0.65, recovery: 0,
                program: BossSignature(beats: [lanes], impactDuration: range / reaperDashSpeed, damageScale: 0, slide: range,
                                       supplementalMove: .reaperDash))
        }
    }

    private static func roll(_ unit: Double, in interval: ClosedRange<Double>) -> Double {
        interval.lowerBound + (interval.upperBound - interval.lowerBound) * CampaignWaves.unit(unit)
    }
}
