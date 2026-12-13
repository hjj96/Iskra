import Foundation

public enum EncounterSource: Hashable, Sendable {
    case campaign(MapID)
    case quickSortie
    case operation(OperationID)

    var storageKey: String {
        switch self {
        case .campaign(let map): "campaign.\(map.rawValue)"
        case .quickSortie: "quickSortie.rust"
        case .operation(let operation): "operation.\(operation.rawValue)"
        }
    }

    var bosses: [BossID] {
        switch self {
        case .campaign(let map): map.data.bosses
        case .quickSortie: BattleConfiguration.quickSortieBosses
        case .operation: []
        }
    }

    var tracksCombat: Bool {
        switch self {
        case .campaign, .quickSortie: true
        case .operation: false
        }
    }
}

public enum EncounterBossStatus: Equatable, Sendable {
    case unknown, sighted, defeated
}

public enum CombatNotebookAchievement: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case chemist = "rx4"
    case orchestra = "link3"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .chemist: "Химик"
        case .orchestra: "Оркестр"
        }
    }

    public var requirement: String {
        switch self {
        case .chemist: "Вызовите 4 разные реакции за одну вылазку кампании."
        case .orchestra: "Соберите 3 действующие одновременно связки за одну вылазку кампании."
        }
    }

    public var scrapReward: Int {
        switch self {
        case .chemist: 150
        case .orchestra: 250
        }
    }
}

/// A batch of first encounters witnessed in one run. A mode and map accompany every batch.
public struct EncounterObservation: Equatable, Sendable {
    public let source: EncounterSource
    public let enemies: Set<EnemyKind>
    public let variants: Set<EnemyVariant>
    public let bosses: Set<BossID>
    public let defeatedBosses: Set<BossID>
    public let reactions: Set<StatusReaction>
    public let links: Set<WeaponLink>
    public let evolutions: Set<EvolutionID>
    public let achievements: Set<CombatNotebookAchievement>

    init(source: EncounterSource, enemies: Set<EnemyKind>, variants: Set<EnemyVariant>,
         bosses: Set<BossID>, defeatedBosses: Set<BossID>, reactions: Set<StatusReaction> = [],
         links: Set<WeaponLink> = [], evolutions: Set<EvolutionID> = [], achievements: Set<CombatNotebookAchievement> = []) {
        self.source = source
        self.enemies = enemies
        self.variants = variants
        self.bosses = bosses
        self.defeatedBosses = defeatedBosses
        self.reactions = reactions
        self.links = links
        self.evolutions = evolutions
        self.achievements = achievements
    }
}

public struct EncounterTracker: Sendable {
    private let source: EncounterSource
    private var seenEnemies = Set<EnemyKind>()
    private var seenVariants = Set<EnemyVariant>()
    private var seenBosses = Set<BossID>()
    private var defeated = Set<BossID>()
    private var seenReactions = Set<StatusReaction>()
    private var seenLinks = Set<WeaponLink>()
    private var seenEvolutions = Set<EvolutionID>()
    private var reachedAchievements = Set<CombatNotebookAchievement>()

    public init(source: EncounterSource) {
        self.source = source
    }

