public enum CampaignEditionSource: Equatable, Sendable {
    case cache, elite, boss(Int)
}

public struct CampaignEditionOdds: Equatable, Sendable {
    // The catalog stores percentages, matching the in-game guide.
    public let rare: Double
    public let epic: Double
    public let legendary: Double

    public var standard: Double { 100 - rare - epic - legendary }

    public func percent(for rarity: WeaponRarity) -> Double {
        switch rarity {
        case .standard: standard
        case .rare: rare
        case .epic: epic
        case .legendary: legendary
        }
    }

    fileprivate func roll(_ unit: Double) -> WeaponRarity {
        guard (0..<1).contains(unit) else { return .standard }
        var remaining = unit * 100
        for rarity in [WeaponRarity.rare, .epic, .legendary] {
            remaining -= percent(for: rarity)
            if remaining < 0 { return rarity }
        }
        return .standard
    }
}

public enum CampaignSupplyKind: String, CaseIterable, Sendable {
    case repair = "heal"
    case scrap
    case experience = "xp"
    case freeze

    /// Resolve a supply's promised reward at pickup, using the pilot's current condition.
    public func reward(health: Double, maxHealth: Double, elapsed: Double,
                       freezeRemaining: Double, scrapRoll: @autoclosure () -> Double) -> CampaignSupplyReward {
        let kind: CampaignSupplyKind
        if self == .repair && health > maxHealth - 2 {
            kind = .scrap
        } else if self == .freeze && freezeRemaining >= 2 {
            kind = .experience
        } else {
            kind = self
        }

        switch kind {
        case .repair:
            return .repair(10 + maxHealth * 0.07)
        case .scrap:
            let unit = scrapRoll()
            return .scrap((0..<1).contains(unit) ? 3 + Int(unit * 4) : 3)
        case .experience:
            let minutes = elapsed.isFinite ? (max(0, elapsed) / 60).rounded(.down) : 0
            return .experience(12 + minutes * 2)
        case .freeze:
            return .freeze(2)
        }
    }
}

public enum CampaignSupplyReward: Equatable, Sendable {
    case repair(Double), scrap(Int), experience(Double), freeze(Double)
}

public enum CampaignRewards {
    /// A dry fourth boss uses the boosted table if the run has no edition finds or reserve.
    public static func editionOdds(for source: CampaignEditionSource, dry: Bool = false) -> CampaignEditionOdds {
        switch source {
        case .cache: CampaignEditionOdds(rare: 0.9, epic: 0.16, legendary: 0.04)
        case .elite: CampaignEditionOdds(rare: 1.75, epic: 0.45, legendary: 0.10)
        case .boss(1): CampaignEditionOdds(rare: 12, epic: 2.5, legendary: 0.5)
        case .boss(2): CampaignEditionOdds(rare: 28, epic: 6, legendary: 1.5)
        case .boss(3): CampaignEditionOdds(rare: 34, epic: 14, legendary: 4)
        case .boss(4) where dry: CampaignEditionOdds(rare: 40, epic: 26, legendary: 14)
        case .boss(4): CampaignEditionOdds(rare: 28, epic: 20, legendary: 12)
        case .boss(5): CampaignEditionOdds(rare: 28, epic: 22, legendary: 10)
        case .boss: CampaignEditionOdds(rare: 0, epic: 0, legendary: 0)
        }
    }

    /// Roll is a uniform value in 0..<1. Standard means the source dropped no edition.
    public static func rollEdition(from source: CampaignEditionSource, roll: Double, dry: Bool = false) -> WeaponRarity {
        editionOdds(for: source, dry: dry).roll(roll)
    }

    public static func scrapFromReserve(_ rarity: WeaponRarity) -> Int {
        switch rarity {
        case .standard: 0
        case .rare: 35
        case .epic: 60
        case .legendary: 95
        }
    }

    /// Pick this when spawning a blue supply. Collecting it resolves the stored kind.
    public static func rollSupply(roll: Double) -> CampaignSupplyKind {
        guard (0..<1).contains(roll) else { return .scrap }
        if roll < 0.38 { return .repair }
        if roll < 0.72 { return .scrap }
        if roll < 0.97 { return .experience }
        return .freeze
    }

    static func supplyScrap(_ amount: Int, on map: MapID, bonus: Double) -> Int {
        scaledScrap(Double(amount), on: map, bonus: bonus)
    }

    static func scaledScrap(_ amount: Double, on map: MapID, bonus: Double) -> Int {
        let multiplier: Double
        switch map {
        case .rust: multiplier = 1
        case .cryo: multiplier = 2
        case .neon: multiplier = 1.6
        case .orbit: multiplier = 2.8
        case .hive: multiplier = 2.4
        case .spillway: multiplier = 2.65
        }
        return Int((amount * (1 + bonus) * multiplier).rounded())
    }
}
