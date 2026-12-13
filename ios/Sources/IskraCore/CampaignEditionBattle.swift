public enum CampaignEditionTrigger: Hashable, Sendable {
    case cache(Int), elite(Int), boss(Int)

    fileprivate var source: CampaignEditionSource? {
        switch self {
        case .cache(let id) where id >= 0: .cache
        case .elite(let id) where id >= 0: .elite
        case .boss(let victory) where (1...5).contains(victory): .boss(victory)
        default: nil
        }
    }
}

public struct CampaignEditionEvent: Identifiable, Equatable, Sendable {
    public let id: Int
    public let position: Vector2
    public let visualTime: Double
    public let change: CampaignEditionChange
}

public struct CampaignEditionSettlement: Equatable, Sendable {
    public let finds: [CampaignEditionFind]
    public let salvagedReserve: CampaignEditionReserve?

    public var scrap: Int { salvagedReserve?.scrap ?? 0 }
}

/// One campaign attempt's authored rewards and reserve. One trigger receives one roll.
public struct CampaignEditionBattle: Equatable, Sendable {
    private var editions = CampaignEditions()
    private var claimed = Set<CampaignEditionTrigger>()
    private var eventCount = 0
    public private(set) var settlement: CampaignEditionSettlement?

    public init() {}

    public var finds: [CampaignEditionFind] { editions.finds }
    public var reserve: CampaignEditionReserve? { editions.reserve }

    public mutating func signal(
        _ trigger: CampaignEditionTrigger, at position: Vector2, visualTime: Double,
        weapons: inout RobotLoadout, chassis: inout ChassisBuild, random: () -> Double
    ) -> CampaignEditionEvent? {
        guard settlement == nil, let source = trigger.source,
              Self.canPresent(at: position, visualTime: visualTime), claimed.insert(trigger).inserted else { return nil }
        let change = editions.receive(from: source, weapons: &weapons, chassis: &chassis, random: random)
        return event(change, at: position, visualTime: visualTime)
    }

    public mutating func reconsiderReserve(
        at position: Vector2, visualTime: Double, weapons: inout RobotLoadout, chassis: inout ChassisBuild, random: () -> Double
    ) -> CampaignEditionEvent? {
        guard settlement == nil, Self.canPresent(at: position, visualTime: visualTime) else { return nil }
        let change = editions.reconsiderReserve(weapons: &weapons, chassis: &chassis, random: random)
        return event(change, at: position, visualTime: visualTime)
    }

    public func reserveComparison(weapons: RobotLoadout, chassis: ChassisBuild) -> CampaignEditionComparison? {
        guard settlement == nil else { return nil }
        return editions.reserveComparison(weapons: weapons, chassis: chassis)
    }

    public mutating func installReserve(
        at position: Vector2, visualTime: Double, weapons: inout RobotLoadout, chassis: inout ChassisBuild
    ) -> CampaignEditionEvent? {
        guard settlement == nil, Self.canPresent(at: position, visualTime: visualTime),
              let installed = editions.installReserve(weapons: &weapons, chassis: &chassis) else { return nil }
        return event(.installed(installed), at: position, visualTime: visualTime)
    }

    /// Returns the salvage only on the first settlement. The settled recap remains readable.
    public mutating func settle() -> CampaignEditionSettlement? {
        guard settlement == nil else { return nil }
        let result = CampaignEditionSettlement(finds: editions.finds, salvagedReserve: editions.reserve)
        settlement = result
        return result
    }

    private mutating func event(_ change: CampaignEditionChange?, at position: Vector2,
                                visualTime: Double) -> CampaignEditionEvent? {
        guard let change else { return nil }
        eventCount += 1
        return CampaignEditionEvent(id: eventCount, position: position, visualTime: visualTime, change: change)
    }

    private static func canPresent(at position: Vector2, visualTime: Double) -> Bool {
        position.x.isFinite && position.y.isFinite && visualTime.isFinite && visualTime >= 0
    }
}
