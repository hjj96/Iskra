import Foundation

public enum Armory {
    public static let campaignLevelLimit = ArmoryCatalog.campaignLevelLimit
    public static let operationLevelLimit = ArmoryCatalog.operationLevelLimit
    public static let catalystRank = ArmoryCatalog.catalystRank
    public static let workshopPreviewLevels = ArmoryCatalog.workshopPreviewLevels

    public static func levelLimit(campaign: Bool) -> Int {
        campaign ? campaignLevelLimit : operationLevelLimit
    }

    public static func stage(at level: Int) -> Int {
        if level >= ArmoryCatalog.stageThreeLevel { return 3 }
        if level >= ArmoryCatalog.stageTwoLevel { return 2 }
        return 1
    }
}

public enum ArmoryProgression: Equatable, Sendable {
    case campaign, operation, expedition

    public var levelLimit: Int { Armory.levelLimit(campaign: self == .campaign) }

    public func permits(_ weapon: WeaponID) -> Bool { self != .operation || !weapon.definition.campaignOnly }
}

public struct WeaponStats: Equatable, Sendable {
    public let numbers: [String: Double]
    public let flags: [String: Bool]

    init(_ numbers: [String: Double], flags: [String: Bool] = [:]) {
        self.numbers = numbers
        self.flags = flags
    }

    public subscript(_ key: String) -> Double? { numbers[key] }

    public func number(_ key: String, default fallback: Double = 0) -> Double {
        numbers[key] ?? fallback
    }

    public func flag(_ key: String) -> Bool { flags[key] == true }
}

public struct WeaponLevelDefinition: Equatable, Sendable {
    public let level: Int
    public let summary: String
    public let changes: [String: Double]
}

public struct WeaponVariantUnlock: Equatable, Sendable {
    public let achievement: String
    public let boss: String?
    public let sector: String?
    public let detail: String
}

public struct WeaponVariantDefinition: Identifiable, Equatable, Sendable {
    public let id: String
    public let rarity: WeaponRarity
    public let name: String
    public let gain: String
    public let cost: String
    public let unlock: WeaponVariantUnlock?
    public let scales: [String: Double]
    public let effects: WeaponStats
}

public struct WeaponDefinition: Equatable, Sendable {
    public let name: String
    public let colorHex: String
    public let summary: String
    public let mountDescription: String
    public let stages: [String]
    public let mounts: [MountSlot]
    public let campaignOnly: Bool
    public let catalysts: [WeaponCatalyst]
    public let operationCatalyst: WeaponCatalyst
    public let evolutions: [EvolutionID]
    public let baseStats: WeaponStats
    public let levels: [WeaponLevelDefinition]
    public let variantGroup: String?
    public let variantMinimumLevel: Int?
    public let variants: [WeaponVariantDefinition]

    public func stats(at level: Int) -> WeaponStats? {
        guard (1 ... Armory.campaignLevelLimit).contains(level) else { return nil }
        return stats(upgradingTo: level)
    }

    fileprivate func stats(upgradingTo level: Int) -> WeaponStats {
        var stats = baseStats.numbers
        for upgrade in levels.prefix(level - 1) {
            for (key, value) in upgrade.changes {
                stats[key, default: 0] += value
            }
        }
        return WeaponStats(stats, flags: baseStats.flags)
    }
}

public struct WeaponEvolutionDefinition: Equatable, Sendable {
    public let weapon: WeaponID
    public let name: String
    public let colorHex: String
    public let summary: String
    public let modelDescription: String?
    public let stats: WeaponStats
}

public extension WeaponID {
    var displayName: String { definition.name }
    var colorHex: String { definition.colorHex }
    var preferredSlots: [MountSlot] { definition.mounts }
    var evolutions: [EvolutionID] { definition.evolutions }
    var variantGroup: String? { definition.variantGroup }
    var variants: [WeaponVariantDefinition] { definition.variants }

    func catalysts(campaign: Bool) -> [WeaponCatalyst] {
        campaign ? definition.catalysts : [definition.operationCatalyst]
    }

    func canMount(in slot: MountSlot) -> Bool { preferredSlots.contains(slot) }

