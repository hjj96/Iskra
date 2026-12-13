public enum MapID: String, Codable, Hashable, CaseIterable, Sendable {
    case rust, cryo, neon, orbit, hive, spillway

    public static let campaignCases: [Self] = [.rust, .cryo, .neon, .orbit, .hive]

    public var nextCampaignMap: Self? {
        guard let index = Self.campaignCases.firstIndex(of: self), index + 1 < Self.campaignCases.count else { return nil }
        return Self.campaignCases[index + 1]
    }

    public var data: MapDefinition {
        switch self {
        case .rust:
            MapDefinition(
                id: self, name: "Ржавые пустоши",
                summary: "Янтарные дворы свалки. Броневики держат удар, Искровики взрываются вблизи.",
                accentHex: "#ffc16f", availabilityNote: "Доступна", isImplemented: true,
                bosses: [.hammer, .dockkeeper, .warden, .serpent, .hive]
            )
        case .cryo:
            MapDefinition(
                id: self, name: "Криобаза",
                summary: "Ледяные проходы между криовыбросами. Рогачи разгоняются под прикрытием щитов.",
                accentHex: "#8ee9f2", availabilityNote: "Пройдите Ржавые пустоши", isImplemented: true,
                bosses: [.serpent, .hammer, .warden, .sluice, .arachna]
            )
        case .neon:
            MapDefinition(
                id: self, name: "Неоновый мегаполис",
                summary: "Фиолетовая арена с лазерными заграждениями. Стрелки держат дистанцию, Фантомы прыгают вплотную.",
                accentHex: "#ed8bdf", availabilityNote: "Пройдите Криобазу", isImplemented: true,
                bosses: [.dockkeeper, .serpent, .arachna, .warden, .reaper]
            )
        case .orbit:
            MapDefinition(
                id: self, name: "Орбитальная станция",
                summary: "Серебристые палубы над тёмной орбитой. Тарелки ведут звенья микродронов в налёт.",
                accentHex: "#c3cfff", availabilityNote: "Пройдите Неоновый мегаполис", isImplemented: true,
                bosses: [.hive, .arachna, .dockkeeper, .reaper, .warden]
            )
        case .hive:
            MapDefinition(
                id: self, name: "Сердце Роя",
                summary: "Алые соты и кислотные выбросы. Делители рассыпаются на осколки, Пожиратели охотятся за опытом.",
                accentHex: "#ff8b95", availabilityNote: "Пройдите Орбитальную станцию", isImplemented: true,
                bosses: [.arachna, .serpent, .hive, .reaper, .core]
            )
        case .spillway:
            MapDefinition(
                id: self, name: "Затопленный распределитель",
                summary: "Поперечные сбросы воды сдвигают наземные машины в каналах.",
                accentHex: "#7ee9e2", availabilityNote: "Операция «Распределитель»", isImplemented: true, bosses: []
            )
        }
    }
}

public struct MapDefinition: Identifiable, Sendable {
    public let id: MapID
    public let name: String
    public let summary: String
    public let accentHex: String
    public let availabilityNote: String
    public let isImplemented: Bool
    public let bosses: [BossID]

    public var encounters: [BossDefinition] { bosses.map(id.bossDefinition) }
}

public extension MapID {
    func bossDefinition(_ boss: BossID) -> BossDefinition {
        if self == .cryo, let definition = BossDefinition.cryo.first(where: { $0.id == boss }) {
            return definition
        }
        if self == .neon, let definition = BossDefinition.neon.first(where: { $0.id == boss }) {
            return definition
        }
        if self == .orbit, let definition = BossDefinition.orbit.first(where: { $0.id == boss }) {
            return definition
        }
        if self == .hive, let definition = BossDefinition.hive.first(where: { $0.id == boss }) {
            return definition
        }
        return boss.data
    }
}

public enum RobotID: String, Codable, Hashable, CaseIterable, Sendable {
    case iskra, razryad, goliath, osa, pepel, omega

    public var data: RobotDefinition { Self.definitions[self]! }

