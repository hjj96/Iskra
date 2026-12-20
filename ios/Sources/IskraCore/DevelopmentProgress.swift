/// Read-only progression for the same catalog used by the development tree and live upgrades.
public struct DevelopmentProgress: Equatable, Sendable {
    public enum Mode: Equatable, Sendable { case reference, campaign, operation, expedition, practice }

    public let mode: Mode
    public let nextEditionOdds: DevelopmentEditionForecast?

    private let loadout: RobotLoadout?
    private let chassis: ChassisBuild?
    private let choices: [ArmoryChoice]
    private let banished: Set<String>
    private let plans: [MountSlot: EvolutionID]
    private let catalystRanks: [ChassisPart: Int]
    private let achievements: Set<String>
    private let knownEvolutions: Set<EvolutionID>
    private let knownEditions: Set<String>
    private let goldTrophies: Int
    private let trophyOnField: Bool

    public init(profile: PilotProgress) {
        mode = .reference
        nextEditionOdds = nil
        loadout = nil
        chassis = nil
        choices = []
        banished = []
        plans = [:]
        catalystRanks = [:]
        achievements = profile.fieldAchievementIDs
        knownEvolutions = profile.discoveredEvolutions
        knownEditions = profile.discoveredEditionKeys
        goldTrophies = 0
        trophyOnField = false
    }

    public init(snapshot: BattleSnapshot, achievements: Set<String> = [], isPractice: Bool = false,
                knownEvolutions: Set<EvolutionID> = [], knownEditions: Set<String> = []) {
        let practice = isPractice || snapshot.isPractice
        if snapshot.supplementalExpedition != nil { mode = .expedition }
        else if snapshot.operation != nil { mode = .operation }
        else { mode = practice ? .practice : .campaign }
        loadout = snapshot.loadout
        chassis = snapshot.chassis
        choices = snapshot.armoryChoices
        banished = snapshot.banishedArmoryChoiceKeys
        plans = snapshot.mountEvolutionPlans
        catalystRanks = snapshot.catalystRanks
        self.achievements = mode == .operation ? [] : achievements
        self.knownEvolutions = mode == .campaign
            ? knownEvolutions.union(snapshot.loadout?.weapons.compactMap(\.evolution) ?? [])
            : knownEvolutions
        self.knownEditions = knownEditions.union(snapshot.editionFinds.map(\.collectionKey))
        goldTrophies = snapshot.goldTrophies
        trophyOnField = snapshot.pickups.contains { $0.kind == .trophy }

        if mode == .campaign && snapshot.result == nil {
            let bossNumber = snapshot.hud.bossesDefeated + 1
            let dry = bossNumber == 4 && snapshot.editionFinds.isEmpty && snapshot.editionReserve == nil
            let odds = CampaignRewards.editionOdds(for: .boss(bossNumber), dry: dry)
            nextEditionOdds = odds.standard < 100 ? DevelopmentEditionForecast(bossNumber: bossNumber, odds: odds, dry: dry) : nil
        } else {
            nextEditionOdds = nil
        }
    }

    public var form: ChassisForm? { chassis?.form }
    public var formAppearance: ChassisFormAppearance? { chassis?.resolvedFormAppearance }
    public var totalRanks: Int? { chassis?.totalRanks }

    public var armoryProgression: ArmoryProgression {
        switch mode {
        case .campaign, .practice, .reference: .campaign
        case .operation: .operation
        case .expedition: .expedition
        }
    }

    public var nextForm: ChassisForm? {
        guard let totalRanks else { return nil }
        return ChassisForm.allCases.first { $0.threshold > totalRanks }
    }

