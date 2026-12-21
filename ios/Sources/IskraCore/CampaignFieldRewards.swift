import Foundation

public struct CampaignCacheState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let position: Vector2
    public let radius: Double
    public let health: Double
    public let maxHealth: Double
}

public enum CampaignEliteAffix: String, CaseIterable, Equatable, Sendable {
    case armored, overclock, brood, volatile

    public var name: String {
        switch self {
        case .armored: "Бронированный"
        case .overclock: "Разогнанный"
        case .brood: "Матка"
        case .volatile: "Нестабильный"
        }
    }
}

public struct CampaignEliteStatus: Equatable, Sendable {
    public let affix: CampaignEliteAffix?
    public let armorActive: Bool
    public var breachedAt: Double? = nil
    public var broodRemaining: Double? = nil

    /// A single pose control shared by all of the officer's moving plates.
    /// The release is sampled in simulation time so an upgrade, pause or a
    /// dropped display frame cannot replay a hit.
    public func deployment(at seconds: Double, integrity: Double, quiet: Bool) -> Double {
        switch affix {
        case .armored:
            if armorActive { return 0 }
            guard !quiet, let breachedAt else { return 1 }
            let t = min(1,max(0,(seconds-breachedAt)/0.31))
            return t*t*(3-2*t)
        case .brood:
            guard let remaining = broodRemaining else { return 0 }
            let t = min(1,max(0,1-remaining/0.75))
            return t*t*(3-2*t)
        case .volatile:
            let heat = min(1,max(0,1-integrity))
            return quiet ? heat : heat*(0.68+0.32*cos(seconds*11))
        case .overclock, nil:
            return 0
        }
    }
}

struct CampaignEliteSpawn {
    let kind: EnemyKind
    let affix: CampaignEliteAffix?
    let isLieutenant: Bool
    let weakLieutenantDPS: Double?

    init(kind: EnemyKind, affix: CampaignEliteAffix?, isLieutenant: Bool = false, weakLieutenantDPS: Double? = nil) {
        self.kind = kind
        self.affix = affix
        self.isLieutenant = isLieutenant
        self.weakLieutenantDPS = weakLieutenantDPS
    }

    var healthMultiplier: Double { isLieutenant ? 9 * 3.2 : affix == .overclock ? 9 * 0.8 : 9 }
    var speedMultiplier: Double { affix == .overclock ? (isLieutenant ? 1.3 : 1.55) : 1 }
    var radiusMultiplier: Double { isLieutenant ? 2.1 : CampaignFieldRewards.eliteRadiusMultiplier }
    var damageMultiplier: Double { CampaignFieldRewards.eliteDamageMultiplier * (isLieutenant ? 1.25 : 1) }

    func health(for ordinaryHealth: Double) -> Double {
        let health = ordinaryHealth * healthMultiplier
        guard let weakLieutenantDPS else { return health }
        return min(health, max(health * 0.3, weakLieutenantDPS * 25 * 0.5))
    }
}

struct CampaignEliteRuntime {
    let affix: CampaignEliteAffix?
    let isLieutenant: Bool
    var armorActive: Bool
    var breachedAt: Double?
    var broodRemaining = 2.5

    init(affix: CampaignEliteAffix?, isLieutenant: Bool = false) {
        self.affix = affix
        self.isLieutenant = isLieutenant
        armorActive = affix == .armored
        if isLieutenant { broodRemaining = 3 }
    }

    var status: CampaignEliteStatus {
        CampaignEliteStatus(affix: affix, armorActive: armorActive, breachedAt: breachedAt,
                            broodRemaining: affix == .brood ? broodRemaining : nil)
    }
    var speedMultiplier: Double { affix == .armored && !armorActive ? 1.25 : 1 }
    var experienceMultiplier: Double { CampaignFieldRewards.eliteExperienceMultiplier * (isLieutenant ? 2 : 1) }
}

enum CampaignCacheLoot: Equatable {
    case repair, scrap(Int), attractor, emp, freeze
}

struct CampaignFieldBurst {
    static let warningDuration = 1.1
    static let impactDuration = 0.18
    static let radius = 92.0
    let id: Int
    let center: BattlePoint
    let starts: Double
    let damage: Double
    var fired = false

