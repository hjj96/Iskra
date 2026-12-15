import Foundation

enum CryoBaselineMove: Equatable {
    case hammerCharge, hammerBays, hammerFissures, wardenVolley
    case serpentLunge, sluiceFlow, arachnaSpit, arachnaEggs, arachnaLeap

    var title: String {
        switch self {
        case .hammerCharge: "Таран Ледокола"
        case .hammerBays: "Десант Ледокола"
        case .hammerFissures: "Ледяной разлом"
        case .wardenVolley: "Серия разрядов"
        case .serpentLunge: "Бросок Змея"
        case .sluiceFlow: "Двойной поток"
        case .arachnaSpit: "Плевок паутиной"
        case .arachnaEggs: "Кладки вокруг Матки"
        case .arachnaLeap: "Прыжок Матки"
        }
    }

    var hint: String {
        switch self {
        case .hammerCharge: "Шагните поперёк полосы тарана"
        case .hammerBays: "Отойдите от меток выхода машин"
        case .hammerFissures: "Выйдите из цепочки кругов сбоку"
        case .wardenVolley: "Уходите поперёк каждой полосы разряда"
        case .serpentLunge: "Выйдите с полосы и обойдите кислотный след"
        case .sluiceFlow: "Держитесь в просвете между потоками или уйдите за край"
        case .arachnaSpit: "Оставьте свободный проход между метками паутины"
        case .arachnaEggs: "Разбейте кладки, прежде чем появится выводок"
        case .arachnaLeap: "Покиньте круг приземления перед прыжком"
        }
    }
}

enum CryoBaselineActivity: Equatable {
    case signature, baseline, baselinePaused, baselineRecovery
}

enum CryoBaselineSelection: Equatable {
    case signature
    case move(CryoBaselineMove, turn: Int)
}

/// A v34 campaign signature stops the chassis clock. The signature clock still runs during a chassis attack.
struct CryoBaselineCycle {
    let boss: BossID
    private(set) var phase: Int
    private(set) var signatureRemaining: Double
    private(set) var baselineRemaining = 2.5
    private var turn = 0

    init(boss: BossID, phase: Int, firstSignatureDelay: Double = 1) {
        self.boss = boss
        self.phase = phase
        self.signatureRemaining = firstSignatureDelay
    }

    mutating func advance(_ dt: Double, phase: Int, active: CryoBaselineActivity?, distance: Double, enraged: Bool,
                          startAllowed: Bool) -> CryoBaselineSelection? {
        if self.phase != phase {
            self.phase = phase
            baselineRemaining = 1.4
        }
        guard active != .signature else { return nil }
        signatureRemaining = max(0, signatureRemaining - dt)
        if active == .baseline && (boss == .hammer || boss == .arachna) {
            baselineRemaining = max(0, baselineRemaining - dt)
        }
        guard active == nil, startAllowed else { return nil }
        if signatureRemaining <= 1e-8, distance <= 320 {
            signatureRemaining = MapID.cryo.bossDefinition(boss).attackCooldown
            return .signature
        }
        baselineRemaining = max(0, baselineRemaining - dt)
        guard baselineRemaining <= 1e-8 else { return nil }

        let move: CryoBaselineMove
        let cooldown: Double
        let next = turn + 1
        switch boss {
        case .serpent where distance < 380:
            (move, cooldown) = (.serpentLunge, 5)
        case .hammer:
            (move, cooldown) = ([.hammerFissures, .hammerCharge, .hammerBays][next % 3], 3.6)
        case .warden where distance < 360 * 0.81:
            (move, cooldown) = (.wardenVolley, 2.7)
        case .sluice where distance < 235:
            (move, cooldown) = (.sluiceFlow, 2.45)
        case .arachna:
            (move, cooldown) = ([.arachnaLeap, .arachnaSpit, .arachnaEggs][next % 3], 3.2)
        default:
            return nil
        }
        turn = next
        baselineRemaining = SupplementalBossCombat.cooldown(cooldown, phase: phase, enraged: enraged)
        return .move(move, turn: turn)
    }
}

enum CryoBaselineCombat {
    static func wardenPlan(from source: BattlePoint, toward target: BattlePoint, phase: Int, turn: Int,
                           bossRadius: Double) -> RustBossCombat.Plan {
        var plan = RustBossCombat.plan(.pulseVolley, from: source, toward: target, phase: phase, baseIndex: turn,
                                     chargeTravel: 0, volleyHeading: 0)
        // The visual turret port is 26 * bossSc in v34, rather than a 26-unit offset from the chassis origin.
        let shift = 26 * (1.4 * bossRadius / 36 - 1)
        for beat in plan.program.beats.indices {
            guard case .lane(let start, let end, let width) = plan.program.beats[beat][0].shape else { continue }
            let offset = (end - start).normalized() * shift
            plan.program.beats[beat][0] = SignatureMark(shape: .lane(start: start + offset, end: end + offset, width: width))
        }
        plan.program.completionCooldown = 0
        return plan
    }

