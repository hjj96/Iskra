import Foundation

/// Authored encounters use their own clock and share the arena budget with ordinary packs.
struct CampaignEncounterDirector {
    enum Scheduled: Equatable {
        case wave(CampaignWaveEvent)
        case lieutenant(at: Double)

        var time: Double {
            switch self {
            case .wave(let event): event.time
            case .lieutenant(let at): at
            }
        }
    }

    private static let lieutenantTimes = [150.0, 450, 750, 1_050]
    static let campaignCeiling = 112
    static let operationCeiling = 96

    let mode: CampaignWaveMode
    private let schedule: [Scheduled]
    private var next = 0
    var adaptive = CampaignWaveReinforcementDirector()
    var warnings = [CampaignEncounterWarning]()
    var lieutenants = [Int: CampaignLieutenant]()

    init(map: MapID, operation: OperationID?, supplementalExpedition: Bool = false) {
        mode = operation == nil && !supplementalExpedition ? .campaign : map == .spillway ? .spillway : .standard
        var events = CampaignWaves.events(on: map, mode: mode, operation: operation != nil || supplementalExpedition)
            .map(Scheduled.wave)
        if supplementalExpedition { events += Self.lieutenantTimes.map { .lieutenant(at: $0) } }
        if let operation {
            events += Self.lieutenantTimes.map { .lieutenant(at: $0) }
            events.removeAll { $0.time >= operation.data.duration }
        }
        schedule = events.sorted { $0.time < $1.time }
    }

    mutating func due(at elapsed: Double) -> [Scheduled] {
        let start = next
        while schedule.indices.contains(next), elapsed + 1e-8 >= schedule[next].time { next += 1 }
        return Array(schedule[start..<next])
    }
}

struct CampaignEncounterWarning {
    enum Effect {
        case strike(damage: Double)
        case pod(roles: [CampaignWaveRole], rotation: Double)
        case lieutenantPulse
    }

    let id: Int
    let center: BattlePoint
    let radius: Double
    let starts: Double
    let windup: Double
    let effect: Effect
    var fired = false

    var impact: Double { starts + windup }
    var expires: Double { impact + (windup == 0 ? 0.4 : 0.18) }

    func telegraph(at time: Double) -> TelegraphState {
        let shape: TelegraphShape
        let kind: BattleTelegraphKind
        switch effect {
        case .strike:
            shape = .circle(center: center.vector, radius: radius)
            kind = .attack
        case .pod, .lieutenantPulse:
            shape = .ring(center: center.vector, inner: max(0, radius - 4), outer: radius + 4)
            kind = .support
        }
        return TelegraphState(id: id, shape: shape, progress: windup > 0 ? min(1, max(0, (time - starts) / windup)) : 1,
                             isActive: fired, kind: kind)
    }
}

struct CampaignLieutenant {
    var nextPulse: Double
    var calledReinforcements = false
    var pacing = AdaptiveFightPacing(targetDuration: 25, minimumMultiplier: 0.05)
}

extension Battle {
    var campaignEncounterTelegraphs: [TelegraphState] {
        campaignEncounters.warnings.map { $0.telegraph(at: time) }
    }

    func lieutenantDamageMultiplier(for unit: Unit, rawDamage: Double) -> Double {
        guard var lieutenant = campaignEncounters.lieutenants[unit.id] else { return 1 }
        lieutenant.pacing.recordDamage(rawDamage)
        campaignEncounters.lieutenants[unit.id] = lieutenant
        return lieutenant.pacing.multiplier
    }