    private static let definitions = Dictionary(uniqueKeysWithValues: allCases.map { id in
        let prototype = id.prototype
        // The battle applies starting chassis separately. These values contain only the robot's innate modifiers.
        let base = prototype.baseline(for: ChassisBuild())
        let weapon = prototype.starter.weapon().definition
        let interval = weapon.baseStats.number("cd", default: weapon.baseStats.number("icd", default: 0.95))
        let weaponName = prototype.starter == .randomDamaging ? "Случайное орудие" : weapon.name
        let note = id == .osa ? "Победите Молота в Ржавых пустошах" : prototype.unlock?.displayText ?? "Доступен"
        let definition = RobotDefinition(
            id: id, name: prototype.name, role: prototype.role, summary: prototype.summary,
            weaponName: weaponName, overdriveName: prototype.overdrive.name, accentHex: prototype.palette.accentHex,
            availabilityNote: note, isImplemented: true, unlockBossCount: id == .osa ? 1 : 0,
            maxHealth: base.maxHealth, moveSpeed: base.moveSpeed, damageMultiplier: base.damageMultiplier,
            experienceMultiplier: base.experienceMultiplier, armor: base.armor, attackInterval: interval * base.cooldownMultiplier,
            pickupRadius: base.pickupRadius, overdriveDuration: base.overdriveDuration, usesDrones: id == .osa
        )
        return (id, definition)
    })
}

public struct RobotDefinition: Identifiable, Sendable {
    public let id: RobotID
    public let name: String
    public let role: String
    public let summary: String
    public let weaponName: String
    public let overdriveName: String
    public let accentHex: String
    public let availabilityNote: String
    public let isImplemented: Bool
    public let unlockBossCount: Int
    public let maxHealth: Double
    public let moveSpeed: Double
    public let damageMultiplier: Double
    public let experienceMultiplier: Double
    public let armor: Double
    public let attackInterval: Double
    public let pickupRadius: Double
    public let overdriveDuration: Double
    public let usesDrones: Bool
}

public enum BossID: String, Codable, Hashable, CaseIterable, Sendable {
    case hammer, dockkeeper, warden, serpent, hive, sluice, arachna, reaper, core
    case twins, breaker

    public var isWorkshopDuel: Bool { self == .twins || self == .breaker }

