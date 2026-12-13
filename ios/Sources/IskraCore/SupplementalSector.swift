/// The additional v34 expedition sectors, outside the five-sector campaign.
public enum SupplementalSectorID: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case foundry, dock

    public var id: String { rawValue }

    public var practiceSeed: UInt64 {
        switch self {
        case .foundry: 0x464F554E
        case .dock: 0x444F434B
        }
    }

    public var definition: SupplementalSectorDefinition {
        switch self {
        case .foundry: .foundry
        case .dock: .dock
        }
    }
}

public enum SupplementalSectorUnlock: String, Equatable, Sendable {
    case swarmCore = "win"
    case polarSluice = "spillwaySluice"

    public var achievementID: String { rawValue }

    public var map: MapID {
        switch self {
        case .swarmCore: .hive
        case .polarSluice: .cryo
        }
    }

    public var boss: BossID {
        switch self {
        case .swarmCore: .core
        case .polarSluice: .sluice
        }
    }

    public var requirementText: String {
        switch self {
        case .swarmCore: "Уничтожьте Ядро Роя"
        case .polarSluice: "Победите Полярный затвор на Криобазе"
        }
    }
}

public struct SupplementalSectorDefinition: Identifiable, Equatable, Sendable {
    public let id: SupplementalSectorID
    public let name: String
    public let code: String
    public let summary: String
    public let unlock: SupplementalSectorUnlock
    public let palette: SupplementalSectorPalette
    public let multipliers: SupplementalSectorMultipliers
    public let hazard: SupplementalSectorHazard
    public let route: SupplementalSectorRoute
    public let bossSchedule: [SupplementalSectorBossEncounter]
}

public struct SupplementalSectorPalette: Equatable, Sendable {
    public let groundHex: String
    public let groundSecondaryHex: String
    public let gridHex: String
    public let gridMajorHex: String
    public let crossHex: String
    public let noteHex: String
    public let decorationHex: String
    public let decorationSecondaryHex: String
    public let accentHex: String
    public let enemyHex: String
    public let enemyDarkHex: String
    public let enemyLightHex: String
    public let enemyEyeHex: String
    public let fogHex: String
    public let structureHex: String
    public let structureAccentHex: String
}

public struct SupplementalSectorMultipliers: Equatable, Sendable {
    public let enemyHealth: Double
    public let enemySpeed: Double
    public let spawnRate: Double
    public let contactDamage: Double
    public let scrap: Double
}

public struct SupplementalSectorHazard: Equatable, Sendable {
    public enum Geometry: Equatable, Sendable {
        /// The heading is the seam direction. Cycle zero strikes its clockwise half in native battle space.
        case inductionPlate(radius: Double, period: Double, warningAt: Double, impactAt: Double, heading: Double,
                            enemyDamageFraction: Double)
        /// Left and right take alternating half-periods, starting with a warning on the left.
        case dockShutters(offset: Double, halfWidth: Double, halfDepth: Double, halfPeriod: Double, warningDuration: Double)
    }

    public struct ProceduralPlacement: Equatable, Sendable {
        public let cellSize: Double
        public let chance: Double
        public let seed: Int
    }

    public let name: String
    public let summary: String
    public let accentHex: String
    public let center: Vector2
    public let phaseOffset: Double
    public let geometry: Geometry
    public let reach: Double
    /// An induction impulse or newly closing shutter deals damage once per cycle.
    public let basePlayerDamage: Double
    public let playerDamagePerMinute: Double
    public let proceduralPlacement: ProceduralPlacement?
}

/// Route coordinates are in native battle space, with north along positive Y.
public struct SupplementalSectorRoute: Equatable, Sendable {
    public let beaconName: String
    public let bypassName: String
    public let shortcutName: String
    public let bypassNote: String
    public let shortcutNote: String
    public let safePath: [Vector2]
    public let shortcutPaths: [[Vector2]]
    public let labelPositions: [Vector2]
    public let beacon: Vector2
    public let bossEntry: Vector2
    public let cache: Vector2
    public let obstacles: [SupplementalSectorObstacle]

    public var beaconReach: Double { 34 }
    public var cacheReach: Double { 20 }
    public var cacheScrap: Int { 12 }
}