    static func hammerBaySupport(phase: Int) -> EnemyKind? { phase >= 2 ? .charger : nil }

    static func hammerFissureOrigin(from source: BattlePoint, along axis: BattlePoint, bossRadius: Double) -> BattlePoint {
        let scale = 1.75 * bossRadius / 34
        return source + (axis * 14.06 - axis.perpendicular * 21) * scale - BattlePoint(x: 0, y: 42)
    }
}

struct CryoBaselineResidue {
    let shape: AttackShape
    let kind: BattleTelegraphKind
    let delay: Double
    let duration: Double
    var damageScale = 0.0
    var chill = 0.0
    var flightOrigin: BattlePoint?
}

enum CryoBaselineEffect {
    case hit(damageScale: Double, push: BattlePoint)
    case residue(CryoBaselineResidue)
    case egg(at: BattlePoint, delay: Double)
    case radial(origin: BattlePoint, offset: Double)
}

struct CryoBaselinePresentation {
    let stage: BossPoseStage
    let progress: Double
    let marks: [SignatureMark]
    let isDamageActive: Bool
    let beat: Int
    let beatCount: Int
    let title: String
    let hint: String
}

/// Source chassis attacks requiring live trajectory or an independently timed effect.
struct CryoBaselineAttack {
    private enum Stage { case wind, active, recover, complete }

    let move: CryoBaselineMove
    let phase: Int
    let recoveryDamage: Double?
    private let bossRadius: Double
    private let playerRadius = Battle.playerRadius
    private let mirror: Double
    private let initialHeading: Double
    private let serpentBoost: Double
    private let recoverySeconds: Double
    private let beatCount: Int
    private(set) var position: BattlePoint
    private(set) var heading: Double
    private(set) var lift = 0.0
    private var target: BattlePoint
    private var origin: BattlePoint
    private var stage: Stage
    private var elapsed = 0.0
    private var beat = 0
    private var emissions = 0
    private var pendingEffects: [CryoBaselineEffect] = []

