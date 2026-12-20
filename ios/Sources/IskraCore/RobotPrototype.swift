import Foundation

public enum PrototypeStarter: Equatable, Sendable {
    case fixed(WeaponID)
    case randomDamaging

    private static let damagingWeapons = WeaponID.allCases.filter { $0.definition.baseStats.number("dmg") > 0 }

    public var options: [WeaponID] {
        switch self {
        case .fixed(let weapon): [weapon]
        case .randomDamaging: Self.damagingWeapons
        }
    }

    public func weapon(roll: Double = 0) -> WeaponID {
        switch self {
        case .fixed(let weapon):
            return weapon
        case .randomDamaging:
            let fraction = roll.isFinite ? min(1.0.nextDown, max(0, roll)) : 0
            return Self.damagingWeapons[Int(fraction * Double(Self.damagingWeapons.count))]
        }
    }
}

public struct PrototypeUnlock: Equatable, Sendable {
    public enum Condition: Equatable, Sendable {
        case reachForm(ChassisForm)
        case survive(seconds: Double)
        case defeatBoss(BossID)
        case evolveWeapon
        case defeatSwarmCore
    }

    public let achievementID: String
    public let condition: Condition
    public let displayText: String
    public let scrapReward: Int
}

public struct PrototypePalette: Equatable, Sendable {
    public let metalHex: String
    public let accentHex: String
    public let emissionHex: String
    public let darkMetalHex: String?
}

public enum PrototypeOverdriveID: String, Codable, Hashable, CaseIterable, Sendable {
    case boost, storm, quake, swarm, firestorm, avatar
}

public enum PrototypeOverdriveEffect: Equatable, Sendable {
    case boost
    case storm(Storm)
    case quake(Quake)
    case swarm(Swarm)
    case firestorm(Firestorm)
    case avatar(Avatar)

    public struct Storm: Equatable, Sendable {
        public let interval: Double
        public let jumps: Int
        public let jumpRange: Double
        public let damage: Double
        public let stunChance: Double
        public let stunDuration: Double
        public let knockback: Double
        public let targetScreenInset: Double
        public let strikeHeight: Double
        public let strikeHorizontalSpread: Double
        public let visibleChainDelay: Double
        public let colorHex: String
    }

    public struct Quake: Equatable, Sendable {
        public let interval: Double
        public let radius: Double
        public let ringDuration: Double
        public let damage: Double
        public let knockback: Double
        public let stunDuration: Double
        public let colorHex: String
    }

    public struct Swarm: Equatable, Sendable {
        public let count: Int
        public let orbitRadius: Double
        public let angularSpeed: Double
        public let hitRadius: Double
        public let targetCooldown: Double
        public let damage: Double
        public let knockback: Double
        public let colorHex: String
    }

    public struct Firestorm: Equatable, Sendable {
        public let interval: Double
        public let count: Int
        public let orbitRadius: Double
        public let angularSpeed: Double
        public let patchRadius: Double
        public let patchDuration: Double
        public let damageInterval: Double
        public let damage: Double
        public let burn: Double
    }

    public struct Avatar: Equatable, Sendable {
        public let enemyMovementMultiplier: Double
        public let grenadeLeadMultiplier: Double
        public let ringRadius: Double
        public let ringColorHex: String
        public let dialColorHex: String
    }
}

public struct PrototypeOverdrive: Equatable, Identifiable, Sendable {
    public struct ActivationPulse: Equatable, Sendable {
        public let radius: Double
        public let damage: Double
        public let knockback: Double
    }

    public static let chargeRequired = 100.0
    public static let damageMultiplier = 1.5
    public static let moveSpeedMultiplier = 1.2
    public static let weaponClockMultiplier = 2.0
    public static let protectsFromDamage = true
    public static let activationPulse = ActivationPulse(radius: 170, damage: 30, knockback: 300)

    public let id: PrototypeOverdriveID
    public let name: String
    public let summary: String
    public let duration: Double
    public let effect: PrototypeOverdriveEffect
}

public struct PrototypeBaseline: Equatable, Sendable {
    public let modifiers: ChassisStats
    public let maxHealth: Double
    public let armor: Double
    public let regeneration: Double
    public let moveSpeed: Double
    public let damageMultiplier: Double
    public let arcDamageMultiplier: Double
    public let areaMultiplier: Double
    public let cooldownMultiplier: Double
    public let projectileSpeedMultiplier: Double
    public let durationMultiplier: Double
    public let addedProjectiles: Int
    public let pickupRadius: Double
    public let experienceMultiplier: Double
    public let criticalChance: Double
    public let criticalDamageMultiplier: Double
    public let burnMultiplier: Double
    public let overdriveDuration: Double
    public let dashCharges: Int
    public let dashRechargeSeconds: Double

