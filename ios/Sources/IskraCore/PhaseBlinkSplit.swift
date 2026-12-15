import Foundation

public enum PhaseBlinkGroup: Int, CaseIterable, Sendable {
    case legs, back, core, leftArm, rightArm, head

    fileprivate var delay: Double {
        switch self {
        case .legs: 0
        case .back: 0.05
        case .core: 0.02
        case .leftArm: 0.07
        case .rightArm: 0.04
        case .head: 0.09
        }
    }
}

public struct PhaseBlinkGroupPose: Equatable, Sendable {
    public let position: Vector2
    public let progress: Double
    public let lift: Double
    public let axisX: Double
    public let axisY: Double
    public let axisZ: Double
    public let angle: Double
}

public struct PhaseBlinkSplit: Equatable, Sendable {
    public static let travelDuration = 0.14
    public static let settleDuration = 0.04
    public static let duration = travelDuration + settleDuration

    /// Regular dashes keep the exact collision, recovery and invulnerability
    /// ticks. Stretch only their playback, including the other actors, so
    /// the moving pilot is never rendered behind the actual hitbox.
    public static let dashPlaybackRate = 0.70
    public let isThrust: Bool
    public let startedAt: Double
    public let origin: Vector2
    public let destination: Vector2
    public let heading: Double
    public internal(set) var elapsed = 0.0

    private struct PartMotion: Equatable, Sendable {
        let bend: Double
        let spin: Double
        let axisX: Double
        let axisY: Double
        let axisZ: Double
    }

    private let normal: Vector2
    private let parts: [PartMotion]

    init(startedAt: Double, origin: Vector2, destination: Vector2, heading: Double, isThrust: Bool = false) {
        self.isThrust = isThrust
        self.startedAt = startedAt
        self.origin = origin
        self.destination = destination
        self.heading = heading
        let dx = destination.x - origin.x
        let dy = destination.y - origin.y
        let distance = hypot(dx, dy)
        // The authored bends use screen Y down. Mirror the normal for native world Y up.
        normal = distance > 0 ? Vector2(x: dy / distance, y: -dx / distance) : .zero
        if isThrust {
            // Fixed, opposed arcs keep a recognisable centre between the arms.
            // Shorten the fan when a solid object stops the player early.
            let fan = min(1, distance / 90)
            func module(_ bend: Double, _ roll: Double) -> PartMotion {
                PartMotion(bend: bend * fan, spin: roll * fan, axisX: 0.25, axisY: 0.8, axisZ: 0.35)
            }
            parts = PhaseBlinkGroup.allCases.map { group in
                switch group {
                case .legs: module(-15, -0.21)
                case .back: module(37, 0.54)
                case .core: module(0, 0.09)
                case .leftArm: module(-46, -0.60)
                case .rightArm: module(46, 0.60)
                case .head: module(-28, -0.36)
                }
            }
            return
        }
        var visualRandom = BattleRandom(seed: startedAt.bitPattern)
        parts = PhaseBlinkGroup.allCases.map { group in
            let side = group.rawValue.isMultiple(of: 2) ? -1.0 : 1.0
            return PartMotion(bend: side * visualRandom.between(28, 64), spin: visualRandom.between(-2.4, 2.4),
                              axisX: visualRandom.between(-1, 1), axisY: visualRandom.between(-1, 1),
                              axisZ: visualRandom.between(-0.4, 0.4))
        }
    }

    /// Rebuild the arc from resolved travel, not a prediction through a wall.
    /// The core samples exactly at the pilot and every other part lags it.
    public static func thrust(origin: Vector2, current: Vector2, progress: Double) -> PhaseBlinkSplit? {
        let dx = current.x - origin.x, dy = current.y - origin.y
        guard progress > 0.001, progress < 1, hypot(dx, dy) > 0.01 else { return nil }
        let end = Vector2(x: origin.x + dx / progress, y: origin.y + dy / progress)
        var split = PhaseBlinkSplit(startedAt: 0, origin: origin, destination: end,
                                    heading: atan2(dy, dx), isThrust: true)
        split.elapsed = progress * Self.travelDuration
        return split
    }

    /// Samples the ground path at a Bézier parameter, also used to trace each module's tail.
    public func position(for group: PhaseBlinkGroup, progress: Double) -> Vector2 {
        let u = max(0, min(1, progress))
        let bend = 2 * (1 - u) * u * parts[group.rawValue].bend
        return Vector2(x: origin.x + (destination.x - origin.x) * u + normal.x * bend,
                       y: origin.y + (destination.y - origin.y) * u + normal.y * bend)
    }

    public func pose(for group: PhaseBlinkGroup, elapsed: Double) -> PhaseBlinkGroupPose {
        let travel = max(0, min(1, elapsed / Self.travelDuration))
        let t = origin == destination ? 0 : max(0, min(1, (travel - group.delay) / 0.9))
        let reverse = 1 - t
        let progress: Double
        if isThrust {
            // The teleport accelerates to 3x speed. On a continuous dash this
            // would leave the robot behind, then carry it beyond an obstacle.
            let delay = group == .core ? 0 : (0.02 + group.delay) * 1.25
            progress = travel - 4 * travel * (1 - travel) * delay
        } else {
            progress = t < 0.5 ? 4 * t * t * t : 1 - 4 * reverse * reverse * reverse
        }
        let arch = progress > 0 && progress < 1 ? sin(progress * .pi) : 0
        let part = parts[group.rawValue]
        return PhaseBlinkGroupPose(position: position(for: group, progress: progress), progress: progress,
                                   lift: arch * 7, axisX: part.axisX, axisY: part.axisY, axisZ: part.axisZ,
                                   angle: arch * part.spin * 1.4)
    }
}