    // Rust campaign schedule and encounter multipliers from the web game.
    // Health is the static encounter baseline before simulation balance scaling.
    public var data: BossDefinition {
        switch self {
        case .hammer:
            BossDefinition(
                id: self, name: "Молот", tactic: "Таран и разлом", accentHex: "#ff8a3d",
                appearsAt: 180, maxHealth: 2100, radius: 34, moveSpeed: 58, contactDamage: 15.3,
                preferredRange: 0, orbitBias: 0, telegraphDuration: 0.96, recoveryDuration: 1.65,
                recoveryDamageMultiplier: 1.35, attackCooldown: 3.6
            )
        case .dockkeeper:
            BossDefinition(
                id: self, name: "Сборщик лома", tactic: "Гарпун", accentHex: "#e6cbff",
                appearsAt: 360, maxHealth: 5040, radius: 38, moveSpeed: 47.52, contactDamage: 18,
                preferredRange: 174, orbitBias: 0.30, telegraphDuration: 1.24, recoveryDuration: 1.46,
                recoveryDamageMultiplier: 1.29, attackCooldown: 11.6
            )
        case .warden:
            BossDefinition(
                id: self, name: "Прожигатель", tactic: "Раскалённый шов", accentHex: "#ffac63",
                appearsAt: 540, maxHealth: 4590, radius: 36, moveSpeed: 42.56, contactDamage: 18,
                preferredRange: 217, orbitBias: -0.23, telegraphDuration: 1.29, recoveryDuration: 1.62,
                recoveryDamageMultiplier: 1.26, attackCooldown: 11.7
            )
        case .serpent:
            BossDefinition(
                id: self, name: "Свалочный змей", tactic: "Змеиная петля", accentHex: "#cde98a",
                appearsAt: 720, maxHealth: 10000, radius: 24, moveSpeed: 102.3, contactDamage: 20,
                preferredRange: 151, orbitBias: 0.56, telegraphDuration: 1.23, recoveryDuration: 1.49,
                recoveryDamageMultiplier: 1.32, attackCooldown: 11.9
            )
        case .hive:
            BossDefinition(
                id: self, name: "Ржавый улей", tactic: "Решётка сот", accentHex: "#ffd084",
                appearsAt: 900, maxHealth: 6500, radius: 42, moveSpeed: 24.48, contactDamage: 16,
                preferredRange: 152, orbitBias: -0.10, telegraphDuration: 1.32, recoveryDuration: 1.76,
                recoveryDamageMultiplier: 1.24, attackCooldown: 13.1
            )
        case .sluice: BossDefinition.cryo[3]
        case .arachna: BossDefinition.cryo[4]
        case .reaper: BossDefinition.neon[4]
        case .core: BossDefinition.hive[4]
        case .twins:
            BossDefinition(
                id: self, name: "Близнецы", tactic: "Огонь и лёд", accentHex: "#edac83",
                appearsAt: 0, maxHealth: 520, radius: 31, moveSpeed: 69, contactDamage: 17,
                preferredRange: 136, orbitBias: 0, telegraphDuration: 1.05, recoveryDuration: 1.65,
                recoveryDamageMultiplier: 1.45, attackCooldown: 0.95
            )
        case .breaker:
            BossDefinition(
                id: self, name: "Раскол", tactic: "Разборка на ходу", accentHex: "#f4af64",
                appearsAt: 0, maxHealth: 560, radius: 44, moveSpeed: 46, contactDamage: 17,
                preferredRange: 125, orbitBias: 0, telegraphDuration: 1.10, recoveryDuration: 2.00,
                recoveryDamageMultiplier: 1.55, attackCooldown: 0.90
            )
        }
    }
}

public struct BossDefinition: Identifiable, Sendable {
    public let id: BossID
    public let name: String
    public let tactic: String
    public let accentHex: String
    public let appearsAt: Double
    public let maxHealth: Double
    public let radius: Double
    public let moveSpeed: Double
    public let contactDamage: Double
    public let preferredRange: Double
    public let orbitBias: Double
    public let telegraphDuration: Double
    public let recoveryDuration: Double
    public let recoveryDamageMultiplier: Double
    public let attackCooldown: Double

    fileprivate static let cryo = [
        Self(id: .serpent, name: "Ледяной змей", tactic: "Ледяные борозды", accentHex: "#a2e8ff",
             appearsAt: 180, maxHealth: 6800, radius: 24, moveSpeed: 104.625, contactDamage: 17,
             preferredRange: 168, orbitBias: 0.58, telegraphDuration: 1.26, recoveryDuration: 1.21,
             recoveryDamageMultiplier: 1.26, attackCooldown: 12.8),
        Self(id: .hammer, name: "Ледокол", tactic: "Занос ледокола", accentHex: "#9ae9ff",
             appearsAt: 360, maxHealth: 2520, radius: 34, moveSpeed: 60.32, contactDamage: 18,
             preferredRange: 86, orbitBias: 0, telegraphDuration: 1.25, recoveryDuration: 2.30,
             recoveryDamageMultiplier: 1.43, attackCooldown: 13.4),
        Self(id: .warden, name: "Холодный страж", tactic: "Продувка реле", accentHex: "#c4b8ff",
             appearsAt: 540, maxHealth: 4590, radius: 36, moveSpeed: 49.84, contactDamage: 18,
             preferredRange: 164, orbitBias: -0.25, telegraphDuration: 1.27, recoveryDuration: 1.34,
             recoveryDamageMultiplier: 1.38, attackCooldown: 12.5),
        Self(id: .sluice, name: "Полярный затвор", tactic: "Обратный сброс", accentHex: "#7ee9e2",
             appearsAt: 720, maxHealth: 5600, radius: 38, moveSpeed: 38.48, contactDamage: 18,
             preferredRange: 186, orbitBias: 0, telegraphDuration: 1.30, recoveryDuration: 1.57,
             recoveryDamageMultiplier: 1.31, attackCooldown: 13.0),
        Self(id: .arachna, name: "Снежная матка", tactic: "Хрупкая кладка", accentHex: "#f0b5db",
             appearsAt: 900, maxHealth: 8000, radius: 40, moveSpeed: 61.8, contactDamage: 18,
             preferredRange: 141, orbitBias: 0.44, telegraphDuration: 1.24, recoveryDuration: 1.30,
             recoveryDamageMultiplier: 1.22, attackCooldown: 13.1),
    ]

