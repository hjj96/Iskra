import Foundation

public struct OperationGoalState: Equatable, Codable, Identifiable, Sendable {
    public let label: String
    public let isComplete: Bool
    public let detail: String?

    public var id: String { label }

    public init(label: String, isComplete: Bool, detail: String? = nil) {
        self.label = label
        self.isComplete = isComplete
        self.detail = detail
    }
}

public enum OperationMarkerKind: String, Equatable, Hashable, Sendable {
    case cache, beacon, raidLeader, holdZone
}

public struct OperationMarkerState: Equatable, Identifiable, Sendable {
    public let kind: OperationMarkerKind
    public let label: String
    public let position: Vector2
    public let radius: Double
    public let isComplete: Bool
    public let isActive: Bool

    public var id: OperationMarkerKind { kind }
}

public struct OperationProgress: Equatable, Sendable {
    public let id: OperationID
    public let elapsed: Double
    public let remaining: Double
    public let progress: Double
    public let target: Double
    public let goals: [OperationGoalState]
    public let markers: [OperationMarkerState]
    public let inZone: Bool
    public let flowing: Bool
}

struct OperationRaidSchedule {
    let time: Double
    let health: Double
    let pairsPerSide: Int
}

struct OperationDirector {
    static let beaconCache = BattlePoint(x: 0, y: 201)
    static let beacon = BattlePoint(x: 0, y: 422)
    static let distributorZone = BattlePoint(x: 0, y: 181)
    static let holdRadius = 48.0
    static let raids = [
        OperationRaidSchedule(time: 130, health: 170, pairsPerSide: 1),
        OperationRaidSchedule(time: 315, health: 260, pairsPerSide: 2),
    ]

    let id: OperationID
    var waves = CampaignWaveDirector()
    var alert = CampaignWaveAlert()
    private(set) var nextRaid = 0
    private(set) var raidLeader: Int?
    private(set) var leadersDestroyed = 0
    private(set) var escaped = false
    private(set) var cacheCollected = false
    private(set) var beaconReached = false
    private(set) var hold = 0.0

    init(id: OperationID) {
        self.id = id
    }

    func dueRaid(at time: Double) -> OperationRaidSchedule? {
        guard id == .intercept, !escaped, raidLeader == nil, Self.raids.indices.contains(nextRaid),
              time + 1e-8 >= Self.raids[nextRaid].time else { return nil }
        return Self.raids[nextRaid]
    }

    mutating func beginRaid(leader: Int) {
        guard id == .intercept, raidLeader == nil, Self.raids.indices.contains(nextRaid) else { return }
        raidLeader = leader
        nextRaid += 1
    }

    mutating func reportRaid(leader: Int, escaped: Bool) {
        guard id == .intercept, raidLeader == leader else { return }
        raidLeader = nil
        if escaped { self.escaped = true }
        else { leadersDestroyed += 1 }
    }

    mutating func advance(dt: Double, position: BattlePoint, flowing: Bool) {
        switch id {
        case .beacon:
            if !cacheCollected, (position - Self.beaconCache).length <= 20 { cacheCollected = true }
            if !beaconReached, (position - Self.beacon).length <= 34 { beaconReached = true }
        case .intercept:
            break
        case .distributor:
            if flowing, isInHoldZone(position) {
                hold = min(id.data.progressTarget, hold + dt)
                if hold + 1e-8 >= id.data.progressTarget { hold = id.data.progressTarget }
            }
        }
    }

    var score: Double {
        switch id {
        case .beacon: (cacheCollected ? 1 : 0) + (beaconReached ? 1 : 0)
        case .intercept: Double(leadersDestroyed)
        case .distributor: hold
        }
    }

    func outcome(at time: Double) -> OperationOutcome? {
        if escaped { return .escaped }
        guard time + 1e-8 >= id.data.duration else { return nil }
        return score >= id.data.progressTarget ? .complete : .requirements
    }

    func snapshot(at time: Double, health: Double, position: BattlePoint, flowing: Bool,
                  leader: (position: BattlePoint, radius: Double)?) -> OperationProgress {
        let duration = id.data.duration
        let target = id.data.progressTarget
        let goals = id.data.goals
        let remaining = time + 1e-8 < duration ? duration - time : 0
        let aliveAtDeadline = remaining == 0 && health > 0
        let reached = score >= target
        let inZone = id == .distributor && isInHoldZone(position)
        var goalsState: [OperationGoalState]
        var markers: [OperationMarkerState]
        switch id {
        case .beacon:
            goalsState = [
                OperationGoalState(label: goals[0], isComplete: cacheCollected),
                OperationGoalState(label: goals[1], isComplete: beaconReached),
            ]
            markers = [
                OperationMarkerState(kind: .cache, label: "Тайник", position: Self.beaconCache.vector,
                                     radius: 20, isComplete: cacheCollected, isActive: !cacheCollected),
                OperationMarkerState(kind: .beacon, label: "Маяк", position: Self.beacon.vector,
                                     radius: 34, isComplete: beaconReached, isActive: !beaconReached),
            ]
        case .intercept:
            goalsState = [OperationGoalState(label: goals[0], isComplete: reached, detail: "\(leadersDestroyed)/\(Int(target))")]
            if let leader {
                markers = [OperationMarkerState(kind: .raidLeader, label: "Ведущая тарелка \(nextRaid)/\(Self.raids.count)",
                                                position: leader.position.vector, radius: leader.radius,
                                                isComplete: false, isActive: true)]
            } else {
                markers = []
            }
        case .distributor:
            goalsState = [OperationGoalState(label: goals[0], isComplete: reached, detail: "\(Int(hold))/\(Int(target)) с")]
            markers = [OperationMarkerState(kind: .holdZone, label: "Точка удержания", position: Self.distributorZone.vector,
                                            radius: Self.holdRadius, isComplete: reached, isActive: flowing)]
        }
        goalsState.append(OperationGoalState(label: goals[goals.count - 1], isComplete: aliveAtDeadline))
        return OperationProgress(id: id, elapsed: min(time, duration), remaining: remaining,
                                 progress: score, target: target, goals: goalsState, markers: markers,
                                 inZone: inZone, flowing: id == .distributor && flowing)
    }

    private func isInHoldZone(_ position: BattlePoint) -> Bool {
        (position - Self.distributorZone).length <= Self.holdRadius
    }
}
