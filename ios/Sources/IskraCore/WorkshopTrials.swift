import Foundation

public enum WorkshopComparisonSide: String, CaseIterable, Hashable, Sendable {
    case a = "A", b = "B"
}

public struct WorkshopComparisonAttempt: Hashable, Sendable {
    public let side: WorkshopComparisonSide
    public let scenario: WorkshopPracticeScenario
    public var seed: UInt64 { scenario.seed }
    let snapshotID: UUID
}

public struct WorkshopComparisonRun: Sendable {
    public let build: WorkshopBlueprint
    public let attempt: WorkshopComparisonAttempt
}

/// A temporary fit for looking at one module in an existing Workshop benchmark.
public struct WorkshopModulePractice: Sendable {
    public enum Subject: Equatable, Sendable {
        case weapon(EquippedWeapon)
        case chassis(ChassisModule)
    }

    public let robot: RobotID
    public let subject: Subject
    public let loadout: RobotLoadout
    public let chassis: ChassisBuild
    public let scenario: WorkshopPracticeScenario

    public init?(robot: RobotID, weapon: EquippedWeapon) {
        guard let loadout = RobotLoadout(weapons: [weapon]) else { return nil }
        self.robot = robot
        subject = .weapon(weapon)
        self.loadout = loadout
        chassis = ChassisBuild(robot: robot).forWorkshop()
        scenario = switch weapon.weapon {
        case .missiles: .air
        case .rail, .cannon, .beltgun: .target
        case .deflector: .crossfire
        default: .swarm
        }
    }

    public init(robot: RobotID, module: ChassisModule) {
        self.robot = robot
        subject = .chassis(module)
        var fitted = ChassisBuild(robot: robot).forWorkshop()
        fitted.fit(module)
        chassis = fitted
        scenario = switch (module.part, module.branch) {
        case (.head, .c), (.arms, .a), (.arms, .b): .target
        case (.core, .a), (.core, .b), (.core, .e): .crossfire
        default: .swarm
        }

        // Stat bonuses and kill-triggered abilities need a way to hit enemies.
        // Self-contained abilities can run without a competing effect.
        var support = RobotLoadout()
        if !Self.selfContained.contains(where: { fitted.parameters(for: $0) != nil }) {
            support.equip(.blaster)
        }
        loadout = support
    }

    private static let selfContained: [ChassisMechanic] = [
        .bastion, .phoenix, .stabilizer, .tracks, .spiderSting, .turbineReversal, .interrupt,
        .miniGuns, .shove, .visor, .hacker, .repulsorDash, .slowField, .decoy, .cryoField,
        .radiator, .mineLayer, .grenade, .pulseBank, .passiveHalo, .phaseBlink
    ]
}

public struct WorkshopComparison: Sendable {
    private struct Entry: Sendable {
        let identity = UUID()
        var build: WorkshopBlueprint
    }

    public var scenario: WorkshopPracticeScenario
    private var entries: [WorkshopComparisonSide: Entry] = [:]
    private var outcomes: [WorkshopComparisonAttempt: BattleResult] = [:]

    public init(scenario: WorkshopPracticeScenario = .swarm) { self.scenario = scenario }

    public mutating func select(_ blueprint: WorkshopBlueprint, for side: WorkshopComparisonSide) {
        if var previous = entries[side], previous.build.robot == blueprint.robot,
           previous.build.loadout == blueprint.loadout, previous.build.chassis == blueprint.chassis {
            previous.build = blueprint
            entries[side] = previous
            return
        }
        entries[side] = Entry(build: blueprint)
        outcomes = outcomes.filter { $0.key.side != side }
    }

    public func run(_ side: WorkshopComparisonSide) -> WorkshopComparisonRun? {
        guard let entry = entries[side] else { return nil }
        return WorkshopComparisonRun(
            build: entry.build,
            attempt: WorkshopComparisonAttempt(side: side, scenario: scenario, snapshotID: entry.identity)
        )
    }

    public func result(_ side: WorkshopComparisonSide) -> BattleResult? {
        run(side).flatMap { outcomes[$0.attempt] }
    }

