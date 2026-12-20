public enum BuildGoal: Hashable, Identifiable, Codable, Sendable {
    case weapon(WeaponID)
    case family(ChassisFamily)
    case part(ChassisPart, ChassisBranchID)

    public static let families = ChassisFamily.allCases.filter { $0.definition.isActive }

    public static var catalog: [BuildGoal] {
        ChassisPart.allCases.flatMap { part in
            part.chassisDefinition.campaignBranches.map { .part(part, $0.id) }
        } + WeaponID.allCases.map(Self.weapon) + families.map(Self.family)
    }

    /// The base catalog stays stable for saved games, practice and fixed challenges.
    public static func catalog(achievements: Set<String>) -> [BuildGoal] {
        let serpent = Self.part(.legs, .g)
        return serpent.isAvailable(achievements: achievements) ? catalog + [serpent] : catalog
    }

    public init?(id: String) {
        if id == "part:arms:F" {
            self = .weapon(.grenadeLauncher)
            return
        }
        let fields = id.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch fields.first {
        case "weapon" where fields.count == 2:
            if let weapon = WeaponID(rawValue: fields[1]) {
                self = .weapon(weapon)
            } else if let evolution = EvolutionID(rawValue: fields[1]) {
                self = .weapon(evolution.definition.weapon)
            } else {
                return nil
            }
        case "family" where fields.count == 2:
            guard let family = ChassisFamily(rawValue: fields[1]), Self.families.contains(family) else { return nil }
            self = .family(family)
        case "part" where fields.count == 3:
            guard let part = ChassisPart(rawValue: fields[1]), let branch = ChassisBranchID(rawValue: fields[2]),
                  (part == .legs && branch == .g)
                    || part.chassisDefinition.campaignBranches.contains(where: { $0.id == branch }) else { return nil }
            self = .part(part, branch)
        default:
            return nil
        }
    }

    public var id: String {
        switch self {
        case .family(let family): "family:\(family.rawValue)"
        case .weapon(let weapon): "weapon:\(weapon.rawValue)"
        case .part(let part, let branch): "part:\(part.rawValue):\(branch.rawValue)"
        }
    }

    public var name: String {
        switch self {
        case .family(let family): family.displayName
        case .weapon(let weapon): weapon.displayName
        case .part(let part, let branch): part.chassisDefinition.branch(branch)?.name ?? part.displayName
        }
    }

    public var group: String {
        switch self {
        case .family: "Облики"
        case .weapon: "Орудия"
        case .part(let part, _): part.displayName
        }
    }

    public var targetRank: Int {
        switch self {
        case .family: ChassisForm.assault.threshold
        case .weapon: Armory.campaignLevelLimit
        case .part: ChassisBuild.branchRank
        }
    }

    public func isAvailable(achievements: Set<String>) -> Bool {
        switch self {
        case .family(let family):
            family.definition.requirements.allSatisfy {
                Self.part($0.part, $0.branch).isAvailable(achievements: achievements)
            }
        case .weapon: true
        case .part(let part, let branch):
            if part == .legs && branch == .g {
                achievements.contains(EvolutionGuide.serpentUnlock)
            } else {
                part.chassisDefinition.campaignBranches.contains { $0.id == branch && $0.isUnlocked(achievements: achievements) }
            }
        }
    }

    public func detail(achievements: Set<String>) -> String {
        switch self {
        case .family(let family):
            for item in family.definition.requirements {
                let part = Self.part(item.part, item.branch)
                if !part.isAvailable(achievements: achievements) { return part.detail(achievements: achievements) }
            }
            return family.definition.requirements.map { Self.part($0.part, $0.branch).name }.joined(separator: " + ")
        case .weapon: return "До уровня \(targetRank)"
        case .part(let part, let branch):
            if isAvailable(achievements: achievements) { return "До МК-III" }
            if part == .legs && branch == .g { return EvolutionEntry.serpent.hint }
            return part.chassisDefinition.branch(branch)?.unlock?.detail ?? "Ветка недоступна"
        }
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        let id = try value.decode(String.self)
        guard let goal = Self(id: id) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown build goal \(id)")
        }
        self = goal
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(id)
    }
}

public struct BuildGoalProgress: Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        case active, locked, unavailable, complete
    }

    public let goal: BuildGoal
    public let status: Status
    public let rank: Int
    public var targetRank: Int { familyRoute?.requiredRanks ?? goal.targetRank }
    public let misses: Int
    public let isGuaranteed: Bool
    public let catalyst: ChassisPart?
    public let catalystRank: Int?
    public let trophyReady: Bool
    public let reason: String?
    public internal(set) var familyRoute: FamilyGoalRoute? = nil

    public func matches(_ choice: ArmoryChoice) -> Bool {
        guard status == .active else { return false }
        if let familyRoute { return familyRoute.matches(choice) }
        switch (goal, choice.kind) {
        case (.weapon(let goalWeapon), .equip(let weapon, _)), (.weapon(let goalWeapon), .rankUp(let weapon)):
            return catalyst == nil && goalWeapon == weapon
        case (.weapon, .module(let part)), (.weapon, .branch(let part, _)):
            return catalyst == part
        case (.part(let goalPart, _), .module(let part)):
            return goalPart == part
        case (.part(let goalPart, let goalBranch), .branch(let part, let branch)):
            return goalPart == part && goalBranch == branch
        default:
            return false
        }
    }
}

