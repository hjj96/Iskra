public enum PlayerDashAfterimageKind: Equatable, Sendable {
    case spiderLeap, phaseBlink
}

public struct PlayerDashAfterimage: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: PlayerDashAfterimageKind
    public let position: Vector2
    public let heading: Double
    /// Birth time on the same visual clock as the battle renderer.
    public let startedAt: Double
    public let duration: Double
    public let opacity: Double
}

struct PlayerDashAfterimageTrail {
    private static let spiderInterval = 0.054
    private static let minimumTravel = 0.001
    private static let capacity = 32

    private(set) var samples = [PlayerDashAfterimage]()
    private var nextID = 0
    private var lastSpiderSampleAt: Double?
    private var lastSpiderPosition: BattlePoint?

    mutating func beginSpiderLeap() {
        lastSpiderSampleAt = nil
        lastSpiderPosition = nil
    }

    mutating func recordSpiderStep(from origin: BattlePoint, to destination: BattlePoint, heading: Double,
                                   gameplayTime: Double, visualTime: Double) {
        guard (destination - origin).length > Self.minimumTravel,
              lastSpiderSampleAt.map({ gameplayTime - $0 + 1e-8 >= Self.spiderInterval }) ?? true,
              lastSpiderPosition.map({ (destination - $0).length > Self.minimumTravel }) ?? true else { return }
        lastSpiderSampleAt = gameplayTime
        lastSpiderPosition = destination
        append(.spiderLeap, destination, heading: heading, time: visualTime, duration: 0.11, opacity: 0.26)
    }

    mutating func recordBlink(from origin: BattlePoint, to destination: BattlePoint, heading: Double, visualTime: Double) {
        let travel = destination - origin
        guard travel.length > Self.minimumTravel else { return }
        for index in 0..<6 {
            let point = origin + travel * (Double(index) / 6)
            append(.phaseBlink, point, heading: heading, time: visualTime, duration: 0.30, opacity: 0.45)
        }
    }

    mutating func expire(at visualTime: Double) {
        samples.removeAll { visualTime - $0.startedAt >= $0.duration }
    }

    private mutating func append(_ kind: PlayerDashAfterimageKind, _ position: BattlePoint,
                                 heading: Double, time: Double, duration: Double, opacity: Double) {
        if samples.count == Self.capacity { samples.removeFirst() }
        nextID += 1
        samples.append(PlayerDashAfterimage(id: nextID, kind: kind, position: position.vector, heading: heading,
                                            startedAt: time, duration: duration, opacity: opacity))
    }
}