    public mutating func record(_ result: BattleResult, for attempt: WorkshopComparisonAttempt) {
        guard result.operation == nil, result.abilityTrial == nil, result.supplementalArena == nil, result.supplementalExpedition == nil,
              let metrics = result.workshopBenchmarkMetrics, metrics.scenario == attempt.scenario, metrics.seed == attempt.seed,
              let entry = entries[attempt.side], entry.identity == attempt.snapshotID,
              entry.build.robot == result.robot, result.map == attempt.scenario.map else { return }
        outcomes[attempt] = result
    }
}

// The v34 Workshop benchmark definitions and formations come from data.js
// and workshop-progression.js. They run outside the campaign economy.
public enum WorkshopPracticeScenario: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case swarm, air, target, boss, crossfire, twins, breaker

    public var id: Self { self }
    public static let bossDuels: [Self] = [.twins, .breaker]

    public var duelBoss: BossID? {
        switch self {
        case .twins: .twins
        case .breaker: .breaker
        default: nil
        }
    }

    public var map: MapID {
        switch self {
        case .swarm, .target, .boss, .breaker: .rust
        case .air: .orbit
        case .crossfire, .twins: .neon
        }
    }

    public var displayName: String {
        switch self {
        case .swarm: "Плотная стая"
        case .air: "Воздушный налёт"
        case .target: "Подвижная цель"
        case .boss: "Фаза Молота"
        case .crossfire: "Перекрёстный огонь"
        case .twins: BossID.twins.data.name
        case .breaker: BossID.breaker.data.name
        }
    }

    public var summary: String {
        switch self {
        case .swarm: "Четыре группы Роя заходят с разных сторон."
        case .air: "Два звена тарелок и дронов. Сбейте ведущих или выдержите заходы."
        case .target: "Прочный броневик движется по овальной траектории."
        case .boss: "Начните со второй фазы, уйдите от двух таранов и ответьте по приводу."
        case .crossfire: "Отразите иглы стрелков спереди. Следите за вторым углом обстрела."
        case .twins: "Жар накрывает веером огня, Иней замедляет узким лучом. После залпов открываются приводы."
        case .breaker: "После удара первой руки бейте по открытому приводу и следите за второй рукой."
        }
    }

    public var duration: Double {
        switch self {
        case .swarm, .air: 45
        case .target: 40
        case .boss: 55
        case .crossfire: 30
        case .twins, .breaker: 60
        }
    }

    public var seed: UInt64 {
        switch self {
        case .swarm: 0x8c06a181
        case .air: 0x45ea961b
        case .target: 0x628c892f
        case .boss: 0x9733cdd5
        case .crossfire: 0x943de7ad
        case .twins: 0x5457494e
        case .breaker: 0x42524541
        }
    }

    public static let halfWidth: Double = 320
    public static let halfHeight: Double = 280

    fileprivate var waves: [WorkshopWave] {
        switch self {
        case .swarm:
            [WorkshopWave(0, .rows([row(.skitter, 7, -152, -60, 0, 20), row(.brute, 2, -184, -16, 0, 34)])),
             WorkshopWave(9, .rows([row(.skitter, 8, 151, -70, 0, 20), row(.gunner, 2, 187, -17, 0, 34)])),
             WorkshopWave(18, .rows([row(.skitter, 8, -70, -158, 20, 0), row(.charger, 2, -24, -192, 48, 0)])),
             WorkshopWave(30, .rows([row(.skitter, 8, -70, 135, 20, 0), row(.brute, 3, -36, 174, 36, 0)]))]
        case .air:
            [WorkshopWave(0, .raid(start: BattlePoint(x: -310, y: -12), direction: BattlePoint(x: 1, y: 0), pairs: 1)),
             WorkshopWave(17, .raid(start: BattlePoint(x: 310, y: 18), direction: BattlePoint(x: -1, y: 0), pairs: 2))]
        case .target:
            [WorkshopWave(0, .target(BattlePoint(x: 138, y: 52)))]
        case .boss:
            [WorkshopWave(0, .hammer(BattlePoint(x: 138, y: 25)))]
        case .crossfire:
            [WorkshopWave(0, .rows([row(.gunner, 1, 0, 164, 0, 0)])),
             WorkshopWave(7, .rows([row(.gunner, 2, -136, 147, 272, 0)])),
             WorkshopWave(17, .rows([row(.gunner, 2, 2, 160, -38, -320)]))]
        case .twins:
            [WorkshopWave(0, .duel(.twins, at: BattlePoint(x: -77, y: 111), partner: BattlePoint(x: 77, y: 112)))]
        case .breaker:
            [WorkshopWave(0, .duel(.breaker, at: BattlePoint(x: 0, y: 126), partner: nil))]
        }
    }

    private func row(_ kind: EnemyKind, _ count: Int, _ x: Double, _ y: Double, _ dx: Double, _ dy: Double) -> WorkshopRow {
        WorkshopRow(kind: kind, count: count, origin: BattlePoint(x: x, y: y), step: BattlePoint(x: dx, y: dy))
    }
}

