public enum BattleTrophyItem: Equatable, Sendable {
    case evolution(weapon: WeaponID, evolution: EvolutionID)
    case weaponRank(weapon: WeaponID, level: Int)
    case chassisRank(part: ChassisPart, rank: Int, branch: ChassisBranchID?)
}

public struct BattleTrophyReward: Equatable, Sendable {
    public let scrap: Int
    public let items: [BattleTrophyItem]
}

public struct BattleTrophyReceipt: Identifiable, Equatable, Sendable {
    public let id: Int
    public let visualTime: Double
    public let reward: BattleTrophyReward
}

enum TrophyRewards {
    enum Kind {
        case campaignFinal, operationElite, expeditionElite, expeditionBoss

        var progression: ArmoryProgression {
            switch self {
            case .campaignFinal: .campaign
            case .operationElite: .operation
            case .expeditionElite, .expeditionBoss: .expedition
            }
        }

        var isLarge: Bool { self == .campaignFinal || self == .expeditionBoss }

        func upgradeCount(luck: Double, random: () -> Double) -> Int {
            switch self {
            case .campaignFinal: 2
            case .operationElite, .expeditionElite: random() < 0.12 * luck ? 3 : 1
            case .expeditionBoss: random() < 0.30 * luck ? 5 : 3
            }
        }
    }

    private enum RankOption {
        case weapon(EquippedWeapon)
        case chassis(ChassisPart)
    }

    private static let partOrder: [ChassisPart] = [.core, .legs, .arms, .head, .back]

    static func apply(
        to weapons: inout RobotLoadout, chassis: inout ChassisBuild,
        kind: Kind, plans: [WeaponID: EvolutionID] = [:], mountPlans: [MountSlot: EvolutionID] = [:],
        goal: BuildGoal? = nil, luck: Double, random: () -> Double
    ) -> (items: [BattleTrophyItem], rawScrap: Int, chassisChanges: [ChassisAssembly.RankChange]) {
        let progression = kind.progression
        let campaign = progression == .campaign
        let paths = weapons.weapons.compactMap { mount -> (mount: EquippedWeapon, evolution: EvolutionID)? in
            let eligible = weapons.eligibleEvolutions(of: mount.weapon, at: mount.slot, catalystRanks: chassis.ranks, progression: progression)
            guard let primary = eligible.first else { return nil }
            if campaign, let plan = mountPlans[mount.slot] ?? plans[mount.weapon], eligible.contains(plan) { return (mount, plan) }
            return (mount, primary)
        }
        var evolutions = paths
        if campaign, case let .weapon(preferred)? = goal,
           let index = evolutions.firstIndex(where: { $0.mount.weapon == preferred }), index > 0 {
            let first = evolutions.remove(at: index)
            evolutions.insert(first, at: 0)
        }
        var items: [BattleTrophyItem] = []
        for (mount, path) in evolutions.prefix(kind.isLarge ? 2 : 1) {
            if weapons.evolve(mount.weapon, at: mount.slot, into: path, catalystRanks: chassis.ranks, progression: progression) {
                items.append(.evolution(weapon: mount.weapon, evolution: path))
            }
        }
        let baseCount = kind.upgradeCount(luck: luck, random: random)
        let count = baseCount + (chassis.hasBranch(.head, .b, minimumRank: 5) ? 1 : 0)
        var chassisChanges: [ChassisAssembly.RankChange] = []
        ranks: while items.count < count {
            let weaponOptions: [RankOption] = weapons.weapons.compactMap { mount in
                guard progression.permits(mount.weapon), mount.evolution == nil,
                      mount.level < progression.levelLimit else { return nil }
                return .weapon(mount)
            }
            let partOptions: [RankOption] = partOrder.compactMap { part in
                let rank = chassis[part].rank
                guard rank < ChassisBuild.maxRank, rank + 1 != ChassisBuild.branchRank else { return nil }
                return .chassis(part)
            }
            let options = weaponOptions + partOptions
            guard !options.isEmpty else { break }
            switch options[Int(random() * Double(options.count))] {
            case .weapon(let mount):
                guard weapons.rankUp(mount.weapon, at: mount.slot, progression: progression),
                      let updated = weapons[mount.slot] else { break ranks }
                items.append(.weaponRank(weapon: updated.weapon, level: updated.level))
            case .chassis(let part):
                let before = chassis
                guard chassis.rankUp(part) else { break ranks }
                let updated = chassis[part]
                items.append(.chassisRank(part: part, rank: updated.rank, branch: updated.branch))
                chassisChanges.append(.init(part: part, before: before, after: chassis))
            }
        }
        let rawScrap = kind.isLarge ? 25 + Int(random() * 21) : 6 + Int(random() * 9)
        return (items, rawScrap, chassisChanges)
    }
}
