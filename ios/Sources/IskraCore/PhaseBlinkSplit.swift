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

    public let startedAt: Double
    public let origin: Vector2
    public internal(set) var destination: Vector2
    public let travelTime: Double
    public var totalTime: Double { travelTime + Self.settleDuration }
    public let heading: Double
    public internal(set) var elapsed = 0.0

    private struct PartMotion: Equatable, Sendable {
        let bend: Double
        let spin: Double
        let axisX: Double
        let axisY: Double
        let axisZ: Double
    }

    private var normal: Vector2 {
        let dx = destination.x - origin.x, dy = destination.y - origin.y
        let distance = hypot(dx, dy)
        // The authored bends use screen Y down. Mirror the normal for native world Y up.
        return distance > 0 ? Vector2(x: dy / distance, y: -dx / distance) : .zero
    }
    private let parts: [PartMotion]

    init(startedAt: Double, origin: Vector2, destination: Vector2, heading: Double,
         travelTime: Double = PhaseBlinkSplit.travelDuration) {
        self.startedAt = startedAt
        self.origin = origin
        self.destination = destination
        self.heading = heading
        self.travelTime = travelTime
        var visualRandom = BattleRandom(seed: startedAt.bitPattern)
        parts = PhaseBlinkGroup.allCases.map { group in
            let side = group.rawValue.isMultiple(of: 2) ? -1.0 : 1.0
            return PartMotion(bend: side * visualRandom.between(28, 64), spin: visualRandom.between(-2.4, 2.4),
                              axisX: visualRandom.between(-1, 1), axisY: visualRandom.between(-1, 1),
                              axisZ: visualRandom.between(-0.4, 0.4))
        }
    }

    /// Samples the ground path at a Bézier parameter, also used to trace each module's tail.
    public func position(for group: PhaseBlinkGroup, progress: Double) -> Vector2 {
        let u = max(0, min(1, progress))
        let bend = 2 * (1 - u) * u * parts[group.rawValue].bend
        return Vector2(x: origin.x + (destination.x - origin.x) * u + normal.x * bend,
                       y: origin.y + (destination.y - origin.y) * u + normal.y * bend)
    }

    public func pose(for group: PhaseBlinkGroup, elapsed: Double) -> PhaseBlinkGroupPose {
        let travel = max(0, min(1, elapsed / travelTime))
        let t = origin == destination ? 0 : max(0, min(1, (travel - group.delay) / 0.9))
        let reverse = 1 - t
        let progress = t < 0.5 ? 4 * t * t * t : 1 - 4 * reverse * reverse * reverse
        let arch = progress > 0 && progress < 1 ? sin(progress * .pi) : 0
        let part = parts[group.rawValue]
        return PhaseBlinkGroupPose(position: position(for: group, progress: progress), progress: progress,
                                   lift: arch * 7, axisX: part.axisX, axisY: part.axisY, axisZ: part.axisZ,
                                   angle: arch * part.spin * 1.4)
    }
}
