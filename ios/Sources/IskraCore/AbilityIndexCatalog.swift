import Foundation

public enum AbilityIndexSection: String, CaseIterable, Identifiable, Sendable {
    case weapons, evolutions, links, reactions, chassis, editions, overdrive, progression

    public var id: Self { self }

    public var title: String {
        switch self {
        case .weapons: "Орудия"
        case .evolutions: "Эволюции"
        case .links: "Связки"
        case .reactions: "Реакции"
        case .chassis: "Модули и ветки"
        case .editions: "Исполнения"
        case .overdrive: "Рывок и овердрайв"
        case .progression: "Формы и улучшения"
        }
    }

    public var symbol: String {
        switch self {
        case .weapons: "scope"
        case .evolutions: "arrow.triangle.branch"
        case .links: "link"
        case .reactions: "sparkles"
        case .chassis: "cpu"
        case .editions: "diamond"
        case .overdrive: "bolt"
        case .progression: "chart.line.uptrend.xyaxis"
        }
    }
}

public struct AbilityIndexEntry: Identifiable, Equatable, Sendable {
    public struct Detail: Equatable, Sendable {
        public let title: String
        public let text: String
    }

    public enum Artwork: Equatable, Sendable {
        case branch(part: ChassisPart, branch: ChassisBranchID, rank: Int)
        case weaponEdition(WeaponID, variant: String)
    }

    public let id: String
    public let section: AbilityIndexSection
    public let title: String
    public let summary: String
    public let context: String?
    public let colorHex: String?
    public let iconName: String?
    public let artwork: Artwork?
    public let rarity: WeaponRarity?
    public let details: [Detail]

    fileprivate init(id: String, section: AbilityIndexSection, title: String, summary: String,
                     context: String? = nil, colorHex: String? = nil, iconName: String? = nil,
                     artwork: Artwork? = nil, rarity: WeaponRarity? = nil, details: [Detail] = []) {
        self.id = id
        self.section = section
        self.title = title
        self.summary = summary
        self.context = context
        self.colorHex = colorHex
        self.iconName = iconName
        self.artwork = artwork
        self.rarity = rarity
        self.details = details
    }
}

/// Searchable references to the same definitions used by combat and the constructor.
public enum AbilityIndexCatalog {
    public static let entries: [AbilityIndexEntry] = weapons + evolutions + links + reactions + chassis + editions + overdrives + progression

    private static let searchIndex = entries.map { entry in
        let texts = [entry.id, entry.title, entry.summary, entry.context ?? ""]
        let details = entry.details.flatMap { [$0.title, $0.text] }
        return (entry, normalized((texts + details).joined(separator: " ")))
    }

    public static func search(_ query: String, in section: AbilityIndexSection? = nil) -> [AbilityIndexEntry] {
        let words = normalized(query).split(whereSeparator: \.isWhitespace)
        return searchIndex.compactMap { entry, text in
            guard section == nil || entry.section == section, words.allSatisfy({ text.contains($0) }) else { return nil }
            return entry
        }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
            .replacingOccurrences(of: "-", with: " ")
    }

    private static let weapons = WeaponID.allCases.map { weapon in
        let definition = weapon.definition
        let ranks = definition.levels.map { AbilityIndexEntry.Detail(title: "Уровень \($0.level)", text: $0.summary) }
        let context = definition.campaignOnly ? "Орудие кампании" : nil
        return AbilityIndexEntry(id: "weapon/\(weapon.rawValue)", section: .weapons, title: definition.name,
                                 summary: definition.summary, context: context, colorHex: definition.colorHex,
                                 iconName: weapon.iconName(stage: 1), details: ranks)
    }

    private static let evolutions = EvolutionID.allCases.map { evolution in
        let definition = evolution.definition
        let weapon = definition.weapon
        let campaignParts = weapon.catalysts(campaign: true).map(\.displayName).joined(separator: " или ")
        var requirements = [AbilityIndexEntry.Detail(title: "Кампания", text: "Уровень \(Armory.campaignLevelLimit) · \(campaignParts) МК-III")]
        if !weapon.definition.campaignOnly, weapon.evolutions.first == evolution {
            let part = weapon.definition.operationCatalyst.displayName
            requirements.append(.init(title: "Операции", text: "Уровень \(Armory.operationLevelLimit) · \(part) МК-III"))
        }
        return AbilityIndexEntry(id: "evolution/\(evolution.rawValue)", section: .evolutions, title: definition.name,
                                 summary: definition.summary, context: weapon.displayName, colorHex: definition.colorHex,
                                 iconName: weapon.iconName(stage: 4, evolution: evolution), details: requirements)
    }

