/// Stable routes shared by the development tree, Workshop and campaign build goals.
public enum DevelopmentNode: Hashable, Identifiable, Sendable {
    case part(ChassisPart)
    case branch(ChassisPart, ChassisBranchID)
    case weapon(WeaponID)
    case evolution(EvolutionID)
    case form(ChassisForm)
    case family(ChassisFamily)

    public var id: Self { self }

    /// The authored section for this node. Hull forms and families have their own section.
    public var part: ChassisPart? {
        switch self {
        case .part(let part), .branch(let part, _): part
        case .weapon(let weapon): ProgressionMap.weapon(weapon).part
        case .evolution(let evolution): ProgressionMap.weapon(evolution.definition.weapon).part
        case .form, .family: nil
        }
    }

    public var buildGoal: BuildGoal? {
        switch self {
        case .branch(let part, let branch): ProgressionMap.branch(part, branch)?.goal
        case .weapon(let weapon): .weapon(weapon)
        case .evolution(let evolution): .weapon(evolution.definition.weapon)
        case .family(let family): BuildGoal.families.contains(family) ? .family(family) : nil
        case .part, .form: nil
        }
    }

    public var preview: DevelopmentPreview? {
        switch self {
        case .part(let part): .module(part, rank: 0)
        case .branch(let part, let branch): ProgressionMap.branch(part, branch)?.preview()
        case .weapon(let weapon): .weapon(weapon, level: 1)
        case .evolution(let evolution): .evolution(evolution)
        case .form(let form): .form(form)
        case .family(let family): .form(.assault, family: family)
        }
    }
}

public enum DevelopmentPreview: Hashable, Identifiable, Sendable {
    case module(ChassisPart, rank: Int)
    case branch(ChassisPart, ChassisBranchID, rank: Int)
    case weapon(WeaponID, level: Int)
    case evolution(EvolutionID, level: Int = Armory.campaignLevelLimit)
    case form(ChassisForm, family: ChassisFamily? = nil, path: ChassisFormPath = .a)

    public var id: Self { self }
}

/// The v34 tree's ordering and links over the native catalogs. Run progress is supplied separately.
public enum ProgressionMap {
    public static let parts = ChassisPart.allCases.map(Part.init(part:))
    public static let weapons = WeaponID.allCases.map(Weapon.init(weapon:))
    public static let forms = ChassisForm.allCases
    public static let maximumTotalRanks = ChassisPart.allCases.count * ChassisBuild.maxRank

    public static func part(_ part: ChassisPart) -> Part { Part(part: part) }
    public static func weapon(_ weapon: WeaponID) -> Weapon { Weapon(weapon: weapon) }
    public static func family(_ family: ChassisFamily) -> Family { Family(family: family) }

    public static func branch(_ part: ChassisPart, _ branch: ChassisBranchID) -> Branch? {
        part.chassisDefinition.branch(branch).map { Branch(part: part, definition: $0) }
    }

    public static func families(includeArchived: Bool = false) -> [Family] {
        ChassisFamily.allCases.filter { includeArchived || $0.definition.isActive }.map(family)
    }

    public struct Part: Equatable, Identifiable, Sendable {
        public let part: ChassisPart
        public var id: ChassisPart { part }
        public var node: DevelopmentNode { .part(part) }
        public var definition: ChassisPartDefinition { part.chassisDefinition }
        public var ranks: [ChassisRankDefinition] { definition.ranks }
        public var branches: [Branch] { branches(includeArchived: false) }
        public var weapons: [Weapon] { ProgressionMap.weapons.filter { $0.part == part } }
        public var techniques: [Technique] { ProgressionMap.techniques.filter { $0.module == node } }

        public func branches(includeArchived: Bool) -> [Branch] {
            let entries = includeArchived ? definition.branches : definition.campaignBranches
            return entries.filter { !$0.isWorkshopOnly }.map { Branch(part: part, definition: $0) }
        }
    }

    public struct Branch: Equatable, Identifiable, Sendable {
        public let part: ChassisPart
        public let definition: ChassisBranchDefinition
        public var branch: ChassisBranchID { definition.id }
        public var id: ChassisBranchID { branch }
        public var node: DevelopmentNode { .branch(part, branch) }
        public var ranks: [ChassisRankDefinition] { definition.ranks }
        public var goal: BuildGoal? {
            definition.isActive && (!definition.isWorkshopOnly || (part == .legs && branch == .g)) ? .part(part, branch) : nil
        }
        public var techniques: [Technique] { ProgressionMap.techniques.filter { $0.module == node || $0.auxiliaryModule == node } }

        public var editionTrack: EditionTrack<ChassisEdition>? {
            guard let group = definition.variantGroup, let rank = definition.variantMinimumRank,
                  !definition.variants.isEmpty else { return nil }
            return EditionTrack(group: group, minimumRank: rank, editions: definition.variants)
        }

        public func preview(rank: Int = ChassisBuild.branchRank) -> DevelopmentPreview? {
            guard ranks.contains(where: { $0.rank == rank }) else { return nil }
            return .branch(part, branch, rank: rank)
        }
    }