    var impact: Double { starts + Self.warningDuration }
    var expires: Double { impact + Self.impactDuration }

    func telegraph(at time: Double) -> TelegraphState {
        TelegraphState(id: id, shape: .circle(center: center.vector, radius: Self.radius),
                       progress: fired ? min(1,max(0,(time-impact)/Self.impactDuration))
                                       : min(1,max(0,(time-starts)/Self.warningDuration)),
                       isActive: fired, kind: .attack, isEliteBurst: true,
                       activeTimeRemaining: fired ? max(0,expires-time) : nil)
    }
}

/// v34 periodic breakable props and scheduled elites. Actor IDs come from Battle.
struct CampaignFieldRewards {
    static let cacheHealth = 6.0
    static let cacheRadius = 13.0
    static let cacheCap = 4
    static let eliteRadiusMultiplier = 1.4
    static let eliteDamageMultiplier = 1.5
    static let eliteExperienceMultiplier = 10.0
    static let eliteOverdriveCharge = 7.0
    static let eliteTimes: [Double] = [95, 175, 250, 345, 420, 500, 560, 650, 730, 800, 860, 950, 1_020, 1_080, 1_140]

    private var nextCacheAt = 4.0
    private var eliteIndex = 0
    var hasAnnouncedFirstAffixedElite: Bool { eliteIndex > 1 }

    mutating func cacheOffset(at time: Double, liveCount: Int, random: () -> Double) -> BattlePoint? {
        guard time + 1e-8 >= nextCacheAt else { return nil }
        nextCacheAt = time + 16 + random() * 10
        guard liveCount < Self.cacheCap else { return nil }
        let direction = BattlePoint(angle: random() * 2 * .pi)
        return direction * (300 + random() * 260)
    }

    mutating func eliteSpawn(at time: Double, on map: MapID, random: () -> Double) -> CampaignEliteSpawn? {
        guard eliteIndex < Self.eliteTimes.count, time + 1e-8 >= Self.eliteTimes[eliteIndex] else { return nil }
        let initial = eliteIndex == 0
        eliteIndex += 1
        let candidates = Self.eliteKinds(on: map, minute: min(20, Int(time / 60)))
        let kind = candidates[Self.index(within: candidates.count, random: random)]
        let affixes = CampaignEliteAffix.allCases
        let affix = initial ? nil : affixes[Self.index(within: affixes.count, random: random)]
        return CampaignEliteSpawn(kind: kind, affix: affix)
    }

    static func cacheLoot(random: () -> Double) -> CampaignCacheLoot {
        let roll = random()
        if roll < 0.36 { return .repair }
        if roll < 0.62 { return .scrap(3 + index(within: 6, random: random)) }
        if roll < 0.76 { return .attractor }
        if roll < 0.90 { return .emp }
        return .freeze
    }

    private static func index(within count: Int, random: () -> Double) -> Int {
        min(count - 1, max(0, Int(random() * Double(count))))
    }

    private static func eliteKinds(on map: MapID, minute: Int) -> [EnemyKind] {
        switch map {
        case .rust:
            if minute < 6 { return [.brute] }
            if minute < 9 { return [.brute, .shielder] }
            if minute < 12 { return [.brute, .charger] }
            return [.brute, .charger, .shielder]
        case .cryo:
            return minute < 6 ? [.brute, .charger] : [.brute, .charger, .shielder]
        case .neon:
            if minute < 3 { return [.brute, .gunner] }
            if minute < 6 { return [.brute, .gunner, .blinker] }
            if minute < 12 { return [.gunner, .blinker] }
            return [.gunner, .blinker, .shielder]
        case .orbit:
            if minute < 3 { return [.brute, .shielder] }
            if minute < 6 { return [.brute, .shielder, .drone] }
            return [.brute, .shielder, .drone, .gunner]
        case .hive:
            return minute < 6 ? [.splitter, .spitter] : [.splitter, .spitter, .eater]
        case .spillway:
            return [.brute, .charger, .shielder]
        }
    }
}