    func advanceCampaignEncounters(
        on map: MapID, seconds: Double, velocity: BattlePoint, alert: Double, dps: Double,
        bossActive: Bool, allowEliteAffixes: Bool, actorCeiling: Int, authoredWave: CampaignWaveDefinition? = nil,
        hurtPlayer: (Double) -> Bool
    ) {
        units.removeAll { $0.waveRushUntil > 0 && $0.waveRushUntil <= time && $0.health > 0 }
        resolveCampaignEncounterWarnings(actorCeiling: actorCeiling, hurtPlayer: hurtPlayer)
        let scheduled = campaignEncounters.due(at: time)
        let extras = campaignEncounters.adaptive.advance(elapsed: time, seconds: seconds, alert: alert, bossActive: bossActive,
                                                        random: { self.random.next() })
        advanceLieutenants(seconds: seconds, dps: dps, actorCeiling: actorCeiling)
        guard !scheduled.isEmpty || !extras.isEmpty else { return }
        let wave = authoredWave ?? CampaignWaves.wave(on: map, minute: CampaignWaves.minute(time), mode: campaignEncounters.mode)
        for encounter in scheduled {
            switch encounter {
            case .wave(let event): deployCampaignWaveEvent(event, bossActive: bossActive, actorCeiling: actorCeiling)
            case .lieutenant: deployLieutenant(from: wave, alert: alert, dps: dps, actorCeiling: actorCeiling)
            }
        }
        for reinforcement in extras {
            switch reinforcement {
            case .elite:
                guard encounterRoom(under: actorCeiling) > 0 else { continue }
                let role = encounterChoice(wave.eliteRoles)
                let affix = allowEliteAffixes ? encounterChoice(CampaignEliteAffix.allCases) : nil
                let site = spawnPoint(angle: random.between(0, 2 * .pi))
                deployEnemy(role.kind, at: site, elite: CampaignEliteSpawn(kind: role.kind, affix: affix))
            case .strike(let count):
                let damage = 12 + time / 60 * 1.6
                let target = position + velocity * 0.8
                for index in 0..<count {
                    let angle = random.between(0, 2 * .pi)
                    let radius = index == 0 ? 0 : random.between(40, 150)
                    let center = target + BattlePoint(angle: angle) * radius
                    campaignEncounters.warnings.append(CampaignEncounterWarning(
                        id: issueID(), center: center, radius: 58, starts: time, windup: 1.3 + Double(index) * 0.12,
                        effect: .strike(damage: damage)))
                }
            case .dropPod(let count, let radius):
                let eligible = wave.pool.map(\.role).filter { $0 != .kami }
                let candidates = eligible.isEmpty ? [.bug] : eligible
                let angle = random.between(0, 2 * .pi)
                let roles = (0..<count).map { _ in encounterChoice(candidates) }
                campaignEncounters.warnings.append(CampaignEncounterWarning(
                    id: issueID(), center: position, radius: radius, starts: time, windup: 0.8,
                    effect: .pod(roles: roles, rotation: angle)))
            }
        }
    }

    private func deployCampaignWaveEvent(_ event: CampaignWaveEvent, bossActive: Bool, actorCeiling: Int) {
        let room = encounterRoom(under: actorCeiling)
        switch event {
        case .formation(let at, let members):
            guard !bossActive, time - at < 1 else { return }
            let limit = Self.halfArena - 24
            // Reflect the approach from an arena edge so the formation doesn't spawn on top of the pilot.
            let eastSign = members.allSatisfy { abs(position.x + $0.east) <= limit } ? 1.0 : -1.0
            let northSign = members.allSatisfy { abs(position.y + $0.north) <= limit } ? 1.0 : -1.0
            for member in members.prefix(room) {
                let offset = BattlePoint(x: member.east * eastSign, y: member.north * northSign)
                deployEnemy(member.role.kind, at: position + offset, allowsVariant: false)
                if let delay = member.firstAttackDelay, let index = units.indices.last {
                    units[index].shotCooldown = delay
                }
            }
        case .ring(_, let role, let count):
            let members = min(room, count)
            for index in 0..<members {
                let direction = BattlePoint(angle: Double(index) * 2 * .pi / Double(members))
                deployEnemy(role.kind, at: position + direction * 295)
            }
        case .rush(_, let role, let count):
            let direction = BattlePoint(angle: random.between(0, 2 * .pi))
            let center = position - direction * 420
            for _ in 0..<min(room, count) {
                let offset = direction.perpendicular * random.between(-160, 160) - direction * random.between(0, 260)
                deployEnemy(role.kind, at: center + offset)
                if let index = units.indices.last {
                    units[index].waveRushDirection = direction
                    units[index].waveRushUntil = time + 9
                }
            }
        case .airRaid(_, let pairSize, let passes):
            let pairsPerSide = pairSize ?? 2
            guard orbitRaid == nil, room >= 1 + pairsPerSide * 2 else { return }
            let angle = (random.next() < 0.5 ? 0 : Double.pi) + random.between(-0.34, 0.34)
            let direction = BattlePoint(angle: angle)
            startOrbitRaid(from: position - direction * 360, direction: direction, passes: passes ?? 2,
                           pairsPerSide: pairsPerSide, introDuration: 1.25, actorCeiling: actorCeiling)
        }
    }

