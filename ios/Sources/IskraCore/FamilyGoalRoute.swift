/// A plan only guides offers. It never writes to the live chassis or changes
/// the player's selected appearance, including when several recipes overlap.
public struct FamilyGoalRoute: Equatable, Sendable {
    public struct Step: Equatable, Sendable, Identifiable {
        public let requirement: ChassisFamilyRequirement
        public let current: ChassisModule
        public var id: ChassisPart { requirement.part }
        public var name: String { id.chassisDefinition.branch(requirement.branch)?.name ?? id.displayName }
        public var isMet: Bool { current.branch == requirement.branch && current.rank >= requirement.rank }
        public var conflicts: Bool { current.branch != nil && current.branch != requirement.branch }
    }

    public let family: ChassisFamily
    public let steps: [Step]
    public let totalRanks: Int
    public let status: BuildGoalProgress.Status
    public let reason: String?
    public let isEquipped: Bool
    private let excluded: Set<ChassisPart>

    public let requiredRanks: Int
    /// The offer generator must not inherit the previous screen's highlighted card.
    var priority: Step? {
        steps.filter { !$0.isMet }.max { $0.current.rank < $1.current.rank }
    }
    private let offered: Set<ChassisPart>
    public var next: Step? {
        steps.filter { !$0.isMet && offered.contains($0.id) }.max { $0.current.rank < $1.current.rank } ?? priority
    }
    public var remainingRanks: Int {
        let missing = steps.reduce(0) { $0 + max(0, $1.requirement.rank - $1.current.rank) }
        return max(missing, requiredRanks - totalRanks)
    }

    public init(family: ChassisFamily, chassis: ChassisBuild, achievements: Set<String>, banished: Set<String> = [],
                displayedChoices: [ArmoryChoice] = []) {
        self.family = family
        totalRanks = chassis.totalRanks
        requiredRanks = chassis.revealsRecipeEarly
            ? family.definition.requirements.reduce(0) { $0 + $1.rank } : ChassisForm.assault.threshold
        isEquipped = chassis.resolvedFormAppearance.family == family
        let goals = family.definition.requirements.map { Step(requirement: $0, current: chassis[$0.part]) }
        steps = goals
        offered = Set(displayedChoices.compactMap { choice in
            switch choice.kind {
            case .module(let part): return part
            case .branch(let part, let branch):
                return goals.contains { $0.id == part && $0.requirement.branch == branch } ? part : nil
            default: return nil
            }
        })
        let excluded = Set(ChassisPart.allCases.filter { banished.contains("module/\($0.rawValue)") })
        self.excluded = excluded
        let goal = BuildGoal.family(family)
        if !goal.isAvailable(achievements: achievements) {
            status = .locked
            reason = goal.detail(achievements: achievements)
        } else if let other = goals.first(where: \.conflicts) {
            status = .unavailable
            let name = other.current.chassisBranch?.name ?? other.id.displayName
            reason = "Установлена ветка «\(name)»"
        } else if goals.contains(where: { !$0.isMet && excluded.contains($0.id) }) {
            status = .unavailable
            reason = "Заблокировано в этой вылазке"
        } else if totalRanks >= requiredRanks && goals.allSatisfy(\.isMet) {
            status = .complete
            reason = nil
        } else if excluded.isEmpty {
            status = .active
            reason = nil
        } else {
            // Even when both nodes have been fitted, the remaining chassis
            // ranks must still be attainable after exclusions.
            let ceiling = chassis.modules.reduce(0) { sum, module in
                if excluded.contains(module.part) { return sum + module.rank }
                let noBranch = module.branch == nil && chassis.availableBranches(for: module.part, achievements: achievements).isEmpty
                return sum + (noBranch ? ChassisBuild.branchRank - 1 : ChassisBuild.maxRank)
            }
            status = ceiling < requiredRanks ? .unavailable : .active
            reason = status == .unavailable ? "Недостаточно доступных рангов шасси" : nil
        }
    }

    func matches(_ choice: ArmoryChoice) -> Bool {
        guard status == .active else { return false }
        switch choice.kind {
        case .module(let part):
            guard !excluded.contains(part) else { return false }
            if steps.allSatisfy(\.isMet) { return totalRanks < requiredRanks }
            return steps.contains { !$0.isMet && $0.id == part }
        case .branch(let part, let branch):
            return steps.contains { !$0.isMet && $0.id == part && $0.requirement.branch == branch }
        default: return false
        }
    }

    /// Build a representative preview on a copy. Promote the two requested
    /// branches first, then fill the form threshold without forcing a third
    /// branch on the player. Preserve existing variants, drives and mounts.
    public func preview(on chassis: ChassisBuild) -> ChassisBuild? {
        guard status == .active || status == .complete else { return nil }
        var result = chassis
        for step in steps where !step.isMet {
            guard result[step.id] == step.current,
                  let module = ChassisModule(part: step.id, rank: step.requirement.rank,
                                             branch: step.requirement.branch, finish: step.current.finish) else { return nil }
            result.fit(module)
        }
        while result.totalRanks < requiredRanks {
            let candidates = result.modules.filter {
                !excluded.contains($0.part) && $0.rank < ChassisBuild.maxRank && $0.rank + 1 != ChassisBuild.branchRank
            }
            guard let item = candidates.min(by: { $0.rank < $1.rank }), result.rankUp(item.part) else { return nil }
        }
        guard result.eligibleFamilies().contains(family) else { return nil }
        result.setFormAppearance(.init(family: family, profile: isEquipped ? chassis.resolvedFormAppearance.profile : .a))
        return result
    }
}
