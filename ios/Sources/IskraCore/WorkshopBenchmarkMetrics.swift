public enum WorkshopBenchmarkOutcome: String, Equatable, Sendable {
    case complete, timeout, defeat, withdrawn
}

public struct WorkshopBenchmarkMetrics: Equatable, Sendable {
    public let scenario: WorkshopPracticeScenario
    public let seed: UInt64
    public let outcome: WorkshopBenchmarkOutcome
    public let seconds: Double
    public let hits: Int
    public let damage: Double
    public let hpLost: Double
    public let controlTime: Double
    public let kills: Int
    public let openingsUsed: Int
    public let openingsSeen: Int
    public let interceptions: Int?
    public internal(set) var friendChallengeRules: Int? = nil
}

struct WorkshopBenchmarkRecorder {
    let scenario: WorkshopPracticeScenario
    let seed: UInt64
    private let friendChallengeRules: Int?
    private var hits = 0
    private var damage = 0.0
    private var hpLost = 0.0
    private var controlTime = 0.0
    private var destroyed = Set<Int>()
    private var openingsUsed = 0
    private var openingsSeen = 0
    private var activeOpenings: [Int: Bool] = [:]
    private var interceptions = 0

    init(scenario: WorkshopPracticeScenario, seed: UInt64, friendChallengeRules: Int? = nil) {
        self.scenario = scenario
        self.seed = seed
        self.friendChallengeRules = friendChallengeRules
    }

    mutating func recordHit(_ realizedDamage: Double, boss: Int?, opening: Bool) {
        guard realizedDamage > 0 else { return }
        hits += 1
        damage += realizedDamage
        guard let boss else { return }
        observeOpening(for: boss, open: opening)
        if activeOpenings[boss] == false {
            activeOpenings[boss] = true
            openingsUsed += 1
        }
    }

    mutating func recordKill(_ actor: Int) { destroyed.insert(actor) }
    mutating func recordLoss(_ amount: Double) { hpLost += max(0, amount) }
    mutating func recordInterception() { interceptions += 1 }

    mutating func observeOpening(for boss: Int, open: Bool) {
        if open {
            guard activeOpenings[boss] == nil else { return }
            activeOpenings[boss] = false
            openingsSeen += 1
        } else {
            activeOpenings.removeValue(forKey: boss)
        }
    }

    mutating func recordControl(_ dt: Double, elapsed: Double) {
        controlTime = min(scenario.duration, elapsed, controlTime + dt)
    }

    func receipt(for phase: BattlePhase, elapsed: Double) -> WorkshopBenchmarkMetrics? {
        let ended = elapsed + 1e-8 >= scenario.duration
        let outcome: WorkshopBenchmarkOutcome
        switch phase {
        case .victory: outcome = .complete
        case .defeated: outcome = .defeat
        case .withdrawn: outcome = ended ? .timeout : .withdrawn
        case .playing, .choosingUpgrade: return nil
        }
        let seconds = outcome == .timeout ? scenario.duration : min(scenario.duration, elapsed)
        return WorkshopBenchmarkMetrics(scenario: scenario, seed: seed, outcome: outcome, seconds: seconds,
                                        hits: hits, damage: damage, hpLost: hpLost, controlTime: min(seconds, controlTime),
                                        kills: destroyed.count, openingsUsed: openingsUsed, openingsSeen: openingsSeen,
                                        interceptions: scenario == .crossfire || interceptions > 0 ? interceptions : nil,
                                        friendChallengeRules: friendChallengeRules)
    }
}

extension Unit {
    var countsAsWorkshopTarget: Bool {
        !isFieldCache && serpentJoint == nil && kind != .coreNode && kind != .egg
    }
}

extension Battle {
    func workshopHasControlledTarget(fieldFrozen: Bool) -> Bool {
        if hasActiveHackedUnit { return true }
        let magnetized = airliftedMagnetUnits.union(armory.weapons[.magnet]?.held ?? [])
        let slowsTime = prototypeEnemyMovementMultiplier < 1
        let slowFields = chassisCombat.fields.filter { $0.behavior == .slow && $0.slow > 0 && $0.age < $0.duration }
        return units.contains { unit in
            guard unit.health > 0, unit.phaseUntil <= time, unit.countsAsWorkshopTarget else { return false }
            let insideSlowField = unit.kind?.isAirborne != true
                && (unit.boss != nil || unit.speed > 0)
                && slowFields.contains { (unit.position - $0.center).length <= $0.radius }
            if slowsTime || magnetized.contains(unit.id) || insideSlowField || (unit.chilledUntil > time && unit.slow > 0) {
                return true
            }
            return unit.boss == nil && (fieldFrozen || unit.freezeUntil > time || unit.stun > 0 || isChassisBaiting(unit))
        }
    }
}