struct BuildGoalDirector {
    private static let missLimit = 3
    private static let catalystGuidanceRank = 7

    private(set) var goal: BuildGoal?
    private(set) var misses = 0
    private(set) var isGuaranteed = false
    private var lastOfferedLevel: Int?

    mutating func select(_ goal: BuildGoal?) {
        guard self.goal != goal else { return }
        self.goal = goal
        misses = 0
        isGuaranteed = false
    }

    mutating func beginOffer(level: Int, hasTarget: Bool) -> Bool {
        let isNewLevel = lastOfferedLevel != level
        if isNewLevel { lastOfferedLevel = level }
        if isNewLevel || !hasTarget { isGuaranteed = hasTarget && misses >= Self.missLimit }
        return isNewLevel
    }

    mutating func finishOffer(hasTarget: Bool, includedTarget: Bool, isNewLevel: Bool) {
        guard hasTarget else { return }
        if includedTarget { misses = 0 }
        else if isNewLevel { misses += 1 }
    }

    func progress(for goal: BuildGoal, loadout: RobotLoadout, chassis: ChassisBuild, achievements: Set<String>,
                  banished: Set<String>, showingChoices: Bool, displayedChoices: [ArmoryChoice] = [],
                  at slot: MountSlot? = nil) -> BuildGoalProgress {
        func focus(_ weapon: WeaponID) -> EquippedWeapon? {
            if let slot { return loadout.resolved(weapon, at: slot) }
            return loadout.nextMount(for: weapon) ?? loadout.strongest(weapon)
        }
        let rank: Int
        switch goal {
        case .family(let family):
            rank = chassis.revealsRecipeEarly ? family.definition.requirements.reduce(0) {
                $0 + min($1.rank, chassis[$1.part].rank)
            } : min(chassis.totalRanks, goal.targetRank)
        case .weapon(let weapon): rank = focus(weapon)?.level ?? 0
        case .part(let part, _): rank = chassis[part].rank
        }
        let isSelected = self.goal == goal
        func state(_ status: BuildGoalProgress.Status, catalyst: ChassisPart? = nil, trophyReady: Bool = false,
                   reason: String? = nil) -> BuildGoalProgress {
            BuildGoalProgress(goal: goal, status: status, rank: rank, misses: isSelected ? misses : 0,
                              isGuaranteed: isSelected && showingChoices && status == .active && isGuaranteed,
                              catalyst: catalyst, catalystRank: catalyst.map { chassis[$0].rank },
                              trophyReady: trophyReady, reason: reason)
        }
        guard goal.isAvailable(achievements: achievements) else {
            return state(.locked, reason: goal.detail(achievements: achievements))
        }
        let banishedReason = "Заблокировано в этой вылазке"
        switch goal {
        case .family(let family):
            let route = FamilyGoalRoute(family: family, chassis: chassis, achievements: achievements, banished: banished,
                                        displayedChoices: displayedChoices)
            var progress = state(route.status, reason: route.reason)
            progress.familyRoute = route
            return progress
        case .part(let part, let branch):
            if rank >= goal.targetRank {
                if chassis[part].branch == branch { return state(.complete) }
                let branchName = chassis[part].chassisBranch?.name ?? part.displayName
                return state(.unavailable, reason: "Установлена ветка «\(branchName)»")
            }
            if banished.contains("module/\(part.rawValue)") { return state(.unavailable, reason: banishedReason) }
        case .weapon(let weapon):
            let mount = focus(weapon)
            let banishKey = mount == nil ? "equip/\(weapon.rawValue)" : "rank/\(weapon.rawValue)"
            if rank < goal.targetRank, banished.contains(banishKey) { return state(.unavailable, reason: banishedReason) }
            if let mount, mount.evolution == nil, rank >= Self.catalystGuidanceRank {
                let catalysts = weapon.catalysts(campaign: true)
                if !catalysts.contains(where: { chassis[$0].rank >= Armory.catalystRank }) {
                    var viable: ChassisPart?
                    for part in catalysts where !banished.contains("module/\(part.rawValue)")
                        && !chassis.availableBranches(for: part, achievements: achievements).isEmpty {
                        if viable.map({ chassis[$0].rank < chassis[part].rank }) ?? true { viable = part }
                    }
                    if let viable { return state(.active, catalyst: viable) }
                    if rank >= goal.targetRank { return state(.unavailable, reason: "Нет доступных катализаторов") }
                }
            }
            if rank >= goal.targetRank { return state(.complete, trophyReady: mount?.evolution == nil) }
            if mount == nil, loadout.firstAvailableSlot(for: weapon) == nil {
                let slots = weapon.definition.mounts.map(\.displayName).joined(separator: ", ")
                return state(.unavailable, reason: "Совместимые крепления заняты · \(slots)")
            }
        }
        return state(.active)
    }
}