private struct WorkshopRow {
    let kind: EnemyKind
    let count: Int
    let origin: BattlePoint
    let step: BattlePoint

    var health: Double {
        switch kind {
        case .skitter: 22
        case .brute: 94
        default: 56
        }
    }
}

private struct WorkshopWave {
    enum Formation {
        case rows([WorkshopRow])
        case raid(start: BattlePoint, direction: BattlePoint, pairs: Int)
        case target(BattlePoint)
        case hammer(BattlePoint)
        case duel(BossID, at: BattlePoint, partner: BattlePoint?)
        case abilityActors([WorkshopAbilityActor])
    }

    let at: Double
    let formation: Formation

    init(_ at: Double, _ formation: Formation) {
        self.at = at
        self.formation = formation
    }
}

struct WorkshopTrialDirector {
    let duration: Double
    let abilityTrial: WorkshopAbilityTrial?
    let friendChallengeRules: Int?
    private let seed: UInt64
    private let waves: [WorkshopWave]
    var benchmark: WorkshopBenchmarkRecorder?
    private var nextIndex = 0
    private var demonstratedAbility = false
    private var provenSlots = Set<MountSlot>()
    private var discharged = false
    private var deployedAt = 0.0
    private var nextAfterClear: Double?
    private var lastBarrageBlast: (id: Int, time: Double)?
    var movingTarget: Int?

    init(scenario: WorkshopPracticeScenario, seed: UInt64, friendChallengeRules: Int? = nil) {
        duration = scenario.duration
        abilityTrial = nil
        self.friendChallengeRules = friendChallengeRules
        self.seed = seed
        self.waves = scenario.waves
        benchmark = WorkshopBenchmarkRecorder(scenario: scenario, seed: seed, friendChallengeRules: friendChallengeRules)
    }

    init(abilityTrial: WorkshopAbilityTrial) {
        duration = abilityTrial.duration
        self.abilityTrial = abilityTrial
        friendChallengeRules = nil
        seed = abilityTrial.seed
        if abilityTrial.isBattery {
            waves = [0.0, 2.55, 5.2, 8.0, 11.0, 14.0, 17.1, 20.25].enumerated().map { index, at in
                let enemies = index == 0 ? abilityTrial.actors : abilityTrial.batteryWave(index)
                return WorkshopWave(at, .abilityActors(enemies))
            }
        } else {
            waves = abilityTrial == .projectileGuard ? WorkshopPracticeScenario.crossfire.waves
                : [WorkshopWave(0, .abilityActors(abilityTrial.actors))]
        }
    }

    var deployedAllWaves: Bool { nextIndex == waves.count }

    var abilityResult: WorkshopAbilityTrialResult? {
        abilityTrial.map { WorkshopAbilityTrialResult(trial: $0, didDemonstrate: demonstratedAbility) }
    }

    mutating func recordAbility(_ trial: WorkshopAbilityTrial) {
        if abilityTrial == trial { demonstratedAbility = true }
    }

    mutating func recordBattery(_ events: [WeaponEffectState]) {
        guard !demonstratedAbility, let trial = abilityTrial, trial.isBattery else { return }
        let tools = trial.blueprint.loadout
        for event in events where tools[event.slot]?.weapon == event.weapon {
            switch (trial, event.kind) {
            case (.fireworks, .blast), (.pairedFlame, .beam), (.cyclone, .shot), (.twinVolt, .shot), (.prism, .shot):
                provenSlots.insert(event.slot)
            case (.twinVolt, .arc):
                discharged = true
            default: break
            }
        }
        demonstratedAbility = provenSlots.count == tools.weapons.count && (trial != .twinVolt || discharged)
    }

