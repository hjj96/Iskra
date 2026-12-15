import Foundation

/// Derive every timer from the same simulation snapshot as the encounter.
/// Never run a second wall clock for the header or a boss introduction.
public struct CombatReadout: Equatable, Sendable {
    public enum Clock: Equatable, Sendable {
        case elapsed, remaining, evacuation
    }
    public enum Focus: Equatable, Sendable {
        case installation, boss, field
    }

    public let clock: Clock
    public let seconds: Double
    public let bossCount: Int

    public init(elapsed: Double, quickSortie: Bool, operationRemaining: Double?,
                practiceDuration: Double?, scheduledBosses: Int) {
        bossCount = quickSortie ? BattleConfiguration.quickSortieBosses.count : scheduledBosses
        if quickSortie {
            clock = .evacuation
            seconds = max(0, BattleConfiguration.quickSortieDuration - elapsed).rounded(.up)
        } else if let remaining = operationRemaining ?? practiceDuration.map({ $0 - elapsed }) {
            clock = .remaining
            seconds = max(0, remaining).rounded(.up)
        } else {
            clock = .elapsed
            seconds = max(0, elapsed).rounded(.down)
        }
    }

    /// The simulation stands still for installation. Live attacks always take
    /// precedence over loot messages, reaction names and navigation prompts.
    public static func focus(assembling: Bool, fitting: Bool, boss: BossID?) -> Focus {
        if assembling || fitting { return .installation }
        return boss == nil ? .field : .boss
    }
}
