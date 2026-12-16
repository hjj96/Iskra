public struct CampaignEditionFind: Equatable, Sendable {
    public let group: String
    public let edition: String
    public let name: String
    public let gain: String
    public let cost: String
    public let rarity: WeaponRarity
    public let source: CampaignEditionSource

    public var collectionKey: String { "\(group)/\(edition)" }
}

public struct CampaignEditionReserve: Equatable, Sendable {
    public let rarity: WeaponRarity
    public let source: CampaignEditionSource
    public fileprivate(set) var offer: CampaignEditionFind?

    public var scrap: Int { CampaignRewards.scrapFromReserve(rarity) }
}

public enum CampaignEditionChange: Equatable, Sendable {
    case installed(CampaignEditionFind)
    case reserved(CampaignEditionReserve)
}

public struct CampaignEditionDetails: Equatable, Sendable {
    public let name: String
    public let gain: String
    public let cost: String
    public let rarity: WeaponRarity
}

public struct CampaignEditionComparison: Equatable, Sendable {
    public let equipmentName: String
    public let current: CampaignEditionDetails?
    public let found: CampaignEditionFind
}

/// One run's editions. The selected mounts and chassis own all installed stats.
public struct CampaignEditions: Equatable, Sendable {
    public private(set) var finds: [CampaignEditionFind] = []
    public private(set) var reserve: CampaignEditionReserve?

    public init() {}

    public mutating func receive(from source: CampaignEditionSource, weapons: inout RobotLoadout,
                                 chassis: inout ChassisBuild, random: () -> Double) -> CampaignEditionChange? {
        let rarity = CampaignRewards.rollEdition(from: source, roll: random(), dry: finds.isEmpty && reserve == nil)
        guard rarity != .standard else { return nil }
        let candidates = candidates(for: rarity, source: source, weapons: weapons, chassis: chassis)
        if let empty = choose(candidates.filter { !$0.isOccupied }, random: random),
           let equipped = install(empty, weapons: &weapons, chassis: &chassis) {
            return .installed(equipped)
        }
        if let reserve, Self.grade(reserve.rarity) >= Self.grade(rarity) { return nil }
        let replacement = CampaignEditionReserve(rarity: rarity, source: source,
                                                  offer: choose(candidates, random: random)?.offer)
        reserve = replacement
        return .reserved(replacement)
    }

    /// Reconsider an unmatched reserve after a weapon or module reaches an edition's minimum rank.
    public mutating func reconsiderReserve(weapons: inout RobotLoadout, chassis: inout ChassisBuild,
                                           random: () -> Double) -> CampaignEditionChange? {
        guard var pending = reserve, pending.offer == nil else { return nil }
        let candidates = candidates(for: pending.rarity, source: pending.source, weapons: weapons, chassis: chassis)
        if let empty = choose(candidates.filter { !$0.isOccupied }, random: random),
           let equipped = install(empty, weapons: &weapons, chassis: &chassis) {
            reserve = nil
            return .installed(equipped)
        }
        guard let candidate = choose(candidates, random: random) else { return nil }
        pending.offer = candidate.offer
        reserve = pending
        return .reserved(pending)
    }

    /// Fit a targeted reserve from the pause screen. Campaign code controls eligibility to act.
    public mutating func installReserve(weapons: inout RobotLoadout, chassis: inout ChassisBuild) -> CampaignEditionFind? {
        guard let reserve, let offer = reserve.offer,
              let candidate = candidates(for: reserve.rarity, source: reserve.source, weapons: weapons, chassis: chassis)
                .first(where: { $0.offer.group == offer.group }),
              let equipped = install(candidate, weapons: &weapons, chassis: &chassis) else { return nil }
        self.reserve = nil
        return equipped
    }