    public var nextEvolution: DevelopmentEvolutionFocus? {
        guard let loadout, mode != .practice else { return nil }
        return loadout.weapons.compactMap { mount -> DevelopmentEvolutionFocus? in
            guard mount.evolution == nil,
                  let recipe = ProgressionMap.weapon(mount.weapon).recipe(progression: armoryProgression),
                  let evolution = plans[mount.slot] ?? recipe.evolutions.first else { return nil }
            let progress = evolutionStatus(evolution, at: mount.slot)
            guard [.inProgress, .available, .offered, .awaitingTrophy].contains(progress.state),
                  let catalystSteps = progress.catalysts.filter(\.isViable).compactMap(\.remainingRanks).min() else { return nil }
            let remaining = max(0, recipe.weaponLevel - mount.level) + catalystSteps
            return DevelopmentEvolutionFocus(evolution: evolution, progress: progress, remainingSteps: remaining)
        }.min { $0.remainingSteps < $1.remainingSteps }
    }

    public func knowsEdition(_ collectionKey: String) -> Bool { knownEditions.contains(collectionKey) }

    public func status(for node: DevelopmentNode) -> DevelopmentNodeProgress {
        switch node {
        case .part(let part): partStatus(part)
        case .branch(let part, let branch): branchStatus(part, branch)
        case .weapon(let weapon): weaponStatus(weapon)
        case .evolution(let evolution): evolutionStatus(evolution)
        case .form(let form): formStatus(form)
        case .family(let family): familyStatus(family)
        }
    }

    private func partStatus(_ part: ChassisPart) -> DevelopmentNodeProgress {
        guard let chassis else { return .init(state: .reference, requiredRank: ChassisBuild.maxRank) }
        let rank = chassis[part].rank
        let next = min(rank + 1, ChassisBuild.maxRank)
        let state: DevelopmentNodeState
        let requirements: [String]
        if rank == ChassisBuild.maxRank {
            state = .reached
            requirements = []
        } else if mode == .practice {
            state = rank > 0 ? .installed : .missing
            requirements = []
        } else if isBanished(.module(part)) {
            state = .blocked
            requirements = ["Карточка модуля исключена до конца вылазки."]
        } else {
            state = choices.contains { $0.kind == .module(part) } ? .offered : .inProgress
            requirements = next == ChassisBuild.branchRank ? ["МК-III открывает выбор ветки."] : []
        }
        return .init(state: state, currentRank: rank, requiredRank: next, requirements: requirements)
    }

    public func fieldBranches(_ part: ProgressionMap.Part) -> [ProgressionMap.Branch] {
        guard part.id == .legs, achievements.contains(EvolutionGuide.serpentUnlock) || chassis?.hasBranch(.legs, .g) == true,
              let snake = part.id.chassisDefinition.branch(.g) else { return part.branches }
        return part.branches + [.init(part: .legs, definition: snake)]
    }

    private func branchStatus(_ part: ChassisPart, _ branch: ChassisBranchID) -> DevelopmentNodeProgress {
        let rank = ChassisBuild.branchRank
        let module = chassis?[part]
        if let module, module.branch == branch { return .init(state: .installed, currentRank: module.rank, requiredRank: rank) }
        guard let definition = part.chassisDefinition.branch(branch), definition.isActive else {
            return .init(state: .archived, requiredRank: rank)
        }
        if part == .legs, branch == .g, !achievements.contains(EvolutionGuide.serpentUnlock) {
            return .init(state: .locked, requiredRank: rank, requirements: [EvolutionEntry.serpent.hint])
        }
        if let unlock = definition.unlock, !definition.isUnlocked(achievements: achievements) {
            return .init(state: .locked, requiredRank: rank, requirements: [unlock.detail])
        }
        guard let module else { return .init(state: .available, requiredRank: rank) }
        if let selected = module.chassisBranch {
            return .init(state: .alternate, requiredRank: rank, requirements: ["Установлена ветка «\(selected.name)»."])
        }
        if choices.contains(where: { $0.kind == .branch(part, branch) }) {
            return .init(state: .offered, currentRank: module.rank, requiredRank: rank)
        }
        if mode == .practice { return .init(state: .missing, currentRank: module.rank, requiredRank: rank) }
        if isBanished(.module(part)) {
            return .init(state: .blocked, currentRank: module.rank, requiredRank: rank,
                         requirements: ["Карточка модуля исключена до конца вылазки."])
        }
        return .init(state: .inProgress, currentRank: module.rank, requiredRank: rank)
    }