public struct SupplementalSectorObstacle: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case pipes, silo, console, crate, tank, reactor, dockpost, wall, container
    }

    public let id: Int
    public let kind: Kind
    public let position: Vector2
    public let rotated: Bool
    public let shape: BattleObstacleShape
    public let height: Double
    /// Generated fixtures retain their v34 grid coordinates for model lookup.
    public let sourceCell: SupplementalExpeditionCell?

    // structures.js BLD_T. Authored fixtures use a constant seed sample of 0.62.
    static func fixture(id: Int, kind: Kind, position: Vector2, rotated: Bool,
                        sourceCell: SupplementalExpeditionCell? = nil, sample: (Int) -> Double) -> Self {
        func rectangle(_ halfWidth: Double, _ halfDepth: Double) -> BattleObstacleShape {
            if rotated { return .rectangle(halfWidth: halfDepth, halfDepth: halfWidth) }
            return .rectangle(halfWidth: halfWidth, halfDepth: halfDepth)
        }

        let shape: BattleObstacleShape
        let height: Double
        switch kind {
        case .pipes: (shape, height) = (rectangle(46 + sample(1) * 12, 9), 30)
        case .silo: (shape, height) = (.circle(radius: 20 + sample(1) * 7), 46 + sample(2) * 18)
        case .console: (shape, height) = (rectangle(22, 13), 22)
        case .crate: (shape, height) = (rectangle(30 + sample(1) * 8, 16), sample(2) < 0.5 ? 42 : 22)
        case .tank: (shape, height) = (.circle(radius: 22 + sample(1) * 6), 40 + sample(2) * 16)
        case .reactor: (shape, height) = (.circle(radius: 16 + sample(1) * 4 + 4), 70 + sample(2) * 20)
        case .dockpost: (shape, height) = (rectangle(13, 16), 62)
        case .wall: (shape, height) = (rectangle(48 + sample(1) * 14, 8), 34)
        case .container: (shape, height) = (rectangle(40 + sample(1) * 12, 14), sample(2) < 0.45 ? 52 : 26)
        }
        return Self(id: id, kind: kind, position: position, rotated: rotated, shape: shape, height: height, sourceCell: sourceCell)
    }
}

public struct SupplementalSectorBossEncounter: Identifiable, Equatable, Sendable {
    public let id: BossID
    public let name: String
    public let appearsAt: Double
    public let isFinal: Bool
}

extension SupplementalSectorID {
    /// The authored expedition wave composition before the sector's rate multiplier.
    func standardWave(atMinute minute: Int) -> CampaignWaveDefinition {
        let base = CampaignWaves.wave(on: .rust, minute: minute, mode: .standard)
        guard (1 ..< 20).contains(minute) else { return base }
        var pool = base.pool

        func increase(_ role: CampaignWaveRole, by addition: Int) {
            if let index = pool.firstIndex(where: { $0.role == role }) {
                pool[index] = CampaignWaveWeight(role, pool[index].weight + addition)
            } else {
                pool.append(CampaignWaveWeight(role, addition))
            }
        }

        switch (self, minute) {
        case (.foundry, 1): increase(.charger, by: 1)
        case (.foundry, 2): pool = [.init(.bug, 9), .init(.tank, 2), .init(.charger, 2)]
        case (.foundry, 3): pool = [.init(.bug, 8), .init(.tank, 3), .init(.splitter, 2), .init(.charger, 1)]
        case (.foundry, 4 ... 5):
            increase(.charger, by: 1)
            increase(.shielder, by: 1)
        case (.foundry, _):
            increase(.tank, by: 1)
            increase(.shielder, by: 1)
        case (.dock, 1): pool = [.init(.bug, 9), .init(.tank, 2)]
        case (.dock, 2): pool = [.init(.bug, 8), .init(.tank, 2), .init(.charger, 1), .init(.shielder, 1)]
        case (.dock, _):
            increase(.tank, by: 2)
            increase(.shielder, by: 1)
        }
        return CampaignWaveDefinition(rate: base.rate, capacity: base.capacity, pool: pool)
    }
}

private extension SupplementalSectorDefinition {
    // v34 data.js SECTORS/BOSS_LINEUP, world.js HAZ, routes.js SECTOR_ROUTES and structures.js BLD_T.
    static let foundry = Self(
        id: .foundry, name: "Индукционная литейная", code: "С-6",
        summary: "Открытые площадки и индукционные плиты. Победа над Стражем Реле открывает генератор «Теплосброс».",
        unlock: .swarmCore,
        palette: .init(groundHex: "#100d0a", groundSecondaryHex: "#1b1711", gridHex: "#292318", gridMajorHex: "#443625",
                       crossHex: "#ac8054", noteHex: "#967157", decorationHex: "#59482f", decorationSecondaryHex: "#3f685b",
                       accentHex: "#83ebcb", enemyHex: "#ff784b", enemyDarkHex: "#2a1109", enemyLightHex: "#ffb48d",
                       enemyEyeHex: "#fff0b0", fogHex: "#0a0705", structureHex: "#c79572", structureAccentHex: "#7ef2c6"),
        multipliers: .init(enemyHealth: 2.6, enemySpeed: 1.08, spawnRate: 1.26, contactDamage: 1.35, scrap: 2.5),
        hazard: .init(name: "Индукционные плиты",
                      summary: "Штриховка предупреждает, какая половина плиты даст импульс. Перейдите за шов или выйдите за обод. Следующий импульс ударит по другой половине.",
                      accentHex: "#ffb86a", center: point(0, 184), phaseOffset: 5,
                      geometry: .inductionPlate(radius: 74, period: 7.5, warningAt: 5.6, impactAt: 6.7, heading: 0,
                                                enemyDamageFraction: 0.65),
                      reach: 74, basePlayerDamage: 12, playerDamagePerMinute: 0.6,
                      proceduralPlacement: .init(cellSize: 770, chance: 0.38, seed: 686)),
        route: .init(beaconName: "Маяк плавильни", bypassName: "Сервисная галерея", shortcutName: "Индукционный мост",
                     bypassNote: "Обход ловушки", shortcutNote: "Короткий путь через ловушку",
                     safePath: [.zero, point(-66, 46), point(-148, 104), point(-148, 270), point(-94, 352), point(0, 436)],
                     shortcutPaths: [[.zero, point(0, 436)]], labelPositions: [point(-104, 92), point(19, 58)],
                     beacon: point(0, 436), bossEntry: point(18, 576), cache: point(0, 168),
                     obstacles: [
                         obstacle(1, .pipes, -109, 176, rotated: true),
                         obstacle(2, .silo, -211, 196),
                         obstacle(3, .console, -54, 298),
                         obstacle(4, .crate, 116, 107, rotated: true),
                         obstacle(5, .tank, 122, 252),
                         obstacle(6, .reactor, 133, 368),
                     ]),
        bossSchedule: encounters([(.warden, "СТРАЖ РЕЛЕ"), (.reaper, "ЖНЕЦ"), (.hammer, "МОЛОТ")])
    )