    private static let links = WeaponLink.allCases.map { link in
        AbilityIndexEntry(id: "link/\(link.rawValue)", section: .links, title: link.displayName, summary: link.summary,
                          context: link.weapons.map(\.displayName).joined(separator: " + "), colorHex: link.colorHex)
    } + WeaponTechnique.allCases.map { technique in
        let detail: (String, String) = switch technique {
        case .returnCut:
            ("Бластер «Вольт» + Тормозное поле", "Скачки молнии «Вольта» наносят на 35% больше урона обычным наземным врагам в тормозном поле.")
        case .grenadeInterrupt:
            ("Гранатомёт + Прерыватель", "Граната наносит на 25% больше урона цели в течение 1,15 с после оглушения Прерывателем.")
        case .frozenCapture:
            ("Хакер + Криолуч или Криополе", "Полная заморозка поднимает порог захвата Хакера на 30%.")
        case .radarGuidance:
            ("Глубокий радар МК-IV + Ракетный рой", "Радар распределяет залп между тремя разнесёнными целями в пределах дальности. По отмеченным целям ракеты стартуют точнее и быстрее доворачивают. Перехват и Гравифокус сохраняют приоритет.")
        case .fireTail:
            ("Хвост Змея на ходовой + Огнемёт", "Взмах хвоста после рывка поджигает задетых врагов и запускает термитную реакцию на корродировавших целях.")
        }
        return AbilityIndexEntry(id: "technique/\(technique.rawValue)", section: .links, title: technique.displayName,
                                 summary: detail.1, context: detail.0, colorHex: technique.colorHex)
    }

    private static let reactions = StatusReaction.allCases.map { reaction in
        let statuses = reaction.statuses.map { status in
            switch status {
            case .burn: "Горение"
            case .chill, .frost, .frozen: "Холод"
            case .shock: "Шок"
            case .corrode: "Коррозия"
            }
        }.joined(separator: " + ")
        return AbilityIndexEntry(id: "reaction/\(reaction.rawValue)", section: .reactions,
                                 title: reaction.displayName, summary: reaction.summary,
                                 context: statuses, colorHex: reaction.colorHex)
    }

    private static let chassis = ChassisPart.allCases.flatMap { part -> [AbilityIndexEntry] in
        let definition = part.chassisDefinition
        let first = definition.ranks.first
        let module = AbilityIndexEntry(id: "module/\(part.rawValue)", section: .chassis, title: part.displayName,
                                       summary: first?.summary ?? definition.role, context: first?.name,
                                       colorHex: part.colorHex, iconName: "module-icon-\(part.rawValue)",
                                       details: definition.ranks.dropFirst().map(rankDetail))
        let branches = definition.branches.map { branch in
            let context = branch.isActive ? "\(part.displayName) · МК-III" : "\(part.displayName) · Архивная ветка"
            var details = branch.ranks.dropFirst().map(rankDetail)
            if let unlock = branch.unlock { details.append(.init(title: "Условие открытия", text: unlock.detail)) }
            return AbilityIndexEntry(id: "branch/\(part.rawValue)/\(branch.id.rawValue)", section: .chassis,
                                     title: branch.name, summary: branch.ranks.first?.summary ?? branch.tag,
                                     context: context, colorHex: branch.colorHex,
                                     artwork: .branch(part: part, branch: branch.id, rank: ChassisBuild.branchRank), details: details)
        }
        return [module] + branches
    }

    private static let editions: [AbilityIndexEntry] = {
        let weaponEditions = WeaponID.allCases.flatMap { weapon in
            weapon.variants.map { edition in
                editionEntry(group: weapon.variantGroup ?? weapon.rawValue, id: edition.id, title: edition.name,
                             host: weapon.displayName, rarity: edition.rarity, gain: edition.gain, cost: edition.cost,
                             minimum: weapon.definition.variantMinimumLevel.map { "Уровень \($0)" }, unlock: edition.unlock,
                             artwork: .weaponEdition(weapon, variant: edition.id))
            }
        }
        let moduleEditions = ChassisPart.allCases.flatMap { part in
            part.chassisDefinition.branches.flatMap { branch in
                branch.variants.map { edition in
                    editionEntry(group: branch.variantGroup ?? "\(part.rawValue)/\(branch.id.rawValue)",
                                 id: edition.id, title: edition.name, host: branch.name, rarity: edition.rarity,
                                 gain: edition.gain, cost: edition.cost, minimum: branch.variantMinimumRank.map(mark),
                                 unlock: edition.unlock,
                                 artwork: .branch(part: part, branch: branch.id, rank: branch.variantMinimumRank ?? ChassisBuild.branchRank))
                }
            }
        }
        var seen = Set<String>()
        return (weaponEditions + moduleEditions).filter { seen.insert($0.id).inserted }
    }()