    private func resolveCampaignEncounterWarnings(actorCeiling: Int, hurtPlayer: (Double) -> Bool) {
        for index in campaignEncounters.warnings.indices where !campaignEncounters.warnings[index].fired {
            let warning = campaignEncounters.warnings[index]
            guard time + 1e-8 >= warning.impact else { continue }
            campaignEncounters.warnings[index].fired = true
            switch warning.effect {
            case .strike(let damage):
                if (position - warning.center).length < warning.radius + Self.playerRadius * 0.5 {
                    _ = hurtPlayer(damage)
                }
            case .pod(let roles, let rotation):
                let count = min(roles.count, encounterRoom(under: actorCeiling))
                for index in 0..<count {
                    let direction = BattlePoint(angle: rotation + Double(index) * 2 * .pi / Double(count))
                    deployEnemy(roles[index].kind, at: warning.center + direction * warning.radius)
                }
            case .lieutenantPulse:
                break
            }
        }
        campaignEncounters.warnings.removeAll { time >= $0.expires }
    }

    private func deployLieutenant(from wave: CampaignWaveDefinition, alert: Double, dps: Double, actorCeiling: Int) {
        guard encounterRoom(under: actorCeiling) > 0 else { return }
        let heavy: Set<CampaignWaveRole> = [.tank, .charger, .gunner, .shielder, .spitter, .eater]
        let eligible = wave.pool.map(\.role).filter { heavy.contains($0) }
        let role = encounterChoice(eligible.isEmpty ? [.tank, .charger] : eligible)
        let affix = encounterChoice(CampaignEliteAffix.allCases)
        let elite = CampaignEliteSpawn(kind: role.kind, affix: affix, isLieutenant: true,
                                       weakLieutenantDPS: alert < 1.05 ? dps : nil)
        let direction = BattlePoint(angle: random.between(0, 2 * .pi))
        deployEnemy(role.kind, at: position + direction * 240, elite: elite)
        if let actor = units.last, actor.fieldElite?.isLieutenant == true {
            campaignEncounters.lieutenants[actor.id] = CampaignLieutenant(nextPulse: time + 3)
        }
    }

    private func advanceLieutenants(seconds: Double, dps: Double, actorCeiling: Int) {
        guard !campaignEncounters.lieutenants.isEmpty else { return }
        let active = units.filter { $0.health > 0 && $0.fieldElite?.isLieutenant == true }
        var advanced = [Int: CampaignLieutenant]()
        for unit in active {
            guard var lieutenant = campaignEncounters.lieutenants[unit.id] else { continue }
            lieutenant.pacing.advance(seconds, health: unit.health, maxHealth: unit.maxHealth, baselineDPS: dps)
            if time + 1e-8 >= lieutenant.nextPulse, (unit.position - position).length < 360 {
                lieutenant.nextPulse = time + 4.2
                let rotation = random.between(0, 2 * .pi)
                for index in 0..<14 {
                    let direction = BattlePoint(angle: rotation + Double(index) * 2 * .pi / 14)
                    addShot(side: .hostile, from: unit.position, direction: direction, speed: 125,
                            damage: unit.damage * 0.45, life: 4, radius: 6, hostileVisual: .lieutenantShell)
                }
                campaignEncounters.warnings.append(CampaignEncounterWarning(
                    id: issueID(), center: unit.position, radius: unit.radius * 3, starts: time,
                    windup: 0, effect: .lieutenantPulse, fired: true))
            }
            if !lieutenant.calledReinforcements, unit.healthFraction < 0.5 {
                let count = min(6, encounterRoom(under: actorCeiling))
                for index in 0..<count {
                    let direction = BattlePoint(angle: Double(index) * 2 * .pi / Double(count))
                    deployEnemy(encounterChoice([EnemyKind.skitter, .mini, .swarm]),
                                at: unit.position + direction * (unit.radius * 2))
                }
                lieutenant.calledReinforcements = true
            }
            advanced[unit.id] = lieutenant
        }
        campaignEncounters.lieutenants = advanced
    }

    private func encounterRoom(under ceiling: Int) -> Int {
        max(0, ceiling - units.lazy.filter { !$0.isFieldCache && $0.boss == nil && $0.health > 0 }.count)
    }

    private func encounterChoice<T>(_ candidates: [T]) -> T {
        candidates[CampaignWaves.integer(in: 0...(candidates.count - 1), roll: random.next())]
    }
}
