import Foundation

public enum SupplementalArenaHazardSnapshot: Equatable, Sendable {
    case inductionPlate(SupplementalInductionPlateState)
    case dockShutters([SupplementalDockShutterState])
}

public struct SupplementalInductionPlateState: Equatable, Sendable {
    public let center: Vector2
    public let radius: Double
    public let seamHeading: Double
    public let unsafeNormal: Vector2
    public let phase: BattleHazardPhase
    public let progress: Double
    fileprivate let enemyDamageFraction: Double

    /// The induction pulse uses actor centers. The seam itself stays safe.
    public func marksUnsafeHalf(at position: Vector2) -> Bool {
        let x = position.x - center.x
        let y = position.y - center.y
        return x * x + y * y <= radius * radius && x * unsafeNormal.x + y * unsafeNormal.y > 1e-6
    }
}

public enum SupplementalDockShutterSide: String, Equatable, Sendable {
    case left, right
}

public enum SupplementalDockShutterPhase: String, Equatable, Sendable {
    case open, warning, closed
}

public struct SupplementalDockShutterState: Identifiable, Equatable, Sendable {
    public let side: SupplementalDockShutterSide
    public let center: Vector2
    public let halfWidth: Double
    public let halfDepth: Double
    public let phase: SupplementalDockShutterPhase
    /// Normalized warning progress. Open and closed shutters have zero progress.
    public let progress: Double

    /// Time since this side was released, independent of render frequency.
    /// The initial open lane is already parked at the start of the run.
    public let secondsOpen: Double

    public var id: SupplementalDockShutterSide { side }

    fileprivate func pushOut(_ position: Vector2, radius: Double) -> Vector2 {
        let offset = BattlePoint(x: position.x - center.x, y: position.y - center.y)
        let shape = BattleObstacleShape.rectangle(halfWidth: halfWidth, halfDepth: halfDepth)
        let pushed = shape.pushOut(offset, radius: radius)
        guard pushed != offset else { return position }
        return Vector2(x: center.x + pushed.x, y: center.y + pushed.y)
    }
}

public enum SupplementalArenaHazardEnemyRank: Equatable, Sendable {
    case regular, elite, lieutenant, boss

    fileprivate var damageFraction: Double {
        switch self {
        case .regular: 1.05
        case .elite: 0.2
        case .lieutenant: 0.1
        case .boss: 0.05
        }
    }
}

public struct SupplementalArenaPlayerHazardResult: Equatable, Sendable {
    public let position: Vector2
    public let damage: Double
}

/// A sampled movement and damage frame. All actor queries share the same impact edge.
public struct SupplementalArenaHazardFrame: Equatable, Sendable {
    public let snapshot: SupplementalArenaHazardSnapshot
    public let startsImpact: Bool
    fileprivate let playerDamage: Double

    /// Use the robot's full radius. A closed shutter always pushes it out, and hurts it only on closing.
    public func resolvePlayer(at position: Vector2, radius: Double) -> SupplementalArenaPlayerHazardResult {
        switch snapshot {
        case .inductionPlate(let plate):
            let damage = startsImpact && plate.marksUnsafeHalf(at: position) ? playerDamage : 0
            return SupplementalArenaPlayerHazardResult(position: position, damage: damage)
        case .dockShutters:
            let pushed = closedShutter?.pushOut(position, radius: radius * 0.7) ?? position
            let damage = startsImpact && pushed != position ? playerDamage : 0
            return SupplementalArenaPlayerHazardResult(position: pushed, damage: damage)
        }
    }

    /// Environment damage ignores weapon multipliers. The caller filters untargetable actors before applying it.
    public func enemyDamage(at position: Vector2, maximumHealth: Double, rank: SupplementalArenaHazardEnemyRank = .regular,
                            isAirborne: Bool = false) -> Double {
        guard startsImpact, !isAirborne, maximumHealth.isFinite, maximumHealth > 0,
              case .inductionPlate(let plate) = snapshot, plate.marksUnsafeHalf(at: position) else { return 0 }
        return maximumHealth * plate.enemyDamageFraction * rank.damageFraction
    }

    /// Use the enemy's full radius. Only grounded enemies that collide with structures use this query.
    public func resolveGroundEnemy(at position: Vector2, radius: Double) -> Vector2 {
        closedShutter?.pushOut(position, radius: radius * 0.85) ?? position
    }