    public struct Weapon: Equatable, Identifiable, Sendable {
        public let weapon: WeaponID
        public var id: WeaponID { weapon }
        public var node: DevelopmentNode { .weapon(weapon) }
        public var definition: WeaponDefinition { weapon.definition }
        public var part: ChassisPart { definition.operationCatalyst }
        public var goal: BuildGoal { .weapon(weapon) }
        public var links: [WeaponLink] { WeaponLink.allCases.filter { $0.weapons.contains(weapon) } }
        public var techniques: [Technique] { ProgressionMap.techniques.filter { $0.weapon == weapon } }

        public var editionTrack: EditionTrack<WeaponVariantDefinition>? {
            guard let group = definition.variantGroup, let level = definition.variantMinimumLevel,
                  !definition.variants.isEmpty else { return nil }
            return EditionTrack(group: group, minimumRank: level, editions: definition.variants)
        }

        public func levels(campaign: Bool = true) -> [WeaponLevelDefinition] {
            levels(progression: campaign ? .campaign : .operation)
        }

        public func levels(progression: ArmoryProgression) -> [WeaponLevelDefinition] {
            guard progression.permits(weapon) else { return [] }
            return definition.levels.filter { $0.level <= progression.levelLimit }
        }

        public func recipe(campaign: Bool = true) -> WeaponRecipe? {
            recipe(progression: campaign ? .campaign : .operation)
        }

        public func recipe(progression: ArmoryProgression) -> WeaponRecipe? {
            guard progression.permits(weapon) else { return nil }
            let campaign = progression == .campaign
            let evolutions = campaign ? definition.evolutions : Array(definition.evolutions.prefix(1))
            return WeaponRecipe(weaponLevel: progression.levelLimit, catalystRank: Armory.catalystRank,
                                catalysts: weapon.catalysts(campaign: campaign), evolutions: evolutions)
        }
    }

    public struct WeaponRecipe: Equatable, Sendable {
        public let weaponLevel: Int
        public let catalystRank: Int
        /// Any listed catalyst at the required rank satisfies the recipe.
        public let catalysts: [ChassisPart]
        public let evolutions: [EvolutionID]

        public func preview(_ evolution: EvolutionID) -> DevelopmentPreview? {
            guard evolutions.contains(evolution) else { return nil }
            return .evolution(evolution, level: weaponLevel)
        }
    }

    public struct EditionTrack<Edition: Equatable & Sendable>: Equatable, Sendable {
        public let group: String
        public let minimumRank: Int
        public let editions: [Edition]

        public func isEligible(at rank: Int) -> Bool { rank >= minimumRank }
    }

    public struct Family: Equatable, Identifiable, Sendable {
        public let family: ChassisFamily
        public var id: ChassisFamily { family }
        public var node: DevelopmentNode { .family(family) }
        public var definition: ChassisFamilyDefinition { family.definition }
        public var requirements: [ChassisFamilyRequirement] { definition.requirements }
        public var requirementNodes: [DevelopmentNode] { requirements.map { .branch($0.part, $0.branch) } }

        public func paths(for form: ChassisForm) -> [ChassisFormPath] {
            guard form.rawValue >= ChassisForm.assault.rawValue else { return [] }
            return form.rawValue >= ChassisForm.colossus.rawValue ? [.a, .b] : [.a]
        }

        public func preview(form: ChassisForm = .assault, path: ChassisFormPath = .a) -> DevelopmentPreview? {
            guard paths(for: form).contains(path) else { return nil }
            return .form(form, family: family, path: path)
        }
    }

    public struct Technique: Equatable, Identifiable, Sendable {
        public let technique: WeaponTechnique
        public var id: WeaponTechnique { technique }
        public let module: DevelopmentNode
        public let weapon: WeaponID
        public let auxiliaryModule: DevelopmentNode?
        public let summary: String
    }

    public static let techniques: [Technique] = WeaponTechnique.allCases.map { technique in
        switch technique {
        case .returnCut:
            Technique(technique: technique, module: .branch(.back, .g), weapon: .volt, auxiliaryModule: nil,
                      summary: "Скачки молнии «Вольта» наносят на 35% больше урона обычным наземным врагам в тормозном поле.")
        case .grenadeInterrupt:
            Technique(technique: technique, module: .branch(.legs, .f), weapon: .grenadeLauncher, auxiliaryModule: nil,
                      summary: "Взрыв гранатомёта наносит на 25% больше урона машине в течение 1,15 с после оглушения Прерывателем.")
        case .frozenCapture:
            Technique(technique: technique, module: .branch(.head, .e), weapon: .cryo, auxiliaryModule: .branch(.back, .j),
                      summary: "Полная заморозка поднимает порог захвата Хакера на 30%. Замораживайте лучом или Криополем, чтобы успеть перехватить более крепкую машину.")
        case .radarGuidance:
            Technique(technique: technique, module: .branch(.head, .b), weapon: .missiles, auxiliaryModule: nil,
                      summary: "Начиная с МК-IV радар отмечает до трёх разнесённых целей перед ракетным залпом. Наведение точнее, пока цели в радиусе оружия.")
        case .fireTail:
            Technique(technique: technique, module: .part(.legs), weapon: .flamer, auxiliaryModule: nil,
                      summary: "Установите трофей Змея на ходовую. С Огнемётом взмах хвоста поджигает задетых врагов после рывка.")
        }
    }
}