    init(move: CryoBaselineMove, phase: Int, turn: Int, source: BattlePoint, target: BattlePoint,
         targetVelocity: BattlePoint, enraged: Bool, bossRadius: Double, random: () -> Double) {
        self.move = move
        self.phase = phase
        self.bossRadius = bossRadius
        self.position = source
        self.origin = source
        self.target = target
        self.initialHeading = (target - source).normalized(or: BattlePoint(x: 1, y: 0)).direction
        self.heading = initialHeading
        self.mirror = turn.isMultiple(of: 2) ? -1 : 1
        self.serpentBoost = (phase >= 3 ? 1.3 : 1) * (enraged ? 1.15 : 1)
        switch move {
        case .serpentLunge:
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.wind, 1.10, 1.30, phase == 3 ? 2 : 1)
        case .sluiceFlow:
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.wind, 1.55, 1.30, phase == 3 ? 2 : 1)
            heading = currentFlowHeading
        case .arachnaLeap:
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.wind, 1.25, 1.35, phase == 3 ? 3 : 1)
            self.target = (target + targetVelocity * 0.4).contained(in: Battle.halfArena - bossRadius)
        case .arachnaSpit:
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.active, 0, nil, 1)
            for _ in 0..<(phase >= 2 ? 5 : 3) {
                let center = target + BattlePoint(x: random() * 240 - 120, y: random() * 240 - 120)
                pendingEffects.append(.residue(CryoBaselineResidue(shape: .circle(center: center, radius: 48),
                                                                   kind: .web, delay: 0.9, duration: 7, flightOrigin: source)))
            }
        case .arachnaEggs:
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.active, 0, nil, 1)
            let count = phase >= 2 ? 6 : 4
            for slot in 0..<count {
                let angle = Double(slot) * 2 * .pi / Double(count) + random() * 0.6 - 0.3
                let center = source + BattlePoint(angle: angle) * (bossRadius * 1.6 + random() * 40)
                pendingEffects.append(.egg(at: center, delay: phase >= 2 ? 1.6 : 2.4))
            }
        default:
            // Hammer and Warden use the existing Battle runners.
            (stage, recoverySeconds, recoveryDamage, beatCount) = (.complete, 0, nil, 1)
        }
    }

    var isComplete: Bool { stage == .complete }
    var isVulnerable: Bool { stage == .recover }

    var sluicePressure: Double {
        guard move == .sluiceFlow, stage == .wind || stage == .active else { return 0 }
        let time = stage == .wind ? elapsed : windTime + elapsed
        let opening = Self.flowEase((time - windTime + 0.24) / 0.36)
        let closing = Self.flowEase((time - windTime - activeTime + 0.16) / 0.16)
        return opening * (1 - closing)
    }

    var sluiceFlowPulse: Double? {
        guard move == .sluiceFlow, stage == .wind || stage == .active else { return nil }
        guard stage == .active else { return 0 }
        let timeSincePulse = elapsed - Double(max(0, emissions - 1)) * 0.52
        return min(1, max(0, 1 - timeSincePulse / 0.17))
    }

    private static func flowEase(_ value: Double) -> Double {
        let progress = min(1, max(0, value))
        return progress < 0.5 ? 4 * progress * progress * progress : 1 - pow(-2 * progress + 2, 3) / 2
    }

    var presentation: CryoBaselinePresentation {
        let pose: BossPoseStage = stage == .wind ? .wind : stage == .active ? .active : .recover
        let duration = stage == .wind ? windTime : stage == .active ? activeTime : recoverySeconds
        let progress = duration > 0 ? min(1, elapsed / duration) : 1
        let marks: [SignatureMark]
        switch (move, stage) {
        case (.serpentLunge, .wind):
            let end = position + BattlePoint(angle: heading) * (330 * serpentBoost + bossRadius)
            marks = [SignatureMark(shape: .lane(start: position, end: end, width: bossRadius * 2))]
        case (.sluiceFlow, .wind), (.sluiceFlow, .active):
            marks = flowFootprint.map { SignatureMark(shape: $0, cue: .waterBasin) }
        case (.arachnaLeap, .wind), (.arachnaLeap, .active):
            marks = [SignatureMark(shape: .circle(center: target, radius: bossRadius * 2.1 + playerRadius * 0.5))]
        default:
            marks = []
        }
        return CryoBaselinePresentation(stage: pose, progress: progress, marks: marks,
                                        isDamageActive: move == .sluiceFlow && stage == .active,
                                        beat: beat + 1, beatCount: beatCount,
                                        title: move == .sluiceFlow && beat > 0 ? "Обратный поток" : move.title,
                                        hint: move == .sluiceFlow && beat > 0 ? "Смените сторону вместе с сухим проходом" : move.hint)
    }

    mutating func advance(_ dt: Double, player: BattlePoint, playerVelocity: BattlePoint, bossAge: Double,
                          movementScale: Double = 1, random: () -> Double = { 0.5 }) -> [CryoBaselineEffect] {
        var effects = pendingEffects
        pendingEffects.removeAll(keepingCapacity: true)
        let previous = elapsed
        elapsed += dt
        switch (move, stage) {
        case (.serpentLunge, .wind):
            let steeringTime = max(0, min(elapsed, windTime - 0.26) - previous)
            if steeringTime > 0 {
                let aim = (player - position).direction + sin(bossAge * 2.2) * 0.5
                let delta = aim - heading
                let wrapped = atan2(sin(delta), cos(delta))
                heading += min(steeringTime * 3, max(-steeringTime * 3, wrapped))
            }
            let distance = 30 * min(dt, max(0, windTime - previous)) * movementScale
            position = (position + BattlePoint(angle: heading) * distance).contained(in: Battle.halfArena - bossRadius)
            startActiveIfReady()
        case (.serpentLunge, .active):
            let old = position
            let distance = 300 * serpentBoost * min(dt, max(0, activeTime - previous)) * movementScale
            position = (position + BattlePoint(angle: heading) * distance).contained(in: Battle.halfArena - bossRadius)
            if Self.segmentDistance(from: old, to: position, target: player) < bossRadius + playerRadius - 3 {
                effects.append(.hit(damageScale: 1, push: .zero))
            }
            while phase >= 2, Double(emissions) * 0.07 <= min(elapsed, activeTime - 1e-8) {
                let crossedAt = Double(emissions) * 0.07
                let fraction = dt > 0 ? min(1, max(0, (crossedAt - previous) / dt)) : 0
                let center = old + (position - old) * fraction
                effects.append(.residue(CryoBaselineResidue(shape: .circle(center: center, radius: 14), kind: .acid,
                                                             delay: 0, duration: 3, damageScale: 0.35)))
                emissions += 1
            }
            if elapsed + 1e-8 >= activeTime {
                if advanceBeat() {
                    heading = (player - position).normalized(or: BattlePoint(angle: heading)).direction
                } else { recover() }
            }
        case (.sluiceFlow, .wind):
            startActiveIfReady()
            if stage == .active { releaseSluicePulses(at: player, into: &effects) }
        case (.sluiceFlow, .active):
            releaseSluicePulses(at: player, into: &effects)
            if elapsed + 1e-8 >= activeTime {
                if advanceBeat() { heading = currentFlowHeading }
                else { recover() }
            }
        case (.arachnaLeap, .wind):
            startActiveIfReady()
        case (.arachnaLeap, .active):
            let fraction = min(1, elapsed / activeTime)
            position = origin + (target - origin) * fraction
            lift = sin(.pi * fraction) * 95
            if elapsed + 1e-8 >= activeTime {
                if (position - player).length < bossRadius * 2.1 + playerRadius * 0.5 {
                    effects.append(.hit(damageScale: 1.4, push: .zero))
                }
                if phase >= 2 { effects.append(.radial(origin: position, offset: random() * 2 * .pi)) }
                lift = 0
                if advanceBeat() {
                    origin = position
                    target = (player + playerVelocity * 0.4).contained(in: Battle.halfArena - bossRadius)
                    heading = (target - position).normalized(or: BattlePoint(angle: heading)).direction
                } else { recover() }
            }
        case (.arachnaSpit, .active), (.arachnaEggs, .active):
            if elapsed + 1e-8 >= activeTime { stage = .complete }
        case (_, .recover):
            if elapsed + 1e-8 >= recoverySeconds { stage = .complete }
        default:
            break
        }
        return effects
    }

    private var windTime: Double {
        switch move {
        case .serpentLunge: beat == 0 ? 0.80 : 0.55
        case .sluiceFlow: [1.08, 1.00, 0.95][phase - 1]
        case .arachnaLeap: beat == 0 ? 0.55 : 0.42
        default: 0
        }
    }

    private var activeTime: Double {
        switch move {
        case .serpentLunge: 1.10
        case .sluiceFlow: Double(sluicePulseCount - 1) * 0.52 + [0.22, 0.43, 0.22][phase - 1]
        case .arachnaSpit: 0.80
        case .arachnaEggs, .arachnaLeap: 0.70
        default: 0
        }
    }

    private var sluicePulseCount: Int { phase == 3 ? 3 : 2 }

    private var currentFlowHeading: Double {
        initialHeading - mirror * (beat > 0 ? -0.4 : phase == 3 ? 0.4 : 0.32)
    }

    private var flowFootprint: [AttackShape] {
        let scale = 1.4 * bossRadius / 38
        let port = 28 * scale
        let width = max(0, port * 2 - [52.0, 44, 36][phase - 1])
        let axis = BattlePoint(angle: heading)
        return [-1.0, 1.0].map { side in
            let start = position + axis * (24 * scale) + axis.perpendicular * (side * port)
            return .lane(start: start, end: start + axis * 300, width: width)
        }
    }

    private mutating func releaseSluicePulses(at player: BattlePoint, into effects: inout [CryoBaselineEffect]) {
        while emissions < sluicePulseCount && elapsed + 1e-8 >= Double(emissions) * 0.52 {
            emissions += 1
            if flowFootprint.contains(where: { $0.contains(player) }) {
                effects.append(.hit(damageScale: 0.72, push: BattlePoint(angle: heading) * 18))
            }
        }
    }

    private mutating func startActiveIfReady() {
        let duration = windTime
        if elapsed + 1e-8 >= duration {
            elapsed = max(0, elapsed - duration)
            stage = .active
        }
    }

    private mutating func advanceBeat() -> Bool {
        guard beat + 1 < beatCount else { return false }
        elapsed = max(0, elapsed - activeTime)
        emissions = 0
        beat += 1
        stage = .wind
        return true
    }

    private mutating func recover() {
        elapsed = max(0, elapsed - activeTime)
        stage = .recover
    }

    private static func segmentDistance(from start: BattlePoint, to end: BattlePoint, target: BattlePoint) -> Double {
        let vector = end - start
        let lengthSquared = vector.dot(vector)
        guard lengthSquared > 1e-8 else { return (target - start).length }
        let fraction = min(1, max(0, (target - start).dot(vector) / lengthSquared))
        return (target - start - vector * fraction).length
    }
}