    private var closedShutter: SupplementalDockShutterState? {
        guard case .dockShutters(let shutters) = snapshot else { return nil }
        return shutters.first { $0.phase == .closed }
    }
}

/// A supplemental sector hazard advanced only with the gameplay clock.
public struct SupplementalArenaHazards: Sendable {
    private let hazard: SupplementalSectorHazard
    private var elapsed = 0.0
    private var lastImpactCycle: Double?
    public private(set) var snapshot: SupplementalArenaHazardSnapshot

    public init(sector: SupplementalSectorID) {
        self.init(hazard: sector.definition.hazard)
    }

    init(hazard: SupplementalSectorHazard, firstObservedAt: Double = 0, suppressCurrentImpact: Bool = false) {
        self.hazard = hazard
        self.elapsed = firstObservedAt
        let sample = Self.sample(hazard, elapsed: firstObservedAt)
        self.snapshot = sample.snapshot
        if suppressCurrentImpact { self.lastImpactCycle = sample.impactCycle }
    }

    /// Sample once per gameplay step. An active phase skipped entirely does not hit retroactively.
    public mutating func advance(to elapsed: Double) -> SupplementalArenaHazardFrame {
        guard elapsed.isFinite, elapsed > self.elapsed else {
            return SupplementalArenaHazardFrame(snapshot: snapshot, startsImpact: false, playerDamage: 0)
        }
        self.elapsed = elapsed
        let sample = Self.sample(hazard, elapsed: elapsed)
        snapshot = sample.snapshot
        let startsImpact = sample.impactCycle != nil && sample.impactCycle != lastImpactCycle
        if startsImpact { lastImpactCycle = sample.impactCycle }
        let damage = startsImpact ? hazard.basePlayerDamage + elapsed / 60 * hazard.playerDamagePerMinute : 0
        return SupplementalArenaHazardFrame(snapshot: snapshot, startsImpact: startsImpact, playerDamage: damage)
    }

    private static func sample(_ hazard: SupplementalSectorHazard, elapsed: Double) -> (
        snapshot: SupplementalArenaHazardSnapshot, impactCycle: Double?
    ) {
        // The small clock tolerance preserves phase transitions on the authored decimal boundaries.
        let clock = elapsed + hazard.phaseOffset
        let tolerance = 1e-8
        switch hazard.geometry {
        case .inductionPlate(let radius, let period, let warningAt, let impactAt, let heading, let enemyDamage):
            let cycle = floor((clock + tolerance) / period)
            let local = max(0, clock - cycle * period)
            let phase: BattleHazardPhase
            let progress: Double
            if local + tolerance < warningAt {
                phase = .idle
                progress = local / warningAt
            } else if local + tolerance < impactAt {
                phase = .warning
                progress = max(0, local - warningAt) / (impactAt - warningAt)
            } else {
                phase = .active
                progress = max(0, local - impactAt) / (period - impactAt)
            }
            let side = cycle.truncatingRemainder(dividingBy: 2) == 0 ? 1.0 : -1.0
            let normal = Vector2(x: sin(heading) * side, y: -cos(heading) * side)
            let state = SupplementalInductionPlateState(center: hazard.center, radius: radius, seamHeading: heading,
                                                       unsafeNormal: normal, phase: phase, progress: progress,
                                                       enemyDamageFraction: enemyDamage)
            return (.inductionPlate(state), phase == .active ? cycle : nil)
        case .dockShutters(let offset, let halfWidth, let halfDepth, let halfPeriod, let warningDuration):
            let cycle = floor((clock + tolerance) / halfPeriod)
            let local = max(0, clock - cycle * halfPeriod)
            let selectedSide: SupplementalDockShutterSide = cycle.truncatingRemainder(dividingBy: 2) == 0 ? .left : .right
            let warning = local + tolerance < warningDuration
            let shutters = [SupplementalDockShutterSide.left, .right].map { side in
                let phase: SupplementalDockShutterPhase = side != selectedSide ? .open : warning ? .warning : .closed
                let center = Vector2(x: hazard.center.x + (side == .left ? -offset : offset), y: hazard.center.y)
                return SupplementalDockShutterState(side: side, center: center, halfWidth: halfWidth, halfDepth: halfDepth,
                                                    phase: phase, progress: phase == .warning ? local / warningDuration : 0,
                                                     secondsOpen: phase == .open ? (cycle > 0 ? max(0,local) : halfPeriod) : 0)
            }
            return (.dockShutters(shutters), warning ? nil : cycle)
        }
    }
}