    mutating func recordBarrageBlast(id: Int, time: Double) {
        if let prior = lastBarrageBlast {
            guard id > prior.id else { return }
            if time - prior.time <= 0.6 { recordAbility(.grenade) }
        }
        lastBarrageBlast = (id, time)
    }

    fileprivate mutating func dueWave(at time: Double, clear: Bool) -> (formation: WorkshopWave.Formation, seed: UInt64)? {
        guard waves.indices.contains(nextIndex) else { return nil }
        let wave = waves[nextIndex]
        if abilityTrial?.isBattery == true, nextIndex > 0 {
            // Reserve a short beat for the last impact. Slower clears must
            // still see every flank, hence a deadline for the next arrival.
            if clear, nextAfterClear == nil { nextAfterClear = time + 0.54 }
            let deadline = deployedAt + wave.at - waves[nextIndex - 1].at
            guard time + 1e-8 >= min(deadline, nextAfterClear ?? .infinity) else { return nil }
        } else if time + 1e-8 < wave.at { return nil }
        nextAfterClear = nil
        deployedAt = time
        nextIndex += 1
        let salt = UInt32(truncatingIfNeeded: nextIndex) &* 0x9e3779b9
        return (wave.formation, UInt64(UInt32(truncatingIfNeeded: seed) ^ salt))
    }
}

extension Battle {
    func configureWorkshopAbility(_ trial: WorkshopAbilityTrial) {
        workshopTrial = WorkshopTrialDirector(abilityTrial: trial)
        for (index, mount) in trial.blueprint.loadout.weapons.enumerated() {
            var state = MountedWeaponRuntime(evolution: mount.evolution)
            state.cooldown = 0.2 + Double(index) * 0.095
            armory.weapons[mount.slot] = state
        }
        deployWorkshopWaves()
    }

    func observeWorkshopAbilityEffects() {
        switch workshopTrial?.abilityTrial {
        case .pairedFlame, .cyclone, .fireworks, .prism, .twinVolt:
            workshopTrial?.recordBattery(armory.effects)
        case .grenade:
            for effect in armory.effects where effect.weapon == .grenadeLauncher && effect.evolution == .barrage && effect.kind == .blast {
                workshopTrial?.recordBarrageBlast(id: effect.id, time: time)
            }
        case .projectileGuard:
            if armory.effects.contains(where: { $0.weapon == .deflector && $0.kind == .shield }) {
                workshopTrial?.recordAbility(.projectileGuard)
            }
        default: break
        }
    }

    func recordWorkshopAbility(_ trial: WorkshopAbilityTrial) {
        workshopTrial?.recordAbility(trial)
    }