/// Webs can land after the Matriarch has started walking again. A contact with a trail consumes that trail spot.
struct CryoBaselineResidues {
    struct Contact {
        let damage: Double
        let chill: Double
    }

    private struct Entry {
        let id: Int
        let residue: CryoBaselineResidue
        let announced: Double
        let damage: Double

        var begins: Double { announced + residue.delay }
        var expires: Double { begins + residue.duration }

        func progress(at time: Double) -> Double {
            residue.delay > 0 ? min(1, max(0, (time - announced) / residue.delay)) : 1
        }
    }

    private var entries = [Entry]()

    mutating func add(_ residue: CryoBaselineResidue, at time: Double, damage: Double, id: Int) {
        entries.append(Entry(id: id, residue: residue, announced: time, damage: damage))
    }

    mutating func clearProjectileTrails() {
        entries.removeAll { $0.damage > 0 }
    }

    mutating func advance(to time: Double, player: BattlePoint, playerRadius: Double, avoidsGroundTrails: Bool = false) -> [Contact] {
        var contacts = [Contact]()
        entries.removeAll { entry in
            if time >= entry.expires { return true }
            guard !avoidsGroundTrails, time >= entry.begins, entry.damage > 0,
                  case .circle(let center, let radius) = entry.residue.shape,
                  (player - center).length < radius + playerRadius - 4 else { return false }
            contacts.append(Contact(damage: entry.damage, chill: entry.residue.chill))
            return true
        }
        return contacts
    }

