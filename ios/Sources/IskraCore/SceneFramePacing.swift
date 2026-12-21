/// Optional diagnostics for the delivery cadence of SpriteKit updates. This
/// measures the interval the player waits between callbacks, independently of
/// simulation time, slow motion and the cap on physics catch-up. It does not
/// measure GPU presentation. No player information or level seed is recorded.
public struct SceneFramePacing: Sendable {
    public enum Phase: Equatable, Sendable {
        case wave(afterBosses: Int)
        case boss(BossID)
        case fitting, chassis, wreck
    }

    public struct Report: Equatable, Sendable {
        public let phase: Phase
        public let count: Int
        public let meanMS: Double
        public let p95MS: Double
        public let worstMS: Double
        public let overBudget: Int
        public let over25MS: Int
        public let over33MS: Int
        public let over50MS: Int
        public let peakEnemies: Int
        public let peakProjectiles: Int
        public let enemiesAtWorst: Int
        public let projectilesAtWorst: Int
    }

    private struct Stamp: Sendable {
        let start: Double
        let phase: Phase
        let enemies: Int
        let projectiles: Int
    }

    private var previous: Stamp?
    private var worst: Stamp?
    private var intervals: [Double] = []
    private var total = 0.0
    private var peakEnemies = 0
    private var peakProjectiles = 0
    private var maximum = 0.0
    private var over25 = 0
    private var over50 = 0

    public init() {
        intervals.reserveCapacity(320)
    }

    /// Attribute an interval to the work submitted at its start. For example,
    /// a stall on the final fitting frame belongs to the fitting, not the wave.
    public mutating func record(at time: Double, phase: Phase, enemies: Int, projectiles: Int) -> Report? {
        guard time.isFinite else { return finish() }
        let prior = previous
        let stamp = Stamp(start: time, phase: phase, enemies: enemies, projectiles: projectiles)
        guard let prior else {
            previous = stamp
            return nil
        }
        let elapsed = (time - prior.start) * 1_000
        guard elapsed.isFinite, elapsed > 0 else {
            let report = finish()
            previous = stamp
            return report
        }
        previous = stamp
        intervals.append(elapsed)
        total += elapsed
        if elapsed > maximum {
            maximum = elapsed
            worst = prior
        }
        peakEnemies = max(peakEnemies, prior.enemies)
        peakProjectiles = max(peakProjectiles, prior.projectiles)
        if elapsed > 25.000_001 { over25 += 1 }
        if elapsed > 50.000_001 { over50 += 1 }
        guard phase != prior.phase || total >= 4_999.999 || intervals.count >= 640 else { return nil }
        return drain()
    }

    /// End the window at menus, application suspension or a clock reset. Never
    /// let the first resumed frame include time the player spent choosing.
    public mutating func finish() -> Report? {
        previous = nil
        return drain()
    }

    private mutating func drain() -> Report? {
        guard let worst, !intervals.isEmpty else { return nil }
        intervals.sort()
        let n = intervals.count
        // Count violations directly instead of averaging the individual
        // windows' percentiles. Tolerance only compensates clock rounding.
        let overBudget = intervals.reduce(0) { $0 + ($1 > 16.700_001 ? 1 : 0) }
        let over33MS = intervals.reduce(0) { $0 + ($1 > 33.000_001 ? 1 : 0) }
        let report = Report(phase: worst.phase, count: n, meanMS: total / Double(n),
                            p95MS: intervals[(n * 95 - 1) / 100], worstMS: maximum,
                            overBudget: overBudget, over25MS: over25, over33MS: over33MS, over50MS: over50,
                            peakEnemies: peakEnemies, peakProjectiles: peakProjectiles,
                            enemiesAtWorst: worst.enemies, projectilesAtWorst: worst.projectiles)
        intervals.removeAll(keepingCapacity: true)
        self.worst = nil
        maximum = 0
        total = 0
        peakEnemies = 0
        peakProjectiles = 0
        over25 = 0
        over50 = 0
        return report
    }
}