    func deployWorkshopWaves() {
        while let wave = workshopTrial?.dueWave(at: time, clear: units.isEmpty) {
            let prior = random
            random = BattleRandom(seed: wave.seed)
            switch wave.formation {
            case .rows(let rows):
                for row in rows {
                    for index in 0..<row.count {
                        deployWorkshopEnemy(row.kind, at: row.origin + row.step * Double(index), health: row.health,
                                            shotCooldown: 0.9 + Double(index) * 0.15)
                    }
                }
            case .raid(let start, let direction, let pairs):
                deployWorkshopRaid(start: start, direction: direction, pairs: pairs)
            case .target(let point):
                deployWorkshopEnemy(.brute, at: point, health: 10_000, shotCooldown: 0.9)
                workshopTrial?.movingTarget = units.last?.id
            case .hammer(let point):
                let model = MapID.rust.bossDefinition(.hammer)
                let scale = workshopTrial?.friendChallengeRules == nil ? 1 : WorkshopFriendChallenge.bossHealthScale
                units.append(Unit(id: issueID(), kind: nil, boss: .hammer, maxHealth: 3_600 * scale,
                                  speed: model.moveSpeed, radius: model.radius, damage: model.contactDamage,
                                  position: point, health: 1_980 * scale, shotCooldown: 0))
                nextBossAttack = time + 0.42
            case .duel(let boss, let point, let partner):
                let model = boss.data
                let leaderID = issueID()
                units.append(Unit(id: leaderID, kind: nil, boss: boss, maxHealth: model.maxHealth,
                                  speed: model.moveSpeed, radius: model.radius, damage: model.contactDamage,
                                  position: point, heading: (position - point).direction,
                                  health: model.maxHealth, shotCooldown: 0))
                if let partner {
                    var wing = Unit(id: issueID(), kind: nil, boss: nil, maxHealth: model.maxHealth,
                                    speed: model.moveSpeed, radius: model.radius, damage: model.contactDamage,
                                    position: partner, heading: (position - partner).direction,
                                    health: model.maxHealth, shotCooldown: 0)
                    wing.workshopPartnerOf = leaderID
                    units.append(wing)
                }
                nextBossAttack = time + 0.65
            case .abilityActors(let actors):
                for actor in actors {
                    let cooldown = actor.kind == .gunner ? random.between(1, 2.5) : 1
                    var point = actor.position
                    if workshopTrial?.abilityTrial?.isBattery == true {
                        let edge = Battle.halfArena - actor.kind.data.radius - 6
                        // A player can dash far from the origin. Turn a flank
                        // inward at a wall, preserving distance to the player.
                        if abs(position.x + point.x) > edge { point.x = -point.x }
                        if abs(position.y + point.y) > edge { point.y = -point.y }
                        point = position + point
                    }
                    deployWorkshopEnemy(actor.kind, at: point, health: actor.kind.data.maxHealth, shotCooldown: cooldown)
                    if actor.beginsCharging, let index = units.indices.last {
                        let heading = (position - actor.position).direction
                        units[index].heading = heading
                        units[index].charge = ChargerAttack(started: time - 0.08, heading: heading)
                        awaitChassis(.interrupt, after: 0.32)
                    }
                }
            }
            random = prior
        }
    }

    private func deployWorkshopEnemy(_ kind: EnemyKind, at point: BattlePoint, health: Double, shotCooldown: Double) {
        let model = kind.data
        units.append(Unit(id: issueID(), kind: kind, boss: nil, maxHealth: health,
                          speed: model.moveSpeed, radius: model.radius, damage: model.contactDamage,
                          position: point, health: health, shotCooldown: shotCooldown))
    }

    private func deployWorkshopRaid(start: BattlePoint, direction: BattlePoint, pairs: Int) {
        if let prior = orbitRaid {
            let remaining = Set(prior.pilots.map(\.id)).union([prior.leader])
            units.removeAll { remaining.contains($0.id) }
        }
        deployWorkshopEnemy(.saucer, at: start, health: 270, shotCooldown: 0.9)
        guard let leader = units.last?.id else { return }
        let distances: [Double] = pairs == 1 ? [18] : [18, 41]
        var wingmates = [OrbitRaid.Pilot]()
        for side in [-1.0, 1.0] {
            for tail in distances {
                let point = start + direction.perpendicular * (side * 82) - direction * tail
                deployWorkshopEnemy(.drone, at: point, health: 54, shotCooldown: 0.9)
                if let id = units.last?.id { wingmates.append(OrbitRaid.Pilot(id: id, side: side, tail: tail)) }
            }
        }
        var raid = OrbitRaid(leader: leader, pilots: wingmates, maxPasses: 2, heading: direction)
        raid.limit = 1.25
        orbitRaid = raid
    }

    // The test target follows the authored ellipse without responding to the pilot.
    func advanceWorkshopTarget(at index: Int, dt: Double) -> Bool {
        guard units[index].id == workshopTrial?.movingTarget else { return false }
        guard time >= units[index].freezeUntil, units[index].stun <= 0 else { return true }
        let angle = max(0, time - 0.4) * 0.84
        let target = BattlePoint(x: 138 * cos(angle), y: 52 + 90 * sin(angle))
        let delta = target - units[index].position
        let stride = min(5, 145 / max(1, delta.length)) * prototypeEnemyMovementMultiplier * dt
        units[index].position = units[index].position + delta * stride
        if delta.length > 1 { units[index].heading = delta.direction }
        return true
    }
}