    public func canPlan(_ weapon: WeaponID) -> Bool {
        mode == .campaign && loadout?.nextMount(for: weapon) != nil
    }

    private func weaponStatus(_ weapon: WeaponID) -> DevelopmentNodeProgress {
        let maximum = armoryProgression.levelLimit
        let mount = loadout?.nextMount(for: weapon) ?? loadout?.strongest(weapon)
        if let mount, mount.evolution != nil || mode == .practice {
            return .init(state: .installed, currentRank: mount.level, requiredRank: maximum)
        }
        if !armoryProgression.permits(weapon) { return .init(state: .modeExcluded) }
        guard let loadout else { return .init(state: .reference, requiredRank: maximum) }
        guard let mount else {
            let equip = weapon.preferredSlots.first.map { isBanished(.equip(weapon, $0)) } == true
            if equip { return .init(state: .blocked, currentRank: 0, requiredRank: maximum) }
            if choices.contains(where: { $0.weapon == weapon }) {
                return .init(state: .offered, currentRank: 0, requiredRank: maximum)
            }
            let requirements = loadout.firstAvailableSlot(for: weapon) == nil ? ["Нужно свободное совместимое крепление."] : []
            return .init(state: .missing, currentRank: 0, requiredRank: maximum, requirements: requirements)
        }
        if mount.level >= maximum { return .init(state: .reached, currentRank: mount.level, requiredRank: maximum) }
        let blocked = isBanished(.rankUp(weapon))
        let offered = choices.contains { $0.kind == .rankUp(weapon) && ($0.slot == nil || $0.slot == mount.slot) }
        let state: DevelopmentNodeState = blocked ? .blocked : offered ? .offered : .installed
        let requirements = blocked ? [banishedWeaponRankDetail] : []
        return .init(state: state, currentRank: mount.level, requiredRank: maximum, requirements: requirements)
    }