    func iconName(stage: Int, evolution: EvolutionID? = nil) -> String {
        let standard = "armory-icon-\(rawValue)-\(stage)"
        guard stage == 4, let evolution, evolution != evolutions.first,
              evolutions.contains(evolution) else { return standard }
        return "\(standard)-\(evolution.rawValue)"
    }
}

public extension EvolutionID {
    var displayName: String { definition.name }
    var colorHex: String { definition.colorHex }
}

public struct EquippedWeapon: Identifiable, Codable, Equatable, Sendable {
    public let weapon: WeaponID
    public let slot: MountSlot
    public let level: Int
    public let evolution: EvolutionID?
    public let variant: String?

    public var id: MountSlot { slot }
    public var stage: Int { evolution == nil ? Armory.stage(at: level) : 4 }
    public var displayName: String { evolution?.displayName ?? weapon.displayName }
    public var colorHex: String { evolution?.colorHex ?? weapon.colorHex }
    public var summary: String { evolution?.definition.summary ?? weapon.definition.summary }
    public var iconName: String { weapon.iconName(stage: stage, evolution: evolution) }

    public var variantDefinition: WeaponVariantDefinition? {
        weapon.variants.first { $0.id == variant }
    }

    /// Keep a module's exact progression when fitting it to a different compatible socket.
    public func remounted(in slot: MountSlot) -> Self? {
        Self(weapon: weapon, slot: slot, level: level, evolution: evolution, variant: variant)
    }

    public var stats: WeaponStats {
        let base = evolution?.definition.stats ?? weapon.definition.stats(upgradingTo: level)
        guard let variant = variantDefinition else { return base }
        var numbers = base.numbers
        for (key, scale) in variant.scales {
            if let value = numbers[key] { numbers[key] = value * scale }
        }
        numbers.merge(variant.effects.numbers) { _, value in value }
        let flags = base.flags.merging(variant.effects.flags) { _, value in value }

        // The v34 belt mechanism adjusts shot timing after generic edition modifiers.
        switch variant.id {
        case "dense-belt":
            numbers["interval", default: 0] *= 0.75
            numbers["cd", default: 0] *= 1.18
        case "long-box":
            numbers["rounds", default: 0] += 2
            numbers["cd", default: 0] *= 1.25
        case "designation":
            numbers["designationTime"] = 1.2
            numbers["cd", default: 0] += 0.3
        default:
            break
        }
        return WeaponStats(numbers, flags: flags)
    }

    public init?(
        weapon: WeaponID, slot: MountSlot, level: Int = 1,
        evolution: EvolutionID? = nil, variant: String? = nil
    ) {
        guard weapon.canMount(in: slot), (1 ... Armory.campaignLevelLimit).contains(level) else { return nil }
        if let evolution {
            guard level == Armory.operationLevelLimit || level == Armory.campaignLevelLimit,
                  weapon.evolutions.contains(evolution) else { return nil }
        }
        if let variant {
            guard let minimum = weapon.definition.variantMinimumLevel, level >= minimum,
                  weapon.variants.contains(where: { $0.id == variant }) else { return nil }
        }
        self.weapon = weapon
        self.slot = slot
        self.level = level
        self.evolution = evolution
        self.variant = variant
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let weapon = try values.decode(WeaponID.self, forKey: .weapon)
        let slot = try values.decode(MountSlot.self, forKey: .slot)
        let level = try values.decode(Int.self, forKey: .level)
        let evolution = try values.decodeIfPresent(EvolutionID.self, forKey: .evolution)
        let variant = try values.decodeIfPresent(String.self, forKey: .variant)
        guard let fitted = Self(weapon: weapon, slot: slot, level: level, evolution: evolution, variant: variant) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid weapon setup"))
        }
        self = fitted
    }

    private enum CodingKeys: String, CodingKey {
        case weapon, slot, level, evolution, variant
    }
}

public struct RobotLoadout: Codable, Equatable, Sendable {
    public private(set) var weapons: [EquippedWeapon]

    public init() {
        weapons = []
    }

