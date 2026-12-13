/// One optional tactical protocol for a campaign sortie.
public enum CampaignProtocol: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case reserve, repair
    case dockDrive = "dock-drive"
    case coreShield = "core-shield"
    case calibration

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .reserve: "Резервный привод"
        case .repair: "Аварийный ремонт"
        case .dockDrive: "Ходовой привод"
        case .coreShield: "Щит Ядра"
        case .calibration: "Калибровка наведения"
        }
    }

    public var effect: String {
        switch self {
        case .reserve: "+1 заряд рывка. Восстановление каждого заряда на 20% дольше."
        case .repair: "Один раз восстанавливает 25% прочности, когда после удара остаётся до 30%. Максимальная прочность −10."
        case .dockDrive: "Базовая скорость +18 ед/с. Броня −2 ед."
        case .coreShield: "При запуске овердрайва гасит ближайшие снаряды и отталкивает Рой. Овердрайв короче на 2 с."
        case .calibration: "Скорость снарядов +20%. Перезарядка дольше на 7% базового времени."
        }
    }

    public var requirement: String {
        switch self {
        case .reserve: "Победите Молота в Ржавых пустошах."
        case .repair: "Победите Ржавый улей в Ржавых пустошах."
        case .dockDrive: "Победите Крановщика шлюза на Орбитальной станции."
        case .coreShield: "Победите Ядро в Сердце Роя."
        case .calibration: "Пройдите две разные карты на двух разных прототипах."
        }
    }

    var modifiers: [ChassisStat: Double] {
        switch self {
        case .reserve: [.dashCharges: 1]
        case .repair: [.maxHp: -10]
        case .dockDrive: [.speed: 0.12, .armor: -2]
        case .coreShield: [.odDur: -2]
        case .calibration: [.projSpd: 0.20, .cdr: -0.07]
        }
    }

    var dashRecoveryMultiplier: Double { self == .reserve ? 1.2 : 1 }
}

public struct CampaignProtocolMastery: Equatable, Sendable {
    public let sectorsCleared: Int
    public let prototypesUsed: Int
    public var isComplete: Bool { sectorsCleared >= 2 && prototypesUsed >= 2 }
}

public extension PilotProgress {
    var campaignProtocolMastery: CampaignProtocolMastery {
        let records = MapID.campaignCases.map { completedRobots(on: $0) }.filter { !$0.isEmpty }
        return CampaignProtocolMastery(sectorsCleared: records.count, prototypesUsed: Set(records.flatMap { $0 }).count)
    }

    var unlockedCampaignProtocols: Set<CampaignProtocol> {
        Set(CampaignProtocol.allCases.filter { isUnlocked($0) })
    }

    func isUnlocked(_ item: CampaignProtocol) -> Bool {
        switch item {
        case .reserve:
            MapID.campaignCases.contains { bossStatus(.hammer, on: $0) == .defeated } || hasSupplementalHammerProof
        case .repair:
            bossStatus(.hive, on: .rust) == .defeated
        case .dockDrive:
            bossStatus(.dockkeeper, on: .orbit) == .defeated || hasSupplementalBossDefeat(.dockkeeper, on: .dock)
        case .coreShield:
            prototypeMilestones.contains(.defeatedSwarmCore) || bossStatus(.core, on: .hive) == .defeated
        case .calibration:
            campaignProtocolMastery.isComplete
        }
    }
}