    fileprivate static let neon = [
        Self(id: .dockkeeper, name: "Крановщик магистрали", tactic: "Дежурный ток", accentHex: "#ffba7d",
             appearsAt: 180, maxHealth: 4410, radius: 38, moveSpeed: 48.6, contactDamage: 16.2,
             preferredRange: 154, orbitBias: 0.16, telegraphDuration: 1.34, recoveryDuration: 1.38,
             recoveryDamageMultiplier: 1.27, attackCooldown: 12.8),
        Self(id: .serpent, name: "Проводник", tactic: "Короткое замыкание", accentHex: "#cba9ff",
             appearsAt: 360, maxHealth: 8500, radius: 24, moveSpeed: 110, contactDamage: 20,
             preferredRange: 180, orbitBias: -0.46, telegraphDuration: 1.31, recoveryDuration: 1.22,
             recoveryDamageMultiplier: 1.24, attackCooldown: 12.1),
        Self(id: .arachna, name: "Неоновая паучиха", tactic: "Паутина под напряжением", accentHex: "#ff9bdc",
             appearsAt: 540, maxHealth: 8000, radius: 40, moveSpeed: 63, contactDamage: 18,
             preferredRange: 134, orbitBias: 0.36, telegraphDuration: 1.29, recoveryDuration: 1.48,
             recoveryDamageMultiplier: 1.29, attackCooldown: 12.55),
        Self(id: .warden, name: "Импульсный страж", tactic: "Сеть стрелков", accentHex: "#ffe69a",
             appearsAt: 720, maxHealth: 5100, radius: 36, moveSpeed: 58.24, contactDamage: 18,
             preferredRange: 144, orbitBias: -0.14, telegraphDuration: 1.35, recoveryDuration: 1.14,
             recoveryDamageMultiplier: 1.17, attackCooldown: 13.5),
        Self(id: .reaper, name: "Жнец мегаполиса", tactic: "Коса на перехват", accentHex: "#ff937b",
             appearsAt: 900, maxHealth: 4200, radius: 28, moveSpeed: 106.26, contactDamage: 17,
             preferredRange: 145, orbitBias: 0.82, telegraphDuration: 1.40, recoveryDuration: 1.18,
             recoveryDamageMultiplier: 1.24, attackCooldown: 12.9),
    ]

