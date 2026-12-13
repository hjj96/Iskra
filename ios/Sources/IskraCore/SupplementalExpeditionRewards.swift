public enum SupplementalExpeditionFiller: String, CaseIterable, Equatable, Sendable {
    case repair, scrap, damage, recharge, health, area

    public var name: String {
        switch self {
        case .repair: "Полевой ремонт"
        case .scrap: "Утилизация"
        case .damage: "Сверхразгон: урон"
        case .recharge: "Сверхразгон: такт"
        case .health: "Сверхразгон: корпус"
        case .area: "Сверхразгон: поле"
        }
    }

    public var summary: String {
        switch self {
        case .repair: "Восстановить 35% прочности"
        case .scrap: "+30 лома"
        case .damage: "Урон +4% (накапливается)"
        case .recharge: "Перезарядка −2% (накапливается)"
        case .health: "Прочность +12 (накапливается)"
        case .area: "Площадь +3% (накапливается)"
        }
    }

    var modifier: (ChassisStat, Double)? {
        switch self {
        case .damage: (.might, 0.04)
        case .recharge: (.cdr, 0.02)
        case .health: (.maxHp, 12)
        case .area: (.area, 0.03)
        case .repair, .scrap: nil
        }
    }
}

enum SupplementalExpeditionRewards {
    static let bossGemCount = 18
    static let bossOverdrive = 30.0
    static let standardOverdrive = 0.38

    static func bossGemValue(elapsed: Double) -> Double { 12 + elapsed / 60 * 1.5 }
    static func bossFieldScrap(roll: Double) -> Int { CampaignWaves.integer(in: 15...30, roll: roll) }

    static func ordinaryLoot(luck: Double, random: () -> Double) -> (scrap: Int?, repair: Bool) {
        let scrap = random() < 0.018 * luck ? CampaignWaves.integer(in: 1...3, roll: random()) : nil
        let repair = random() < 0.0025 * luck
        return (scrap, repair)
    }

    static func fieldScrap(_ amount: Int, on sector: SupplementalSectorID, greed: Double) -> Int {
        Int((Double(amount) * sector.definition.multipliers.scrap * greed).rounded())
    }

    static func settlementBonus(
        on sector: SupplementalSectorID, elapsed: Double, bosses: Int, level: Int, greed: Double, threat: Double = 0
    ) -> Int {
        let base = floorMinutes(elapsed) * 6 + Double(bosses) * 60 + Double(level) * 2
        return Int((base * sector.definition.multipliers.scrap * (1 + threat * 0.15) * greed).rounded())
    }

    private static func floorMinutes(_ elapsed: Double) -> Double { (elapsed / 60).rounded(.down) }
}