    public init?(weapons: [EquippedWeapon]) {
        guard weapons.count <= MountSlot.allCases.count,
              Set(weapons.map(\.slot)).count == weapons.count else { return nil }
        self.weapons = weapons
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let weapons = try values.decode([EquippedWeapon].self, forKey: .weapons)
        guard let loadout = Self(weapons: weapons) else {
            throw DecodingError.dataCorruptedError(forKey: .weapons, in: values, debugDescription: "Duplicate mount")
        }
        self = loadout
    }

    private enum CodingKeys: String, CodingKey {
        case weapons
    }

    public subscript(slot: MountSlot) -> EquippedWeapon? { weapons.first { $0.slot == slot } }
    public subscript(weapon: WeaponID) -> EquippedWeapon? { weapons.first { $0.weapon == weapon } }

    /// Family queries are useful for recipes and links. Mutations need one
    /// unambiguous mount, even if the two parts have identical stats.
    public func strongest(_ weapon: WeaponID) -> EquippedWeapon? {
        var best: EquippedWeapon?
        for mount in weapons where mount.weapon == weapon {
            if let best, best.evolution != nil || (mount.evolution == nil && best.level >= mount.level) { continue }
            best = mount
        }
        return best
    }

    /// A recipe follows the nearest unfinished copy. One evolved copy must
    /// never hide a second one that can take a different path.
    func nextMount(for weapon: WeaponID) -> EquippedWeapon? {
        var next: EquippedWeapon?
        for mount in weapons where mount.weapon == weapon && mount.evolution == nil {
            if let next, next.level >= mount.level { continue }
            next = mount
        }
        return next
    }

    public func singleMount(of weapon: WeaponID) -> EquippedWeapon? {
        guard let first = self[weapon], !weapons.contains(where: {
            $0.weapon == weapon && $0.slot != first.slot
        }) else { return nil }
        return first
    }

    public func resolved(_ weapon: WeaponID, at slot: MountSlot?) -> EquippedWeapon? {
        guard let slot else { return singleMount(of: weapon) }
        guard let item = self[slot], item.weapon == weapon else { return nil }
        return item
    }

    public func firstAvailableSlot(for weapon: WeaponID) -> MountSlot? {
        weapon.preferredSlots.first { self[$0] == nil }
    }

    @discardableResult
    public mutating func equip(_ weapon: WeaponID, in slot: MountSlot? = nil, level: Int = 1) -> Bool {
        guard let slot = slot ?? firstAvailableSlot(for: weapon), self[slot] == nil,
              let fitted = EquippedWeapon(weapon: weapon, slot: slot, level: level) else { return false }
        weapons.append(fitted)
        return true
    }

    @discardableResult
    public mutating func rankUp(_ weapon: WeaponID, campaign: Bool = true) -> Bool {
        rankUp(weapon, progression: campaign ? .campaign : .operation)
    }

    @discardableResult
    public mutating func rankUp(_ weapon: WeaponID, at slot: MountSlot? = nil,
                                progression: ArmoryProgression) -> Bool {
        guard let current = resolved(weapon, at: slot), current.evolution == nil,
              current.level < progression.levelLimit,
              let index = weapons.firstIndex(where: { $0.slot == current.slot }) else { return false }
        guard let upgraded = EquippedWeapon(weapon: weapon, slot: current.slot, level: current.level + 1, variant: current.variant) else {
            return false
        }
        weapons[index] = upgraded
        return true
    }

    public func eligibleEvolutions(
        of weapon: WeaponID, catalystRanks: [WeaponCatalyst: Int], campaign: Bool = true
    ) -> [EvolutionID] {
        eligibleEvolutions(of: weapon, catalystRanks: catalystRanks, progression: campaign ? .campaign : .operation)
    }

    public func eligibleEvolutions(
        of weapon: WeaponID, at slot: MountSlot? = nil, catalystRanks: [WeaponCatalyst: Int], progression: ArmoryProgression
    ) -> [EvolutionID] {
        let campaign = progression == .campaign
        guard let current = resolved(weapon, at: slot), current.evolution == nil,
              progression.permits(weapon), current.level >= progression.levelLimit,
              weapon.catalysts(campaign: campaign).contains(where: { catalystRanks[$0, default: 0] >= Armory.catalystRank }) else {
            return []
        }
        return campaign ? weapon.evolutions : Array(weapon.evolutions.prefix(1))
    }