    fileprivate static let orbit = [
        Self(id: .hive, name: "Орбитальный улей", tactic: "Заслон ангаров", accentHex: "#ffc16b",
             appearsAt: 180, maxHealth: 4680, radius: 42, moveSpeed: 30.6, contactDamage: 14.4,
             preferredRange: 193, orbitBias: 0.27, telegraphDuration: 1.38, recoveryDuration: 1.50,
             recoveryDamageMultiplier: 1.27, attackCooldown: 11.9),
        Self(id: .arachna, name: "Гравитационная матка", tactic: "Колодец тяготения", accentHex: "#a6d9ff",
             appearsAt: 360, maxHealth: 6960, radius: 40, moveSpeed: 57.6, contactDamage: 18,
             preferredRange: 131, orbitBias: -0.37, telegraphDuration: 1.33, recoveryDuration: 1.41,
             recoveryDamageMultiplier: 1.29, attackCooldown: 12.2),
        Self(id: .dockkeeper, name: "Крановщик шлюза", tactic: "Боковые створки", accentHex: "#cbb4ff",
             appearsAt: 540, maxHealth: 6300, radius: 38, moveSpeed: 40.5, contactDamage: 18,
             preferredRange: 125, orbitBias: 0.08, telegraphDuration: 1.38, recoveryDuration: 1.52,
             recoveryDamageMultiplier: 1.31, attackCooldown: 12.25),
        Self(id: .reaper, name: "Перехватчик станции", tactic: "Пролёт перехватчика", accentHex: "#ffacdc",
             appearsAt: 720, maxHealth: 4200, radius: 28, moveSpeed: 97.52, contactDamage: 17,
             preferredRange: 182, orbitBias: -0.82, telegraphDuration: 1.31, recoveryDuration: 1.27,
             recoveryDamageMultiplier: 1.30, attackCooldown: 10.85),
        Self(id: .warden, name: "Страж орбитального реле", tactic: "Три порта реле", accentHex: "#ffcf88",
             appearsAt: 900, maxHealth: 5100, radius: 36, moveSpeed: 47.6, contactDamage: 18,
             preferredRange: 153, orbitBias: 0.20, telegraphDuration: 1.32, recoveryDuration: 1.54,
             recoveryDamageMultiplier: 1.33, attackCooldown: 12.1),
    ]

    fileprivate static let hive = [
        Self(id: .arachna, name: "Паучиха колонии", tactic: "Ловчая нить", accentHex: "#e4f2aa",
             appearsAt: 180, maxHealth: 6000, radius: 40, moveSpeed: 62.4, contactDamage: 16.2,
             preferredRange: 88, orbitBias: 0.18, telegraphDuration: 1.28, recoveryDuration: 1.22,
             recoveryDamageMultiplier: 1.34, attackCooldown: 11.6),
        Self(id: .serpent, name: "Пожиратель ходов", tactic: "Выход к кристаллам", accentHex: "#edbe80",
             appearsAt: 360, maxHealth: 8800, radius: 24, moveSpeed: 125, contactDamage: 20,
             preferredRange: 140, orbitBias: 0, telegraphDuration: 1.35, recoveryDuration: 1.28,
             recoveryDamageMultiplier: 1.31, attackCooldown: 11.8),
        Self(id: .hive, name: "Матка выводка", tactic: "Выбраковка выводка", accentHex: "#ffc76c",
             appearsAt: 540, maxHealth: 6500, radius: 42, moveSpeed: 29.24, contactDamage: 16,
             preferredRange: 175, orbitBias: 0.25, telegraphDuration: 1.40, recoveryDuration: 1.43,
             recoveryDamageMultiplier: 1.31, attackCooldown: 13.1),
        Self(id: .reaper, name: "Клинок ядра", tactic: "Рез на упреждение", accentHex: "#ffa6c8",
             appearsAt: 720, maxHealth: 4200, radius: 28, moveSpeed: 108.192, contactDamage: 17,
             preferredRange: 188, orbitBias: 0.72, telegraphDuration: 1.18, recoveryDuration: 1.32,
             recoveryDamageMultiplier: 1.37, attackCooldown: 11.5),
        Self(id: .core, name: "Ядро Роя", tactic: "Контуры реактора", accentHex: "#ff98a0",
             appearsAt: 900, maxHealth: 26000, radius: 56, moveSpeed: 26, contactDamage: 24,
             preferredRange: 200, orbitBias: 0, telegraphDuration: 1.34, recoveryDuration: 1.40,
             recoveryDamageMultiplier: 1.32, attackCooldown: 13.2),
    ]
}

public enum EnemyKind: String, Hashable, Sendable {
    case skitter, brute, gunner, swarm, drone, charger, shielder, egg, mini, blinker, saucer
    case splitter, spitter, eater, nest, coreNode, medic, wingdrone

    public var isAirborne: Bool { self == .drone || self == .saucer || self == .wingdrone }

