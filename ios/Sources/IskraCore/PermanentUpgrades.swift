public enum PermanentUpgradeCategory: String, CaseIterable, Identifiable, Sendable {
    case combat, defense, mobility, resources, tactics

    public var id: Self { self }

    public var name: String {
        switch self {
        case .combat: "Огонь"
        case .defense: "Защита"
        case .mobility: "Мобильность"
        case .resources: "Ресурсы"
        case .tactics: "Тактика"
        }
    }
}

public enum PermanentUpgradeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case hp, might, armor, regen, speed, cdr, area, dur, magnet, growth, luck, greed, crit, od, reroll, banish, revive

    public var id: Self { self }

    public var data: PermanentUpgradeDefinition {
        switch self {
        case .hp:
            PermanentUpgradeDefinition(id: self, name: "Бронепластины", summary: "+10 прочности",
                                       category: .defense, maxRank: 5, baseCost: 40)
        case .might:
            PermanentUpgradeDefinition(id: self, name: "Калибровка орудий", summary: "+5% урона",
                                       category: .combat, maxRank: 5, baseCost: 60)
        case .armor:
            PermanentUpgradeDefinition(id: self, name: "Композитная броня", summary: "+1 броня",
                                       category: .defense, maxRank: 3, baseCost: 120)
        case .regen:
            PermanentUpgradeDefinition(id: self, name: "Ремонтные наниты", summary: "+0,2 регенерации/с",
                                       category: .defense, maxRank: 3, baseCost: 90)
        case .speed:
            PermanentUpgradeDefinition(id: self, name: "Смазка приводов", summary: "+4% скорости",
                                       category: .mobility, maxRank: 3, baseCost: 70)
        case .cdr:
            PermanentUpgradeDefinition(id: self, name: "Система охлаждения", summary: "−3% перезарядки",
                                       category: .combat, maxRank: 3, baseCost: 120)
        case .area:
            PermanentUpgradeDefinition(id: self, name: "Фокусирующие линзы", summary: "+5% площади атак",
                                       category: .combat, maxRank: 3, baseCost: 80)
        case .dur:
            PermanentUpgradeDefinition(id: self, name: "Стабилизатор полей", summary: "+5% длительности",
                                       category: .combat, maxRank: 3, baseCost: 70)
        case .magnet:
            PermanentUpgradeDefinition(id: self, name: "Магнитный контур", summary: "+15% радиуса сбора",
                                       category: .resources, maxRank: 3, baseCost: 40)
        case .growth:
            PermanentUpgradeDefinition(id: self, name: "Нейросеть", summary: "+5% опыта",
                                       category: .resources, maxRank: 5, baseCost: 70)
        case .luck:
            PermanentUpgradeDefinition(id: self, name: "Вероятностный модуль", summary: "+8% удачи",
                                       category: .resources, maxRank: 3, baseCost: 80)
        case .greed:
            PermanentUpgradeDefinition(id: self, name: "Сборщик лома", summary: "+10% лома",
                                       category: .resources, maxRank: 5, baseCost: 50)
        case .crit:
            PermanentUpgradeDefinition(id: self, name: "Прицельный контур", summary: "+2% шанс крита",
                                       category: .combat, maxRank: 3, baseCost: 90)
        case .od:
            PermanentUpgradeDefinition(id: self, name: "Предзарядка",
                                       summary: "Старт с +25% овердрайва, заряд +5%",
                                       category: .tactics, maxRank: 2, baseCost: 150)
        case .reroll:
            PermanentUpgradeDefinition(id: self, name: "Перераспределитель", summary: "+1 пересчёт за забег",
                                       category: .tactics, maxRank: 5, baseCost: 60)
        case .banish:
            PermanentUpgradeDefinition(id: self, name: "Блокиратор", summary: "+1 блокировка за забег",
                                       category: .tactics, maxRank: 3, baseCost: 80)
        case .revive:
            PermanentUpgradeDefinition(id: self, name: "Резервная копия", summary: "+1 воскрешение",
                                       category: .defense, maxRank: 2, baseCost: 600)
        }
    }

    func normalizedRank(_ rank: Int) -> Int {
        min(data.maxRank, max(0, rank))
    }
}

public struct PermanentUpgradeDefinition: Identifiable, Sendable {
    public let id: PermanentUpgradeID
    public let name: String
    public let summary: String
    public let category: PermanentUpgradeCategory
    public let maxRank: Int
    public let baseCost: Int

    /// Cost to advance from the current rank to the next rank.
    public func cost(at rank: Int) -> Int? {
        guard (0..<maxRank).contains(rank) else { return nil }
        return Int((Double(baseCost * (1 + rank)) * (1 + 0.4 * Double(rank))).rounded())
    }
}

public struct PermanentBonuses: Codable, Equatable, Sendable {
    public let maxHealth: Double
    public let damage: Double
    public let armor: Double
    public let regeneration: Double
    public let moveSpeed: Double
    public let cooldownReduction: Double
    public let area: Double
    public let duration: Double
    public let pickupRadius: Double
    public let experience: Double
    public let luck: Double
    public let scrap: Double
    public let criticalChance: Double
    /// Starting charge on the same 0...100 scale as the overdrive meter.
    public let overdriveStart: Double
    public let overdriveCharge: Double
    public let rerolls: Int
    public let banishes: Int
    public let revives: Int

    public init(upgrades: [PermanentUpgradeID: Int] = [:]) {
        func rank(_ id: PermanentUpgradeID) -> Int {
            id.normalizedRank(upgrades[id, default: 0])
        }
        maxHealth = 10 * Double(rank(.hp))
        damage = 0.05 * Double(rank(.might))
        armor = Double(rank(.armor))
        regeneration = 0.2 * Double(rank(.regen))
        moveSpeed = 0.04 * Double(rank(.speed))
        cooldownReduction = 0.03 * Double(rank(.cdr))
        area = 0.05 * Double(rank(.area))
        duration = 0.05 * Double(rank(.dur))
        pickupRadius = 0.15 * Double(rank(.magnet))
        experience = 0.05 * Double(rank(.growth))
        luck = 0.08 * Double(rank(.luck))
        scrap = 0.1 * Double(rank(.greed))
        criticalChance = 0.02 * Double(rank(.crit))
        overdriveStart = 25 * Double(rank(.od))
        overdriveCharge = 0.05 * Double(rank(.od))
        rerolls = rank(.reroll)
        banishes = rank(.banish)
        revives = rank(.revive)
    }
}
