/// A recommendation, not an equipped preset. Re-evaluated only at a decision,
/// so moving a weapon, banishing a card or taking a different branch is safe.
public struct EvolutionGuide: Equatable, Sendable {
    public static let serpentUnlock = "serpentFieldDrive"
    public let family: ChassisFamily?
    public let weapon: WeaponID?
    public let recipe: [ChassisFamilyRequirement]
    public let fitted: Int
    private let priorityPart: ChassisPart?

    public func branch(for part: ChassisPart) -> ChassisBranchID? {
        recipe.first { $0.part == part }?.branch
    }

    public func recommends(_ choice: ArmoryChoice, in build: ChassisBuild) -> Bool {
        switch choice.kind {
        case .branch(let part, let branch): return self.branch(for: part) == branch
        case .module(let part):
            return recipe.contains { $0.part == part && build[part].rank < $0.rank }
        case .rankUp(let id), .evolve(let id, _): return id == weapon
        default: return false
        }
    }

    public init(robot: RobotID, chassis: ChassisBuild, loadout: RobotLoadout, goal: BuildGoal?,
                achievements: Set<String>, banished: Set<String> = [], routeSeed: UInt64? = nil) {
        let target: WeaponID?
        if case .weapon(let id) = goal, loadout.strongest(id) != nil { target = id }
        else if case .fixed(let starter) = robot.prototype.starter, loadout.strongest(starter) != nil { target = starter }
        else { target = loadout.weapons.first?.weapon }
        weapon = target
        // The route is stable across checkpoints. A second compatible pairing
        // does not consume any enemy, loot or card RNG, even after a reroll.
        let alternate = routeSeed.map { !$0.isMultiple(of: 2) } ?? false
        let preferred: ChassisFamily = switch robot {
        case .iskra: alternate ? .carousel : .lancet
        case .razryad: alternate ? .lighthouse : .lancet
        case .goliath: .fort
        case .osa, .pepel: alternate ? .trapper : .interceptor
        case .omega: alternate ? .trapper : .carousel
        }
        let catalysts = target?.catalysts(campaign: true) ?? []
        let requested: ChassisFamilyRequirement?
        if case .part(let part,let branch) = goal, chassis[part].branch == nil,
           !banished.contains("module/\(part.rawValue)"),
           BuildGoal.part(part,branch).isAvailable(achievements: achievements) {
            requested = .init(part: part, branch: branch, rank: ChassisBuild.branchRank)
        } else { requested = nil }
        priorityPart = requested?.part
        func permits(_ f: ChassisFamily) -> Bool {
            guard BuildGoal.family(f).isAvailable(achievements: achievements) else { return false }
            if let requested, !f.definition.requirements.contains(where: {
                $0.part == requested.part && $0.branch == requested.branch
            }) { return false }
            return f.definition.requirements.allSatisfy {
                let item = chassis[$0.part]
                if let taken = item.branch { return taken == $0.branch }
                guard !banished.contains("module/\($0.part.rawValue)") else { return false }
                return true
            }
        }
        func score(_ f: ChassisFamily) -> Int {
            let reqs = f.definition.requirements
            var value = f == preferred ? 12 : 0
            if reqs.contains(where: { catalysts.contains($0.part) }) { value += 18 }
            for r in reqs {
                let part = chassis[r.part]
                value += min(r.rank, part.rank)
                if part.branch == r.branch { value += 10 }
            }
            return value
        }
        let selected: ChassisFamily?
        if case .family(let f) = goal, permits(f) { selected = f }
        else if let current = chassis.resolvedFormAppearance.family, permits(current) { selected = current }
        else { selected = BuildGoal.families.filter(permits).max { score($0) < score($1) } }
        family = selected
        // A standalone part (notably the serpent drive) has no two-piece
        // recipe. Still offer its branch and apply the free rank there.
        let targets = selected?.definition.requirements ?? requested.map { [$0] } ?? []
        recipe = targets
        fitted = targets.filter { chassis.hasBranch($0.part, $0.branch, minimumRank: $0.rank) }.count
    }

    enum Award: Equatable {
        case chassis(ChassisPart)
        case weapon(MountSlot)
    }

    /// No extra random draw, choice cost, duplicate rank or forced branch.
    func reward(after boss: Int, chassis: ChassisBuild, loadout: RobotLoadout,
                achievements: Set<String>, banished: Set<String>) -> Award? {
        guard (1...2).contains(boss) else { return nil }
        let gun: MountSlot? = weapon.flatMap { id in
            guard !banished.contains("rank/\(id.rawValue)") else { return nil }
            return loadout.weapons.filter {
                $0.weapon == id && $0.evolution == nil && $0.level < Armory.campaignLevelLimit
            }.max(by: { $0.level < $1.level })?.slot
        }
        if boss == 2, fitted == recipe.count, let gun { return .weapon(gun) }
        let preferred = recipe.map(\.part)
        let possible = preferred + ChassisPart.allCases.filter { !preferred.contains($0) }
        let candidates = possible.filter { part in
            let rank = chassis[part].rank
            guard rank < ChassisBuild.maxRank, !banished.contains("module/\(part.rawValue)") else { return false }
            return rank + 1 != ChassisBuild.branchRank || !chassis.availableBranches(for: part, achievements: achievements).isEmpty
        }
        if let priorityPart, candidates.contains(priorityPart) { return .chassis(priorityPart) }
        let inRecipe = candidates.filter { preferred.contains($0) }
        if let part = (inRecipe.isEmpty ? candidates : inRecipe).min(by: { chassis[$0].rank < chassis[$1].rank }) {
            return .chassis(part)
        }
        return gun.map(Award.weapon)
    }
}

/// A short HUD receipt. The actual change is part of the combat simulation,
/// so an interrupted animation or a background transition cannot double-award it.
public struct EvolutionReward: Equatable, Sendable {
    public enum Item: Equatable, Sendable {
        case part(ChassisPart, Int)
        case weapon(EquippedWeapon)
    }
    public let boss: Int
    public let item: Item
    public let at: Double
}