    public var data: EnemyDefinition {
        switch self {
        case .skitter:
            EnemyDefinition(name: "Клещ", accentHex: "#ffd23f", maxHealth: 6, radius: 9, moveSpeed: 72,
                            contactDamage: 6, experience: 1, armor: 0)
        case .brute:
            EnemyDefinition(name: "Броневик", accentHex: "#ff8a3d", maxHealth: 40, radius: 15, moveSpeed: 44,
                            contactDamage: 11, experience: 4, armor: 0.30)
        case .gunner:
            EnemyDefinition(name: "Стрелок", accentHex: "#ff5fd2", maxHealth: 18, radius: 12, moveSpeed: 58,
                            contactDamage: 7, experience: 3, armor: 0)
        case .swarm:
            EnemyDefinition(name: "Искровик", accentHex: "#ff3b3b", maxHealth: 4, radius: 8, moveSpeed: 128,
                            contactDamage: 16, experience: 1, armor: 0)
        case .drone, .wingdrone:
            EnemyDefinition(name: "Микродрон", accentHex: "#ff9968", maxHealth: 16, radius: 8.6, moveSpeed: 130,
                            contactDamage: 7, experience: 2, armor: 0)
        case .charger:
            EnemyDefinition(name: "Рогач", accentHex: "#ffb43d", maxHealth: 30, radius: 13, moveSpeed: 52,
                            contactDamage: 14, experience: 3, armor: 0)
        case .shielder:
            EnemyDefinition(name: "Щитоносец", accentHex: "#a77bff", maxHealth: 36, radius: 14, moveSpeed: 46,
                            contactDamage: 9, experience: 4, armor: 0)
        case .medic:
            EnemyDefinition(name: "Ремонтник", accentHex: "#5dff9b", maxHealth: 24, radius: 11, moveSpeed: 62,
                            contactDamage: 6, experience: 4, armor: 0)
        case .egg:
            EnemyDefinition(name: "Кладка", accentHex: "#f0b5db", maxHealth: 22, radius: 9, moveSpeed: 0,
                            contactDamage: 0, experience: 0, armor: 0)
        case .mini:
            EnemyDefinition(name: "Осколок", accentHex: "#8dff6a", maxHealth: 6, radius: 7, moveSpeed: 98,
                            contactDamage: 5, experience: 1, armor: 0)
        case .blinker:
            EnemyDefinition(name: "Фантом", accentHex: "#ff4fd8", maxHealth: 20, radius: 10, moveSpeed: 64,
                            contactDamage: 9, experience: 3, armor: 0)
        case .saucer:
            EnemyDefinition(name: "Тарелка-наводчик", accentHex: "#ffd080", maxHealth: 104, radius: 22, moveSpeed: 125,
                            contactDamage: 15, experience: 13, armor: 0)
        case .splitter:
            EnemyDefinition(name: "Делитель", accentHex: "#8dff6a", maxHealth: 26, radius: 14, moveSpeed: 56,
                            contactDamage: 9, experience: 2, armor: 0)
        case .spitter:
            EnemyDefinition(name: "Плевун", accentHex: "#c6ff3d", maxHealth: 26, radius: 12, moveSpeed: 50,
                            contactDamage: 6, experience: 3, armor: 0)
        case .eater:
            EnemyDefinition(name: "Пожиратель", accentHex: "#b38bff", maxHealth: 50, radius: 12, moveSpeed: 84,
                            contactDamage: 8, experience: 5, armor: 0)
        case .nest:
            EnemyDefinition(name: "Гнездо Роя", accentHex: "#ff3b5c", maxHealth: 100, radius: 26, moveSpeed: 0,
                            contactDamage: 0, experience: 0, armor: 0)
        case .coreNode:
            EnemyDefinition(name: "Узел щита", accentHex: "#ff98a0", maxHealth: 1, radius: 16, moveSpeed: 0,
                            contactDamage: 0, experience: 0, armor: 0)
        }
    }
}

public struct EnemyDefinition: Sendable {
    public let name: String
    public let accentHex: String
    public let maxHealth: Double
    public let radius: Double
    public let moveSpeed: Double
    public let contactDamage: Double
    public let experience: Int
    public let armor: Double
}