    public mutating func observe(_ snapshot: BattleSnapshot, viewport: PrototypeOverdriveViewport? = nil) -> EncounterObservation? {
        guard !snapshot.isPractice, snapshot.supplementalExpedition == nil else { return nil }
        let origin: EncounterSource
        switch source {
        case .campaign(let map):
            // Both Rust modes enter through the campaign route, including on resume.
            guard snapshot.campaignRoute?.sector == map else { return nil }
            origin = snapshot.isQuickSortie ? .quickSortie : source
        case .quickSortie:
            guard snapshot.isQuickSortie else { return nil }
            origin = source
        case .operation(let operation):
            guard snapshot.operation?.id == operation else { return nil }
            origin = source
        }

        var enemies = Set<EnemyKind>()
        var variants = Set<EnemyVariant>()
        for actor in snapshot.enemies where actor.health > 0 {
            guard let kind = actor.kind, viewport?.containsEncounter(actor) != false else { continue }
            if seenEnemies.insert(kind).inserted { enemies.insert(kind) }
            if let variant = actor.variant?.kind, seenVariants.insert(variant).inserted { variants.insert(variant) }
        }

        var defeatedBosses = Set<BossID>()
        for boss in snapshot.defeatedBossIDs where !defeated.contains(boss) && origin.bosses.contains(boss) {
            defeated.insert(boss)
            defeatedBosses.insert(boss)
        }
        var bosses = defeatedBosses.subtracting(seenBosses)
        if let boss = snapshot.hud.boss, !seenBosses.contains(boss), origin.bosses.contains(boss) {
            bosses.insert(boss)
        }
        seenBosses.formUnion(bosses)

        var reactions = Set<StatusReaction>()
        var links = Set<WeaponLink>()
        var evolutions = Set<EvolutionID>()
        var achievements = Set<CombatNotebookAchievement>()
        if origin.tracksCombat {
            let runReactions = snapshot.discoveredStatusReactions
            reactions = runReactions.subtracting(seenReactions)
            seenReactions.formUnion(reactions)

            let activeLinks = Set(snapshot.loadout?.activeWeaponLinks ?? [])
            links = activeLinks.union(snapshot.weaponLinkPulses.compactMap(\.link)).subtracting(seenLinks)
            seenLinks.formUnion(links)

            let installed = Set(snapshot.loadout?.weapons.compactMap(\.evolution) ?? [])
            evolutions = installed.subtracting(seenEvolutions)
            seenEvolutions.formUnion(evolutions)

            if runReactions.count >= 4, reachedAchievements.insert(.chemist).inserted { achievements.insert(.chemist) }
            if activeLinks.count >= 3, reachedAchievements.insert(.orchestra).inserted { achievements.insert(.orchestra) }
        }

        guard !enemies.isEmpty || !variants.isEmpty || !bosses.isEmpty || !defeatedBosses.isEmpty
                || !reactions.isEmpty || !links.isEmpty || !evolutions.isEmpty || !achievements.isEmpty else { return nil }
        return EncounterObservation(source: origin, enemies: enemies, variants: variants,
                                    bosses: bosses, defeatedBosses: defeatedBosses,
                                    reactions: reactions, links: links, evolutions: evolutions, achievements: achievements)
    }
}

private extension PrototypeOverdriveViewport {
    func containsEncounter(_ actor: EnemyState) -> Bool {
        let x = max(0, abs(actor.position.x - center.x) - halfExtent.x)
        let y = max(0, abs(actor.position.y - center.y) - halfExtent.y)
        return x * x + y * y <= actor.radius * actor.radius
    }
}

struct EncounterNotebookRecord: Codable, Equatable, Sendable {
    var enemies = Set<String>()
    var variants = Set<String>()
    var bosses = Set<String>()
    var defeatedBosses = Set<String>()
    var reactions = Set<String>()
    var links = Set<String>()
    var evolutions = Set<String>()

    init() {}

    mutating func record(_ discovery: EncounterObservation) {
        enemies.formUnion(discovery.enemies.map(\.rawValue))
        variants.formUnion(discovery.variants.map(\.rawValue))
        bosses.formUnion(discovery.bosses.map(\.rawValue))
        defeatedBosses.formUnion(discovery.defeatedBosses.map(\.rawValue))
        if discovery.source.tracksCombat {
            reactions.formUnion(discovery.reactions.map(\.rawValue))
            links.formUnion(discovery.links.map(\.rawValue))
            evolutions.formUnion(discovery.evolutions.map(\.rawValue))
        }
    }

    private enum CodingKeys: String, CodingKey { case enemies, variants, bosses, defeatedBosses, reactions, links, evolutions }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func identifiers(_ key: CodingKeys) -> Set<String> {
            let entries = (try? container.decode([SavedIdentifier].self, forKey: key)) ?? []
            return Set(entries.compactMap(\.value))
        }
        enemies = identifiers(.enemies)
        variants = identifiers(.variants)
        bosses = identifiers(.bosses)
        defeatedBosses = identifiers(.defeatedBosses)
        reactions = identifiers(.reactions)
        links = identifiers(.links)
        evolutions = identifiers(.evolutions)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enemies.sorted(), forKey: .enemies)
        try container.encode(variants.sorted(), forKey: .variants)
        try container.encode(bosses.sorted(), forKey: .bosses)
        try container.encode(defeatedBosses.sorted(), forKey: .defeatedBosses)
        try container.encode(reactions.sorted(), forKey: .reactions)
        try container.encode(links.sorted(), forKey: .links)
        if !evolutions.isEmpty { try container.encode(evolutions.sorted(), forKey: .evolutions) }
    }

    private struct SavedIdentifier: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }
}

/// Independent records from completed, failed or withdrawn campaign runs, as in the web profile.
public struct SectorPlayRecord: Codable, Equatable, Sendable {
    public private(set) var attempts: Int = 0
    public private(set) var bestTime: Double = 0
    public private(set) var bestLevel: Int = 0
    public private(set) var bestKills: Int = 0