    public func weaponDamageMultiplier(for weapon: WeaponID) -> Double {
        damageMultiplier * (weapon == .arc ? arcDamageMultiplier : 1)
    }
}

public struct RobotPrototype: Equatable, Identifiable, Sendable {
    public let id: RobotID
    public let name: String
    public let role: String
    public let summary: String
    public let mass: Int
    public let buildScale: Double
    public let palette: PrototypePalette
    public let starter: PrototypeStarter
    public let innateStats: ChassisStats
    public let unlock: PrototypeUnlock?
    public let overdrive: PrototypeOverdrive

    public var startingChassis: ChassisBuild { ChassisBuild(robot: id) }

    public func isUnlocked(achievements: Set<String>) -> Bool {
        unlock.map { achievements.contains($0.achievementID) } ?? true
    }

    /// Previews cannot promise a gun until the run actually draws one.
    public var hangarLoadout: RobotLoadout {
        switch starter {
        case .fixed: startingLoadout()
        case .randomDamaging: RobotLoadout()
        }
    }

    public func startingLoadout(roll: Double = 0) -> RobotLoadout {
        var loadout = RobotLoadout()
        loadout.equip(starter.weapon(roll: roll))
        return loadout
    }

    public func baseline(for chassis: ChassisBuild? = nil) -> PrototypeBaseline {
        let chassis = chassis ?? startingChassis
        let mods = ChassisStats(innateStats.values.merging(chassis.stats.values, uniquingKeysWith: +))
        return PrototypeBaseline(
            modifiers: mods,
            maxHealth: max(20, (100 + mods[.maxHp]).rounded()), armor: mods[.armor], regeneration: mods[.regen],
            moveSpeed: 150 * max(0.45, 1 + mods[.speed]) * chassis.moveSpeedMultiplier,
            damageMultiplier: 1 + mods[.might], arcDamageMultiplier: 1 + mods[.arcDmg], areaMultiplier: 1 + mods[.area],
            cooldownMultiplier: max(0.35, 1 - mods[.cdr]), projectileSpeedMultiplier: 1 + mods[.projSpd],
            durationMultiplier: 1 + mods[.duration], addedProjectiles: Int(mods[.amount].rounded()),
            pickupRadius: 55 * (1 + mods[.magnet]), experienceMultiplier: 1 + mods[.growth],
            criticalChance: 0.05 + mods[.crit], criticalDamageMultiplier: 1.6 + mods[.critDmg],
            burnMultiplier: 1 + mods[.burn], overdriveDuration: overdrive.duration + mods[.odDur],
            dashCharges: 1 + Int(mods[.dashCharges].rounded()),
            dashRechargeSeconds: 2.6 * max(0.3, 1 - mods[.dashCd]) * chassis.dashRecoveryMultiplier
        )
    }
}

public extension RobotID {
    var prototype: RobotPrototype {
        switch self {
        case .iskra: RobotPrototype.iskra
        case .razryad: RobotPrototype.razryad
        case .goliath: RobotPrototype.goliath
        case .osa: RobotPrototype.osa
        case .pepel: RobotPrototype.pepel
        case .omega: RobotPrototype.omega
        }
    }
}

private extension RobotPrototype {
    static let iskra = RobotPrototype(
        id: .iskra, name: "ИСКРА-7", role: "Универсал",
        summary: "Сбалансированный боевой прототип. Быстрее учится: +10% опыта.", mass: 412, buildScale: 1,
        palette: .init(metalHex: "#9aa8bb", accentHex: "#3fe0ff", emissionHex: "#a8f8ff", darkMetalHex: nil),
        starter: .fixed(.blaster), innateStats: .init([.growth: 0.1]), unlock: nil,
        overdrive: .init(id: .boost, name: "Форсаж", summary: "чистый овердрайв: длится на 2 с дольше", duration: 10, effect: .boost)
    )

    static let razryad = RobotPrototype(
        id: .razryad, name: "РАЗРЯД", role: "Энергетик",
        summary: "Перезарядка −10%, урон молний +15%. Хрупкий корпус: −20 прочности.", mass: 356, buildScale: 0.95,
        palette: .init(metalHex: "#8e96c8", accentHex: "#b38bff", emissionHex: "#efe4ff", darkMetalHex: nil),
        starter: .fixed(.arc), innateStats: .init([.cdr: 0.1, .maxHp: -20, .arcDmg: 0.15]),
        unlock: .init(achievementID: "form3", condition: .reachForm(.assault), displayText: "Достигните Формы III", scrapReward: 100),
        overdrive: .init(id: .storm, name: "Гроза", summary: "каждые 0,25 с молния с неба бьёт машину на экране и перескакивает дальше",
                         duration: 8, effect: .storm(.init(interval: 0.25, jumps: 2, jumpRange: 120, damage: 26,
                                                          stunChance: 0.30, stunDuration: 0.4, knockback: 15, targetScreenInset: 10,
                                                          strikeHeight: 360, strikeHorizontalSpread: 40, visibleChainDelay: 0.022,
                                                          colorHex: "#e2d4ff")))
    )