    func evolutionStatus(_ evolution: EvolutionID, at slot: MountSlot? = nil) -> DevelopmentNodeProgress {
        let weapon = evolution.definition.weapon
        let mount: EquippedWeapon?
        if let slot {
            mount = loadout?.resolved(weapon, at: slot)
        } else {
            mount = loadout?.weapons.first { $0.evolution == evolution }
                ?? loadout?.nextMount(for: weapon) ?? loadout?.strongest(weapon)
        }
        let recipe = ProgressionMap.weapon(weapon).recipe(progression: armoryProgression)
        let catalysts = (recipe?.catalysts ?? []).map { part in
            DevelopmentCatalystProgress(part: part, currentRank: chassis == nil ? nil : catalystRanks[part, default: 0],
                                        requiredRank: recipe?.catalystRank ?? Armory.catalystRank,
                                        isBanished: isBanished(.module(part)))
        }
        func result(_ state: DevelopmentNodeState, _ requirements: [String] = []) -> DevelopmentNodeProgress {
            DevelopmentNodeProgress(state: state, currentRank: loadout == nil ? nil : mount?.level ?? 0,
                                    requiredRank: recipe?.weaponLevel, requirements: requirements, catalysts: catalysts,
                                    known: knownEvolutions.contains(evolution), isPlanned: mount.flatMap { plans[$0.slot] } == evolution)
        }

        if mount?.evolution == evolution { return result(.installed) }
        guard recipe?.evolutions.contains(evolution) == true else { return result(.modeExcluded, ["Ветка доступна в кампании."]) }
        guard let recipe, mode != .reference else { return result(.reference) }
        if let installed = mount?.evolution { return result(.alternate, ["Установлена эволюция «\(installed.displayName)»."]) }
        if mode == .practice { return result(.modeExcluded, ["Оснастка испытания задаётся в конструкторе."]) }
        guard let mount else { return result(.missing, ["Установите орудие «\(weapon.displayName)»."]) }
        if choices.contains(where: { $0.kind == .evolve(weapon, evolution) && ($0.slot == nil || $0.slot == mount.slot) }) { return result(.offered) }
        let rankBanished = mount.level < recipe.weaponLevel && isBanished(.rankUp(weapon))
        if (rankBanished && mode == .campaign) || !catalysts.contains(where: \.isViable) {
            return result(.blocked, ["Нужное улучшение исключено из выбора уровня до конца вылазки."])
        }
        if loadout?.eligibleEvolutions(of: weapon, at: mount.slot, catalystRanks: catalystRanks, progression: armoryProgression).contains(evolution) != true {
            return result(.inProgress, rankBanished ? [banishedWeaponRankDetail] : [])
        }
        if mode == .operation {
            let instruction = trophyOnField ? "Подберите контейнер элиты." : "Для эволюции нужен контейнер элиты."
            return result(.awaitingTrophy, [instruction + " Он сразу устанавливает первую готовую эволюцию."])
        }
        if mode == .expedition {
            return result(.awaitingTrophy, [trophyOnField
                ? "Подберите золотой трофей. Он сразу устанавливает готовую эволюцию."
                : "Для эволюции нужен золотой трофей элиты или босса."])
        }
        if goldTrophies > 0 { return result(.available, ["В резерве есть золотой трофей."]) }
        return result(.awaitingTrophy, [trophyOnField ? "Подберите золотой трофей." : "Для эволюции нужен золотой трофей босса."])
    }

    private func formStatus(_ form: ChassisForm) -> DevelopmentNodeProgress {
        guard let chassis else { return .init(state: .reference, requiredRank: form.threshold) }
        let state: DevelopmentNodeState = chassis.form == form ? .installed : chassis.totalRanks >= form.threshold ? .reached : .inProgress
        return .init(state: state, currentRank: chassis.totalRanks, requiredRank: form.threshold)
    }

    private func familyStatus(_ family: ChassisFamily) -> DevelopmentNodeProgress {
        let definition = family.definition
        let rank = ChassisForm.assault.threshold
        if let chassis, chassis.resolvedFormAppearance.family == family {
            return .init(state: .installed, currentRank: chassis.totalRanks, requiredRank: rank)
        }
        guard definition.isActive else { return .init(state: .archived, requiredRank: rank) }
        let gates = definition.requirements.compactMap { requirement -> String? in
            let branch = requirement.part.chassisDefinition.branch(requirement.branch)
            return branch?.isUnlocked(achievements: achievements) == false ? branch?.unlock?.detail : nil
        }
        if !gates.isEmpty { return .init(state: .locked, requiredRank: rank, requirements: gates) }
        guard let chassis else { return .init(state: .reference, requiredRank: rank) }
        let missing = definition.requirements.filter { !chassis.hasBranch($0.part, $0.branch, minimumRank: $0.rank) }
        let details = missing.compactMap { $0.part.chassisDefinition.branch($0.branch)?.name }
        if missing.contains(where: { chassis[$0.part].branch != nil && chassis[$0.part].branch != $0.branch.current(for: $0.part) }) {
            return .init(state: .alternate, currentRank: chassis.totalRanks, requiredRank: rank, requirements: details)
        }
        if missing.contains(where: { isBanished(.module($0.part)) }) {
            return .init(state: .blocked, currentRank: chassis.totalRanks, requiredRank: rank, requirements: details)
        }
        let state: DevelopmentNodeState = chassis.totalRanks >= rank && missing.isEmpty ? .available : .inProgress
        return .init(state: state, currentRank: chassis.totalRanks, requiredRank: rank, requirements: details)
    }