    func slows(_ player: BattlePoint, at time: Double) -> Bool {
        entries.contains { $0.residue.kind == .web && time >= $0.begins && time < $0.expires && $0.residue.shape.contains(player) }
    }

    func telegraphs(at time: Double, playerRadius: Double = Battle.playerRadius) -> [TelegraphState] {
        entries.compactMap { entry in
            guard time < entry.expires, case .circle(let center, let radius) = entry.residue.shape else { return nil }
            let active = time >= entry.begins
            let progress = entry.progress(at: time)
            // Ordinary Spitter acid is a seam, not an entry here. Tunnel Eater
            // acid has its own merged renderer that already adds the contact rim.
            let shownRadius = entry.residue.kind == .acid && entry.damage > 0 ? radius + playerRadius - 4 : radius
            return TelegraphState(id: entry.id, shape: .circle(center: center.vector, radius: shownRadius), progress: progress,
                                  isActive: active, kind: entry.residue.kind)
        }
    }

    func webGlobFlights(at time: Double) -> [WebGlobFlightState] {
        entries.compactMap { entry in
            guard let origin = entry.residue.flightOrigin, time >= entry.announced, time < entry.begins,
                  case .circle(let target, _) = entry.residue.shape else { return nil }
            let progress = entry.progress(at: time)
            let position = origin + (target - origin) * progress
            return WebGlobFlightState(id: entry.id, position: position.vector, altitude: sin(progress * .pi) * 50,
                                      progress: progress)
        }
    }
}

extension Battle {
    func advanceCryoBaseline(_ attack: inout CryoBaselineAttack, at index: Int, dt: Double, playerVelocity: BattlePoint,
                             movementScale: Double, hurt: (Double) -> Bool, addResidue: (CryoBaselineResidue, Double) -> Void) {
        let actor = units[index]
        let effects = attack.advance(dt, player: position, playerVelocity: playerVelocity,
                                     bossAge: time - actor.bornAt, movementScale: movementScale, random: { self.random.next() })
        units[index].position = attack.position
        units[index].heading = attack.heading
        for effect in effects {
            switch effect {
            case .hit(let scale, let push):
                let previousHealth = health
                if hurt(actor.damage * scale), push != .zero, health > 0, health < previousHealth {
                    position = resolveWorldPosition(position + push * chassisCurrentScale,
                                                    radius: Self.playerRadius * 0.7, arenaRadius: Self.playerRadius)
                }
            case .residue(let residue):
                addResidue(residue, actor.damage * residue.damageScale)
            case .egg(let center, let delay):
                guard units.count < CampaignEncounterDirector.campaignCeiling else { continue }
                deployEnemy(.egg, at: center, allowsVariant: false)
                let egg = units.count - 1
                units[egg].egg = CryoEgg(delay: delay, hatchling: time > 540 ? .mini : .skitter, count: 3)
                units[egg].hatchAt = time + delay
            case .radial(let origin, let offset):
                for index in 0..<10 {
                    let direction = BattlePoint(angle: offset + Double(index) * 2 * .pi / 10)
                    addShot(side: .hostile, from: origin, direction: direction, speed: 120, damage: actor.damage * 0.4,
                            life: 4, radius: 6)
                }
            }
        }
    }
}