    @discardableResult
    public mutating func evolve(
        _ weapon: WeaponID, into evolution: EvolutionID, catalystRanks: [WeaponCatalyst: Int], campaign: Bool = true
    ) -> Bool {
        evolve(weapon, into: evolution, catalystRanks: catalystRanks, progression: campaign ? .campaign : .operation)
    }

    @discardableResult
    public mutating func evolve(
        _ weapon: WeaponID, at slot: MountSlot? = nil, into evolution: EvolutionID,
        catalystRanks: [WeaponCatalyst: Int], progression: ArmoryProgression
    ) -> Bool {
        guard eligibleEvolutions(of: weapon, at: slot, catalystRanks: catalystRanks, progression: progression).contains(evolution),
              let current = resolved(weapon, at: slot),
              let index = weapons.firstIndex(where: { $0.slot == current.slot }) else { return false }
        guard let evolved = EquippedWeapon(
            weapon: weapon, slot: current.slot, level: progression.levelLimit,
            evolution: evolution, variant: current.variant
        ) else {
            return false
        }
        weapons[index] = evolved
        return true
    }

    public func compatibleMoves(for weapon: WeaponID) -> [MountSlot] {
        guard let current = singleMount(of: weapon) else { return [] }
        return compatibleMoves(from: current.slot)
    }

    public func compatibleMoves(from origin: MountSlot) -> [MountSlot] {
        guard let current = self[origin] else { return [] }
        return current.weapon.preferredSlots.filter { slot in
            guard slot != origin else { return false }
            guard let other = self[slot] else { return true }
            return other.weapon.canMount(in: origin) && current.remounted(in: slot) != other
        }
    }

    @discardableResult
    public mutating func move(_ weapon: WeaponID, to slot: MountSlot) -> Bool {
        guard let current = singleMount(of: weapon) else { return false }
        return move(from: current.slot, to: slot)
    }

    @discardableResult
    public mutating func move(from origin: MountSlot, to slot: MountSlot) -> Bool {
        guard compatibleMoves(from: origin).contains(slot),
              let index = weapons.firstIndex(where: { $0.slot == origin }),
              let moved = weapons[index].remounted(in: slot) else { return false }
        if let other = weapons.firstIndex(where: { $0.slot == slot }) {
            guard let swapped = weapons[other].remounted(in: origin) else { return false }
            weapons[other] = swapped
        }
        weapons[index] = moved
        return true
    }

    /// A preview edits exactly one socket. An identical item elsewhere is a
    /// donor for the preview, never an implicit move or swap.
    public func workshopFit(_ mount: EquippedWeapon) -> (loadout: Self, displaced: EquippedWeapon?) {
        var result = self
        if let index = weapons.firstIndex(where: { $0.slot == mount.slot }) {
            let previous = weapons[index]
            result.weapons[index] = mount
            return (result, previous.weapon == mount.weapon ? nil : previous)
        }
        result.weapons.append(mount)
        return (result, nil)
    }

    @discardableResult
    public mutating func setVariant(_ variant: String?, for weapon: WeaponID, at slot: MountSlot? = nil) -> Bool {
        guard let current = resolved(weapon, at: slot),
              let index = weapons.firstIndex(where: { $0.slot == current.slot }),
              let installed = EquippedWeapon(weapon: weapon, slot: current.slot, level: current.level, evolution: current.evolution, variant: variant) else {
            return false
        }
        weapons[index] = installed
        return true
    }

    @discardableResult
    public mutating func remove(_ weapon: WeaponID) -> Bool {
        guard let current = singleMount(of: weapon) else { return false }
        return remove(at: current.slot)
    }

    @discardableResult
    public mutating func remove(at slot: MountSlot) -> Bool {
        guard let index = weapons.firstIndex(where: { $0.slot == slot }) else { return false }
        weapons.remove(at: index)
        return true
    }
}