    init() {}

    mutating func record(_ result: BattleResult) {
        if attempts < Int.max { attempts += 1 }
        bestTime = max(bestTime, Self.normalizedTime(result.elapsed))
        bestLevel = max(bestLevel, result.level)
        bestKills = max(bestKills, result.kills)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let time = (try? container.decode(Double.self, forKey: .bestTime)) ?? 0
        bestTime = Self.normalizedTime(time)
        bestLevel = max(0, (try? container.decode(Int.self, forKey: .bestLevel)) ?? 0)
        bestKills = max(0, (try? container.decode(Int.self, forKey: .bestKills)) ?? 0)
        attempts = max(0, (try? container.decode(Int.self, forKey: .attempts)) ?? 0)
    }

    private static func normalizedTime(_ time: Double) -> Double {
        (0..<Double(Int.max)).contains(time) ? time : 0
    }
}

public enum EncounterCatalog {
    public static let enemies: [EnemyKind] = [
        .skitter, .brute, .swarm, .gunner, .charger, .splitter, .shielder, .medic, .blinker, .eater, .spitter,
        .saucer, .wingdrone, .mini, .drone, .nest, .egg, .coreNode,
    ]

    public static func name(of enemy: EnemyKind) -> String {
        enemy == .drone ? "Микродрон Улья" : enemy.data.name
    }

    public static func behavior(of enemy: EnemyKind) -> String {
        switch enemy {
        case .skitter: "Базовая единица Роя. Берёт числом."
        case .brute: "Толстый панцирь гасит 30% урона."
        case .swarm: "Взрывается рядом с целью. Держите дистанцию."
        case .gunner: "Держит дистанцию. Перед выстрелом отмечает линию прицела."
        case .charger: "Замирает, целится и бросается вперёд."
        case .splitter: "При гибели распадается на три осколка."
        case .shielder: "Прикрывает соседей щитом и снижает входящий урон."
        case .medic: "Чинит соседние машины. Уничтожайте первым."
        case .blinker: "Телепортируется рядом с целью."
        case .eater: "Поглощает кристаллы опыта и растёт. При гибели возвращает накопленный опыт."
        case .spitter: "Заранее отмечает место падения кислоты. Обходите лужу."
        case .saucer: "Ведёт звено в налёт. Сбейте ведущего до удара или укройтесь между полосами."
        case .wingdrone: "Держится по краям строя тарелки. После потери ведущего выходит из строя и ведёт огонь."
        case .mini: "Быстрый осколок Делителя."
        case .drone: "Летающая машина, которую выпускает Улей."
        case .nest: "Выпускает машины, пока цело. После созревания посылает элиту."
        case .egg: "Кладка Паучихи. Разбейте до появления выводка."
        case .coreNode: "Поддерживает щит Ядра Роя. Разбейте узлы, чтобы открыть реактор."
        }
    }

    public static func advice(for boss: BossID, on map: MapID) -> String {
        switch (boss, map) {
        case (.hammer, .cryo): "Уходите поперёк линии тарана. После заноса Ледокол уязвим."
        case (.hammer, _): "Уходите поперёк полосы тарана. Стена или удар пресса могут остановить Молота. Атакуйте, пока привод открыт."
        case (.dockkeeper, .rust): "Перед гарпуном выйдите из длинной полосы прицела. Атакуйте во время паузы после выстрела."
        case (.dockkeeper, _): "Ищите просвет между перекрываемыми проходами. После последней атаки привод открывается."
        case (.warden, _): "Уходите поперёк отмеченных полос. Створки открываются после разряда."
        case (.serpent, _): "Следите за линией броска и огнём сегментов. Атакуйте, когда откроются жвалы."
        case (.hive, _): "Уклоняйтесь от залпов. Улей останавливается и становится уязвимым, когда раскрываются люки."
        case (.sluice, _): "Ищите проход между полосами сброса. После сброса воды привод открывается."
        case (.arachna, _): "Уходите из кругов приземления и разбивайте кладки. После серии прыжков открывается брюшко."
        case (.reaper, _): "Держитесь вне траектории рывка и летящих кос. Атакуйте, когда Жнец остановится."
        case (.core, _): "Разбивайте узлы щита и следите за лазерами. Когда плиты расходятся, цельтесь в открытый реактор."
        case (.twins, _): "Обойдите веер Жара, затем уйдите с линии луча Инея. Во второй фазе порядок меняется."
        case (.breaker, _): "Обходите полосы отделившихся рук. Атакуйте корпус, пока руки возвращаются к креплениям."
        }
    }
}