    private static func editionEntry(group: String, id: String, title: String, host: String, rarity: WeaponRarity,
                                     gain: String, cost: String, minimum: String?, unlock: WeaponVariantUnlock?,
                                     artwork: AbilityIndexEntry.Artwork) -> AbilityIndexEntry {
        var details = [AbilityIndexEntry.Detail(title: "Компромисс", text: cost)]
        if let minimum { details.append(.init(title: "Условие установки", text: minimum)) }
        if let unlock { details.append(.init(title: "Трофейный чертёж", text: unlock.detail)) }
        return AbilityIndexEntry(id: "edition/\(group)/\(id)", section: .editions, title: title, summary: gain,
                                 context: "\(host) · \(rarity.displayName)", colorHex: rarity.colorHex,
                                 artwork: artwork, rarity: rarity, details: details)
    }

    private static let overdrives = [
        AbilityIndexEntry(id: "maneuver/dash", section: .overdrive, title: "Рывок",
                          summary: "Быстро перемещает робота и защищает на время рывка."),
        AbilityIndexEntry(id: "maneuver/overdrive", section: .overdrive, title: "Овердрайв",
                          summary: "При полном заряде усиливает урон в полтора раза, вдвое ускоряет перезарядку и защищает от урона."),
    ] + RobotID.allCases.map { robot in
        let prototype = robot.prototype
        let overdrive = prototype.overdrive
        let context = "\(prototype.name) · \(Int(overdrive.duration)) с"
        let details = prototype.unlock.map { [AbilityIndexEntry.Detail(title: "Условие открытия", text: $0.displayText)] } ?? []
        return AbilityIndexEntry(id: "overdrive/\(overdrive.id.rawValue)", section: .overdrive,
                                 title: overdrive.name, summary: overdrive.summary, context: context,
                                 colorHex: prototype.palette.accentHex, details: details)
    }

    private static let progression: [AbilityIndexEntry] = {
        let forms = ChassisForm.allCases.map { form in
            let context = form.threshold > 0 ? "Форма \(form.code) · от \(form.threshold) рангов деталей" : "Форма \(form.code)"
            return AbilityIndexEntry(id: "form/\(form.code)", section: .progression, title: form.displayName,
                                     summary: form.definition.summary ?? "Стартовая форма корпуса.", context: context)
        }
        let families = ChassisFamily.allCases.map { family in
            let definition = family.definition
            let requirement = definition.requirements.map { piece in
                let branch = piece.part.chassisDefinition.branch(piece.branch)?.name ?? piece.branch.rawValue
                return "\(branch) \(mark(piece.rank))"
            }.joined(separator: " + ")
            return AbilityIndexEntry(id: "family/\(family.rawValue)", section: .progression, title: definition.name,
                                     summary: requirement, context: definition.isActive ? "Семейство корпуса" : "Архивное семейство",
                                     details: [.init(title: "Пути формы", text: "\(definition.pathA) · \(definition.pathB)")])
        }
        let upgrades = PermanentUpgradeID.allCases.map { upgrade in
            let definition = upgrade.data
            return AbilityIndexEntry(id: "upgrade/\(upgrade.rawValue)", section: .progression,
                                     title: definition.name, summary: "\(definition.summary) за ранг",
                                     context: "Мастерская · до \(definition.maxRank) рангов")
        }
        return forms + families + upgrades
    }()

    private static func rankDetail(_ definition: ChassisRankDefinition) -> AbilityIndexEntry.Detail {
        AbilityIndexEntry.Detail(title: "\(mark(definition.rank)) · \(definition.name)", text: definition.summary)
    }

    private static func mark(_ rank: Int) -> String {
        let numerals = ["0", "I", "II", "III", "IV", "V"]
        return "МК-\(numerals[rank])"
    }
}