    static let goliath = RobotPrototype(
        id: .goliath, name: "ГОЛИАФ", role: "Танк", summary: "Прочность +50, броня +2. Медленнее на 12%.",
        mass: 780, buildScale: 1.12,
        palette: .init(metalHex: "#a59a88", accentHex: "#ffb43d", emissionHex: "#ffe5ad", darkMetalHex: nil),
        starter: .fixed(.shock), innateStats: .init([.maxHp: 50, .armor: 2, .speed: -0.12]),
        unlock: .init(achievementID: "survive10", condition: .survive(seconds: 600), displayText: "Продержитесь 10 минут", scrapReward: 150),
        overdrive: .init(id: .quake, name: "Землетрясение", summary: "каждые 0,7 с удар по земле: стена-кольцо оглушает и отбрасывает Рой",
                         duration: 8, effect: .quake(.init(interval: 0.7, radius: 150, ringDuration: 0.36, damage: 30,
                                                          knockback: 280, stunDuration: 0.5, colorHex: "#ffb43d")))
    )

    static let osa = RobotPrototype(
        id: .osa, name: "ОСА", role: "Разведчик", summary: "Скорость +18%, радиус сбора +30%. Прочность −20.",
        mass: 288, buildScale: 0.9,
        palette: .init(metalHex: "#d2bd57", accentHex: "#ffef5c", emissionHex: "#ff6b6b", darkMetalHex: "#3a3320"),
        starter: .fixed(.drones), innateStats: .init([.speed: 0.18, .magnet: 0.3, .maxHp: -20]),
        unlock: .init(achievementID: "boss1", condition: .defeatBoss(.hammer),
                      displayText: "Победите Молота в кампании (Ржавые пустоши) или в экспедиции.", scrapReward: 120),
        overdrive: .init(id: .swarm, name: "Осиный рой", summary: "восемь боевых дронов облетают корпус и таранят машины",
                         duration: 8, effect: .swarm(.init(count: 8, orbitRadius: 62, angularSpeed: 3.4, hitRadius: 12,
                                                          targetCooldown: 0.3, damage: 16, knockback: 120, colorHex: "#ffef5c")))
    )

    static let pepel = RobotPrototype(
        id: .pepel, name: "ПЕПЕЛ", role: "Поджигатель", summary: "Площадь +15%, урон горения +50%.", mass: 455, buildScale: 1,
        palette: .init(metalHex: "#7f726d", accentHex: "#ff6a2b", emissionHex: "#ffd6a8", darkMetalHex: nil),
        starter: .fixed(.flamer), innateStats: .init([.area: 0.15, .burn: 0.5]),
        unlock: .init(achievementID: "evolve1", condition: .evolveWeapon, displayText: "Эволюционируйте любое орудие", scrapReward: 120),
        overdrive: .init(id: .firestorm, name: "Огненный смерч", summary: "вокруг корпуса кружит кольцо огня и поджигает всё на пути",
                         duration: 8, effect: .firestorm(.init(interval: 0.11, count: 3, orbitRadius: 95, angularSpeed: 4.2,
                                                              patchRadius: 24, patchDuration: 1.3, damageInterval: 0.25,
                                                              damage: 8, burn: 5)))
    )

    static let omega = RobotPrototype(
        id: .omega, name: "ОМЕГА", role: "Совершенство",
        summary: "Все модули стартуют с МК-I. Случайное орудие. +10% урона и опыта.", mass: 500, buildScale: 1.02,
        palette: .init(metalHex: "#e4e8f4", accentHex: "#ff4f9a", emissionHex: "#ffffff", darkMetalHex: nil),
        starter: .randomDamaging, innateStats: .init([.might: 0.1, .growth: 0.1]),
        unlock: .init(achievementID: "win", condition: .defeatSwarmCore, displayText: "Уничтожьте Ядро Роя", scrapReward: 600),
        overdrive: .init(id: .avatar, name: "Аватар", summary: "время для Роя замедляется вдвое", duration: 8,
                         effect: .avatar(.init(enemyMovementMultiplier: 0.5, grenadeLeadMultiplier: 0.5, ringRadius: 210,
                                               ringColorHex: "#ff4f9a", dialColorHex: "#ffd6ea")))
    )
}
