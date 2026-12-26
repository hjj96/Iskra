/// The invulnerable landing is the only time an introduction can take the
/// place of live boss status. Replaying a checkpoint resumes the same pose.
public struct BossArrival: Identifiable, Equatable, Sendable {
    public let id: Int
    public let boss: BossID
    public let name: String
    /// Same rig namespace as the arena. The older portrait identifier
    /// omits the Rust sector and cannot be used to select a 3D assembly.
    public let sector: String
    public let artwork: String
    public let hint: String
    public let progress: Double

    public init?(_ hud: BattleHUD, on map: MapID, expedition: SupplementalExpeditionProgress? = nil) {
        guard let boss = hud.boss, hud.bossCue == nil, !hud.bossVulnerable, hud.bossHealth > 0,
              let transition = hud.bossTransition, transition.kind == .arrival,
              (0..<1).contains(transition.progress) else { return nil }

        self.id = transition.actorID
        self.progress = transition.progress
        self.boss = boss
        self.sector = expedition?.id.rawValue ?? map.rawValue
        if let expedition {
            guard let encounter = expedition.activeBoss, encounter.id == boss else { return nil }
            name = encounter.name
            artwork = "boss-\(expedition.id.rawValue)-\(boss.rawValue)"
            // The expedition core deploys a brood before the sweeping beams.
            hint = switch boss {
            case .core: "Отойдите от Ядра при вылете Роя"
            case .warden: "Уходите с линии разряда"
            case .reaper: "Уклонитесь от кос на возврате"
            case .dockkeeper: "Ищите проход между створками"
            default: Self.cue(for: boss, on: .rust)
            }
        } else {
            name = map.bossDefinition(boss).name
            artwork = Self.portrait(for: boss, on: map)
            hint = Self.cue(for: boss, on: map)
        }
    }

    /// The original five Rust portraits are the only unprefixed campaign art.
    public static func portrait(for boss: BossID, on map: MapID) -> String {
        map == .rust ? "boss-\(boss.rawValue)" : "boss-\(map.rawValue)-\(boss.rawValue)"
    }

    /// A single instruction for the pilot, shared with the encounter notebook.
    /// Keep the full multi-phase explanations in EncounterCatalog.
    public static func cue(for boss: BossID, on map: MapID) -> String {
        switch (map, boss) {
        case (.cryo, .hammer): "Обходите ледяной след"
        case (.cryo, .warden): "Обойдите Стража сбоку"
        case (.cryo, .serpent): "Ищите проход между полосами льда"
        case (.cryo, .arachna): "Разбейте кладки до удара"
        case (.neon, .dockkeeper): "Держитесь между рельсами"
        case (.neon, .serpent): "Шагните поперёк луча"
        case (.neon, .arachna): "Обходите метки паутины"
        case (.neon, .warden): "Сначала сбейте стрелков"
        case (.neon, .reaper): "Отойдите перед взмахом косы"
        case (.orbit, .hive): "Держитесь между полосами"
        case (.orbit, .arachna): "Выйдите из воронки вбок"
        case (.orbit, .dockkeeper): "Сначала держитесь центра"
        case (.orbit, .reaper): "Шагните поперёк курса"
        case (.orbit, .warden): "Выйдите из круга разряда"
        case (.hive, .arachna): "Разорвите нить рывком"
        case (.hive, .serpent): "Уходите с линии броска"
        case (.hive, .hive): "Заманите Рой в круг и выйдите"
        case (.hive, .reaper): "Метка замрёт — смените курс"
        case (_, .hammer): "При таране уходите вбок"
        case (_, .dockkeeper): "Уходите с линии гарпуна"
        case (_, .warden): "Обходите раскалённый шов"
        case (_, .serpent): "Выйдите за край петли"
        case (_, .hive): "Займите безопасную соту"
        case (_, .sluice): "Займите сухой островок"
        case (_, .core): "Двигайтесь между лучами"
        case (_, .arachna): "Выйдите из круга приземления"
        case (_, .reaper): "Уклонитесь от кос на возврате"
        case (_, .twins): "Обойдите огонь и луч льда"
        case (_, .breaker): "Уходите с пути отлетевших рук"
        }
    }
}