    private func isBanished(_ kind: ArmoryChoice.Kind) -> Bool {
        banished.contains(ArmoryChoice(kind: kind, level: 0).banishKey)
    }

    private var banishedWeaponRankDetail: String {
        if mode == .operation {
            return "Повышение уровня исключено из выбора карточек. Ранг может выпасть из контейнера элиты."
        }
        if mode == .expedition { return "Повышение уровня может выпасть из золотого трофея." }
        return "Повышение уровня орудия исключено до конца вылазки."
    }
}

public enum DevelopmentNodeState: String, Equatable, Sendable {
    case reference, available, locked, archived, modeExcluded, missing, inProgress, blocked, alternate
    case installed, reached, offered, awaitingTrophy
}

public struct DevelopmentNodeProgress: Equatable, Sendable {
    public let state: DevelopmentNodeState
    public let currentRank: Int?
    public let requiredRank: Int?
    public let requirements: [String]
    public let catalysts: [DevelopmentCatalystProgress]
    public let known: Bool
    public let isPlanned: Bool

    init(state: DevelopmentNodeState, currentRank: Int? = nil, requiredRank: Int? = nil,
         requirements: [String] = [], catalysts: [DevelopmentCatalystProgress] = [], known: Bool = false, isPlanned: Bool = false) {
        self.state = state
        self.currentRank = currentRank
        self.requiredRank = requiredRank
        self.requirements = requirements
        self.catalysts = catalysts
        self.known = known
        self.isPlanned = isPlanned
    }

    public var detail: String? { requirements.isEmpty ? nil : requirements.joined(separator: " · ") }

    public var displayStatus: String? {
        switch state {
        case .reference: known ? "Известна" : nil
        case .available: "Доступно"
        case .locked: "Закрыто"
        case .archived: "Архив"
        case .modeExcluded: "Недоступно в режиме"
        case .missing: "Вне сборки"
        case .inProgress: "Требуются улучшения"
        case .blocked: "Карточка заблокирована"
        case .alternate: "Выбрана другая ветка"
        case .installed: "Установлено"
        case .reached: "Достигнуто"
        case .offered: "Предложено"
        case .awaitingTrophy: "Нужен контейнер"
        }
    }
}

public struct DevelopmentCatalystProgress: Equatable, Identifiable, Sendable {
    public let part: ChassisPart
    public let currentRank: Int?
    public let requiredRank: Int
    public let isBanished: Bool

    public var id: ChassisPart { part }
    public var isMet: Bool { currentRank.map { $0 >= requiredRank } == true }
    public var isViable: Bool { isMet || !isBanished }
    public var remainingRanks: Int? { currentRank.map { max(0, requiredRank - $0) } }
}

public struct DevelopmentEvolutionFocus: Equatable, Sendable {
    public let evolution: EvolutionID
    public let progress: DevelopmentNodeProgress
    public let remainingSteps: Int
}

public struct DevelopmentEditionForecast: Equatable, Sendable {
    public let bossNumber: Int
    public let odds: CampaignEditionOdds
    public let dry: Bool
}

public extension PilotProgress {
    /// Separate from the legacy catalogue so pre-update challenge routes are stable.
    var fieldAchievementIDs: Set<String> {
        var ids = chassisAchievementIDs
        if MapID.campaignCases.contains(where: { map in
            guard let index = map.data.bosses.firstIndex(of: .serpent) else { return false }
            return bestBosses(on: map) > index
        }) { ids.insert(EvolutionGuide.serpentUnlock) }
        return ids
    }

    /// The live branch selector unlocks the Stabilizer after the fourth Cryobase boss is settled.
    var chassisAchievementIDs: Set<String> {
        guard let index = MapID.cryo.data.bosses.firstIndex(of: .sluice), bestBosses(on: .cryo) > index else { return [] }
        return ["spillwaySluice"]
    }
}
