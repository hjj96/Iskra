import Foundation

/// Tracks damage before the encounter's adaptive armor, in simulation time.
struct AdaptiveFightPacing: Sendable {
    let targetDuration: Double
    let minimumMultiplier: Double
    private(set) var elapsed = 0.0
    private(set) var multiplier = 1.0
    private var recordedDamage = 0.0
    private var recentDPS: Double?

    init(targetDuration: Double, minimumMultiplier: Double = 0.02) {
        self.targetDuration = targetDuration
        self.minimumMultiplier = minimumMultiplier
    }

    mutating func recordDamage(_ rawDamage: Double) {
        guard rawDamage.isFinite, rawDamage > 0 else { return }
        recordedDamage += rawDamage
    }

    mutating func advance(_ dt: Double, health: Double, maxHealth: Double, baselineDPS: Double) {
        guard dt > 0, health > 0, maxHealth > 0 else { return }
        elapsed += dt
        let instantaneous = recordedDamage / max(dt, 0.0001)
        recordedDamage = 0
        let needed = health / max(3, targetDuration - elapsed)
        let previous = recentDPS ?? max(needed, baselineDPS)
        let observed = previous + (instantaneous - previous) * min(1, dt / 1.5)
        recentDPS = observed

        let lost = 1 - health / maxHealth
        let target = min(1, (elapsed + 3) / targetDuration)
        let correction = max(0.25, min(4, target / max(lost, 0.01)))
        let proposed = needed / max(observed, 0.001) * correction * correction
        let ceiling = 4 + 4 * max(0, min(1, elapsed / targetDuration - 1))
        let fatigue = max(0, min(1, (elapsed / targetDuration - 0.3) / 0.7))
        let adjusted = proposed > 1 ? 1 + (min(ceiling, proposed) - 1) * fatigue : proposed
        multiplier = max(minimumMultiplier, min(ceiling, adjusted))
    }

    static func bossDuration(_ boss: BossID, encounterIndex: Int) -> Double {
        let duration: Double = switch boss {
        case .hammer: 55
        case .hive, .warden: 65
        case .serpent: 75
        case .reaper: 60
        case .arachna: 70
        case .sluice: 69
        case .dockkeeper: 68
        case .core: 140
        case .twins, .breaker: 60
        }
        let schedule = [0.64, 0.73, 0.82, 0.9, 1]
        return duration * schedule[max(0, min(encounterIndex, schedule.count - 1))] * (boss == .core ? 1 : 0.9)
    }
}