    static let dock = Self(
        id: .dock, name: "Сборочный док", code: "С-8",
        summary: "Створки перекрывают короткие проходы по очереди. Боковая галерея ведёт к маяку.",
        unlock: .polarSluice,
        palette: .init(groundHex: "#0a1019", groundSecondaryHex: "#111f2b", gridHex: "#182b3a", gridMajorHex: "#2c495b",
                       crossHex: "#7398ac", noteHex: "#52778c", decorationHex: "#29475d", decorationSecondaryHex: "#557989",
                       accentHex: "#ffc777", enemyHex: "#ff805b", enemyDarkHex: "#33100b", enemyLightHex: "#ffd0ac",
                       enemyEyeHex: "#ffd168", fogHex: "#06090f", structureHex: "#7e9cae", structureAccentHex: "#ffc777"),
        multipliers: .init(enemyHealth: 2.95, enemySpeed: 1.07, spawnRate: 1.28, contactDamage: 1.4, scrap: 2.8),
        hazard: .init(name: "Сборочные створки",
                      summary: "Створки перекрывают проходы по очереди. Пунктир предупреждает о смыкании, бирюзовая стрелка показывает открытый проход. Боковая галерея открыта всегда.",
                      accentHex: "#ffc777", center: point(0, 204), phaseOffset: 0,
                      geometry: .dockShutters(offset: 64, halfWidth: 52, halfDepth: 16, halfPeriod: 3.2, warningDuration: 1.1),
                      reach: 148, basePlayerDamage: 13, playerDamagePerMinute: 0.6, proceduralPlacement: nil),
        route: .init(beaconName: "Маяк сборочного дока", bypassName: "Боковая галерея", shortcutName: "Проходы I / II",
                     bypassNote: "Свободный обход для тяжёлых корпусов", shortcutNote: "Створки чередуются. Выбирайте проход со стрелкой",
                     safePath: [.zero, point(-100, 70), point(-194, 115), point(-194, 299), point(-124, 382), point(0, 448)],
                     shortcutPaths: [-64.0, 64].map { [.zero, point($0, 106), point($0, 266), point(0, 328), point(0, 448)] },
                     labelPositions: [point(-122, 67), point(0, 76)],
                     beacon: point(0, 448), bossEntry: point(14, 588), cache: point(0, 328),
                     obstacles: [
                         obstacle(1, .dockpost, -129, 204),
                         obstacle(2, .dockpost, 0, 204),
                         obstacle(3, .dockpost, 129, 204),
                         obstacle(4, .wall, -254, 204, rotated: true),
                         obstacle(5, .container, 218, 232, rotated: true),
                         obstacle(6, .console, -90, 337),
                     ]),
        bossSchedule: encounters([(.dockkeeper, "КРАНОВЩИК"), (.warden, "СТРАЖ РЕЛЕ"), (.hammer, "МОЛОТ")])
    )

    static func point(_ x: Double, _ y: Double) -> Vector2 { Vector2(x: x, y: y) }

    static func obstacle(_ id: Int, _ kind: SupplementalSectorObstacle.Kind, _ x: Double, _ y: Double,
                         rotated: Bool = false) -> SupplementalSectorObstacle {
        SupplementalSectorObstacle.fixture(id: id, kind: kind, position: point(x, y), rotated: rotated) { _ in 0.62 }
    }

    static func encounters(_ lineup: [(BossID, String)]) -> [SupplementalSectorBossEncounter] {
        (lineup + [(.core, "ЯДРО РОЯ")]).enumerated().map { index, encounter in
            SupplementalSectorBossEncounter(id: encounter.0, name: encounter.1, appearsAt: Double(index + 1) * 300,
                                            isFinal: encounter.0 == .core)
        }
    }
}
