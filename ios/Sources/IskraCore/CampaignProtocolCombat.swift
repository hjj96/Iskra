struct CampaignProtocolCombat {
    static let shieldRadius = 115.0
    private static let shieldStrength = 480.0
    private static let shieldDuration = 0.42
    private static let repairThreshold = 0.30
    private static let repairFraction = 0.25

    private(set) var repairUsed = false
    private var shieldUntil = 0.0

    mutating func repair(afterHit health: Double, maximum: Double, protocol option: CampaignProtocol?) -> Double {
        guard option == .repair, !repairUsed, health > 0, health <= maximum * Self.repairThreshold else { return 0 }
        repairUsed = true
        return maximum * Self.repairFraction
    }

    mutating func startShield(at time: Double) { shieldUntil = time + Self.shieldDuration }

    func shieldRemaining(at time: Double) -> Double { max(0, shieldUntil - time) }

    static func clears(_ shot: Shot, around center: BattlePoint) -> Bool {
        shot.side == .hostile && (shot.position - center).length <= shieldRadius
    }

    static func shieldPush(for unit: Unit, around center: BattlePoint, at time: Double) -> Double {
        guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache, !unit.isBossPart,
              unit.kind != .coreNode, unit.kind != .nest, (unit.position - center).length <= shieldRadius else { return 0 }
        let resistance: Double = switch unit.kind {
        case .brute: 0.6
        case .charger: 0.4
        case .saucer: 0.72
        case .egg: 1
        default: 0
        }
        return shieldStrength * max(0, 1 - resistance - (unit.fieldElite == nil ? 0 : 0.5))
    }
}