    public func reserveComparison(weapons: RobotLoadout, chassis: ChassisBuild) -> CampaignEditionComparison? {
        guard let reserve, let offer = reserve.offer,
              let candidate = candidates(for: reserve.rarity, source: reserve.source, weapons: weapons, chassis: chassis)
                .first(where: { $0.offer.group == offer.group }) else { return nil }
        switch candidate.target {
        case .weapon(let mount):
            let current = mount.variantDefinition.map {
                CampaignEditionDetails(name: $0.name, gain: $0.gain, cost: $0.cost, rarity: $0.rarity)
            }
            let name = weapons.singleMount(of: mount.weapon) == nil
                ? mount.weapon.displayName + " · " + mount.slot.displayName : mount.weapon.displayName
            return CampaignEditionComparison(equipmentName: name, current: current, found: offer)
        case .module(let module):
            let current = module.edition.map {
                CampaignEditionDetails(name: $0.name, gain: $0.gain, cost: $0.cost, rarity: $0.rarity)
            }
            let name = module.chassisBranch?.name ?? module.part.displayName
            return CampaignEditionComparison(equipmentName: name, current: current, found: offer)
        }
    }

    private struct Candidate {
        enum Target {
            case weapon(EquippedWeapon)
            case module(ChassisModule)
        }

        let target: Target
        let offer: CampaignEditionFind
        let isOccupied: Bool
    }

    private static let groupOrder = [
        "cryofield", "interrupt", "slowfield", "rockets", "turbine", "hacker", "stabilizer", "beltgun",
        "spider", "heavyarms", "multiarms", "bastion", "blaster", "arc", "flamer", "trigon", "grenadeLauncher", "cryo",
    ]

    private func candidates(for rarity: WeaponRarity, source: CampaignEditionSource,
                            weapons: RobotLoadout, chassis: ChassisBuild) -> [Candidate] {
        let weapons = weapons.weapons.compactMap { mount -> Candidate? in
            let definition = mount.weapon.definition
            guard let group = definition.variantGroup, let minimum = definition.variantMinimumLevel, mount.level >= minimum,
                  let edition = definition.variants.first(where: { $0.rarity == rarity }),
                  mount.variant != edition.id else { return nil }
            let offer = CampaignEditionFind(group: group, edition: edition.id, name: edition.name,
                                            gain: edition.gain, cost: edition.cost, rarity: rarity, source: source)
            return Candidate(target: .weapon(mount), offer: offer, isOccupied: mount.variant != nil)
        }
        let modules = chassis.modules.compactMap { module -> Candidate? in
            guard let branch = module.chassisBranch, let group = branch.variantGroup,
                  let minimum = branch.variantMinimumRank, module.rank >= minimum,
                  let edition = branch.variants.first(where: { $0.rarity == rarity }),
                  module.variant != edition.id else { return nil }
            let offer = CampaignEditionFind(group: group, edition: edition.id, name: edition.name,
                                            gain: edition.gain, cost: edition.cost, rarity: rarity, source: source)
            return Candidate(target: .module(module), offer: offer, isOccupied: module.variant != nil)
        }
        return (weapons + modules).sorted {
            let first = Self.groupOrder.firstIndex(of: $0.offer.group) ?? Self.groupOrder.count
            let second = Self.groupOrder.firstIndex(of: $1.offer.group) ?? Self.groupOrder.count
            return first == second ? $0.offer.group < $1.offer.group : first < second
        }
    }

    private func choose(_ candidates: [Candidate], random: () -> Double) -> Candidate? {
        guard !candidates.isEmpty else { return nil }
        let unit = random()
        guard (0..<1).contains(unit) else { return candidates.first }
        return candidates[min(candidates.count - 1, Int(unit * Double(candidates.count)))]
    }

    private mutating func install(_ candidate: Candidate, weapons: inout RobotLoadout,
                                  chassis: inout ChassisBuild) -> CampaignEditionFind? {
        let offer = candidate.offer
        switch candidate.target {
        case .weapon(let mount):
            guard weapons.setVariant(offer.edition, for: mount.weapon, at: mount.slot) else { return nil }
        case .module(let module):
            guard let replacement = ChassisModule(part: module.part, rank: module.rank,
                                                  branch: module.branch, variant: offer.edition, finish: module.finish) else { return nil }
            chassis.fit(replacement)
        }
        finds.append(offer)
        return offer
    }

    private static func grade(_ rarity: WeaponRarity) -> Int {
        WeaponRarity.allCases.firstIndex(of: rarity) ?? 0
    }
}
