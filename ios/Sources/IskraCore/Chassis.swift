import Foundation

public typealias ChassisPart = WeaponCatalyst

public enum ChassisBranchID: String, Codable, Hashable, CaseIterable, Sendable {
    case a = "A", b = "B", c = "C", d = "D", e = "E", f = "F", g = "G", h = "H", i = "I", j = "J"

    public func current(for part: ChassisPart) -> Self {
        part == .back && (self == .d || self == .e) ? .b : self
    }
}

public enum ChassisStat: String, Hashable, CaseIterable, Sendable {
    case maxHp, armor, regen, speed, might, area, cdr, projSpd, duration, amount, magnet
    case luck, growth, crit, critDmg, greed, odRate, odStart, odDur, burn
    case dashCd, dashCharges, kb, kbRes, arcDmg, revive, reroll, banish
}

public struct ChassisStats: Equatable, Sendable {
    public let values: [ChassisStat: Double]

    init(_ values: [ChassisStat: Double]) { self.values = values }

    public subscript(_ stat: ChassisStat) -> Double { number(stat) }
    public func number(_ stat: ChassisStat) -> Double { values[stat, default: 0] }
}

public struct ChassisRankDefinition: Equatable, Sendable, Identifiable {
    public var id: Int { rank }
    public let rank: Int
    public let name: String
    public let summary: String
    public let stats: ChassisStats
}

public struct ChassisEdition: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let rarity: WeaponRarity
    public let gain: String
    public let cost: String
    public let unlock: WeaponVariantUnlock?
    public let stats: ChassisStats
    public let tuning: WeaponStats
}

public struct ChassisBranchDefinition: Equatable, Sendable, Identifiable {
    public let id: ChassisBranchID
    public let name: String
    public let tag: String
    public let colorHex: String
    public let isActive: Bool
    public internal(set) var isWorkshopOnly = false
    public let unlock: WeaponVariantUnlock?
    public let mountDescription: String
    public let modelStages: [String]
    public let ranks: [ChassisRankDefinition]
    public let variantGroup: String?
    public let variantMinimumRank: Int?
    public let variants: [ChassisEdition]

    public func isUnlocked(achievements: Set<String>) -> Bool {
        unlock.map { achievements.contains($0.achievement) } ?? true
    }
}

public struct ChassisPartDefinition: Equatable, Sendable {
    public let role: String
    public let code: String
    public let baseModelStages: [String]
    public let ranks: [ChassisRankDefinition]
    public let branches: [ChassisBranchDefinition]

    public var activeBranches: [ChassisBranchDefinition] { branches.filter(\.isActive) }
    public var campaignBranches: [ChassisBranchDefinition] { activeBranches.filter { !$0.isWorkshopOnly } }

    public func branch(_ id: ChassisBranchID) -> ChassisBranchDefinition? {
        branches.first { $0.id == id }
    }
}

public extension ChassisPart {
    var chassisDefinition: ChassisPartDefinition { ChassisCatalog.part(self) }
}

public enum ChassisForm: Int, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case prototype, combatUnit, assault, colossus, omega

    public var id: Int { rawValue }
    public var definition: ChassisFormDefinition { ChassisCatalog.forms[rawValue] }
    public var displayName: String { definition.name }
    public var code: String { definition.code }
    public var threshold: Int { definition.threshold }
    public var scale: Double { definition.scale }

    public static func forTotalRanks(_ ranks: Int) -> ChassisForm {
        allCases.last { $0.threshold <= ranks } ?? .prototype
    }
}

public struct ChassisFormDefinition: Equatable, Sendable {
    public let name: String
    public let code: String
    public let threshold: Int
    public let scale: Double
    public let summary: String?
    public let stats: ChassisStats
}

public enum ChassisFormPath: String, Codable, Hashable, CaseIterable, Sendable {
    case a = "A", b = "B"
}

public enum ChassisFamily: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case flywheel, carousel, fort, trapper, forge, lighthouse, mirror, lancet, interceptor, heron, shuttle

    public var id: Self { self }
    public var definition: ChassisFamilyDefinition { ChassisCatalog.family(self) }
    public var displayName: String { definition.name }
}

public struct ChassisFamilyRequirement: Equatable, Sendable {
    public let part: ChassisPart
    public let branch: ChassisBranchID
    public let rank: Int
}

public struct ChassisFamilyDefinition: Equatable, Sendable {
    public let name: String
    public let pathA: String
    public let pathB: String
    public let stages: [String]
    public let alternateStages: [String]
    public let requirements: [ChassisFamilyRequirement]

    public var isActive: Bool {
        requirements.allSatisfy { $0.part.chassisDefinition.branch($0.branch)?.isActive == true }
    }

    public func displayName(for path: ChassisFormPath) -> String { path == .a ? pathA : pathB }

    public func modelDescription(for form: ChassisForm, path: ChassisFormPath) -> String? {
        guard form.rawValue >= ChassisForm.assault.rawValue else { return nil }
        let stage = form.rawValue - ChassisForm.assault.rawValue
        return (path == .a ? stages : alternateStages)[stage]
    }
}

public enum ChassisFinish: String, Codable, Hashable, CaseIterable, Sendable {
    case tank, rocket, snake, fire, pulse, speed

    public var displayName: String {
        switch self {
        case .tank: "Песочная броня"
        case .rocket: "Синий сплав"
        case .snake: "Зелёные панели"
        case .fire: "Красная керамика"
        case .pulse: "Фиолетовый сплав"
        case .speed: "Золотые панели"
        }
    }

    public var colorHex: String {
        switch self {
        case .tank: "#C6AA7B"
        case .rocket: "#4B88DA"
        case .snake: "#76A845"
        case .fire: "#CC514C"
        case .pulse: "#9B78E0"
        case .speed: "#E7BD47"
        }
    }
}

public struct ChassisModule: Codable, Equatable, Sendable {
    public let part: ChassisPart
    public let rank: Int
    public let branch: ChassisBranchID?
    public let variant: String?
    public let finish: ChassisFinish?

    public var chassisBranch: ChassisBranchDefinition? {
        branch.flatMap(part.chassisDefinition.branch)
    }

    public var rankDefinition: ChassisRankDefinition? {
        if rank == 0 { return nil }
        if rank <= 2 { return part.chassisDefinition.ranks[rank - 1] }
        return chassisBranch?.ranks[rank - 3]
    }

    public var edition: ChassisEdition? { chassisBranch?.variants.first { $0.id == variant } }

    public init?(
        part: ChassisPart, rank: Int, branch: ChassisBranchID? = nil,
        variant: String? = nil, finish: ChassisFinish? = nil
    ) {
        guard (0 ... ChassisBuild.maxRank).contains(rank) else { return nil }
        guard rank >= ChassisBuild.branchRank ? branch != nil : branch == nil && variant == nil else { return nil }
        let branch = branch?.current(for: part)
        let definition = branch.flatMap(part.chassisDefinition.branch)
        if branch != nil, definition == nil { return nil }
        if let variant {
            guard let definition, let minimum = definition.variantMinimumRank, rank >= minimum,
                  definition.variants.contains(where: { $0.id == variant }) else { return nil }
        }
        self.init(validatedPart: part, rank: rank, branch: branch, variant: variant, finish: finish)
    }

    private init(validatedPart: ChassisPart, rank: Int, branch: ChassisBranchID?, variant: String?, finish: ChassisFinish?) {
        part = validatedPart
        self.rank = rank
        self.branch = branch
        self.variant = variant
        self.finish = finish
    }

    fileprivate init(basePart: ChassisPart, rank: Int = 0) {
        self.init(validatedPart: basePart, rank: rank, branch: nil, variant: nil, finish: nil)
    }

    public func withFinish(_ finish: ChassisFinish?) -> Self {
        Self(validatedPart: part, rank: rank, branch: branch, variant: variant, finish: finish)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let part = try container.decode(ChassisPart.self, forKey: .part)
        let rank = try container.decode(Int.self, forKey: .rank)
        let branch = try container.decodeIfPresent(ChassisBranchID.self, forKey: .branch)
        let variant = try container.decodeIfPresent(String.self, forKey: .variant)
        let finish = try? container.decode(ChassisFinish.self, forKey: .finish)
        guard let module = Self(part: part, rank: rank, branch: branch, variant: variant, finish: finish) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid chassis module"))
        }
        self = module
    }

    private enum CodingKeys: String, CodingKey {
        case part, rank, branch, variant, finish
    }
}

public struct ChassisBuild: Codable, Equatable, Sendable {
    public static let maxRank = 5
    public static let branchRank = 3

    private var fitted: [ChassisPart: ChassisModule]
    public private(set) var formAppearance: ChassisFormAppearance = .automatic
    /// Visual timing is independent of the total-rank combat tier. Persist this
    /// with the chassis so the recap still looks like the last frame in battle.
    public internal(set) var revealsRecipeEarly = false
    public var hammerDrive: BossSalvageMount? {
        didSet {
            if hammerDrive != nil {
                snakeDrive = nil
                spiderDrive = nil
            }
        }
    }
    public var snakeDrive: SnakeSalvageMount? {
        didSet {
            if snakeDrive != nil {
                hammerDrive = nil
                spiderDrive = nil
            }
        }
    }
    public var spiderDrive: SpiderSalvageMount? {
        didSet {
            if spiderDrive != nil {
                hammerDrive = nil
                snakeDrive = nil
            }
        }
    }

    public init() { fitted = [:] }

    public init(robot: RobotID) {
        fitted = Dictionary(uniqueKeysWithValues: ChassisCatalog.startingRanks(robot).map { part, rank in
            (part, ChassisModule(basePart: part, rank: rank))
        })
    }

    public init?(modules: [ChassisModule]) {
        guard Set(modules.map(\.part)).count == modules.count else { return nil }
        fitted = Dictionary(uniqueKeysWithValues: modules.filter { $0.rank > 0 || $0.finish != nil }.map { ($0.part, $0) })
    }

    public var modules: [ChassisModule] { ChassisPart.allCases.map { self[$0] } }
    public var ranks: [ChassisPart: Int] { Dictionary(uniqueKeysWithValues: modules.map { ($0.part, $0.rank) }) }
    public var totalRanks: Int { fitted.values.reduce(0) { $0 + $1.rank } }
    public var form: ChassisForm { .forTotalRanks(totalRanks) }

    public var stats: ChassisStats { stats(for: form) }

    func stats(for form: ChassisForm) -> ChassisStats {
        var stats: [ChassisStat: Double] = [:]
        for module in modules where module.rank > 0 {
            let generic = module.part.chassisDefinition.ranks.prefix(module.rank)
            for rank in generic { stats.merge(rank.stats.values, uniquingKeysWith: +) }
            if let branch = module.chassisBranch {
                for rank in branch.ranks.prefix(module.rank - Self.branchRank + 1) {
                    stats.merge(rank.stats.values, uniquingKeysWith: +)
                }
            }
            if let edition = module.edition { stats.merge(edition.stats.values, uniquingKeysWith: +) }
        }
        stats.merge(form.definition.stats.values, uniquingKeysWith: +)
        return ChassisStats(stats)
    }

    public subscript(_ part: ChassisPart) -> ChassisModule { fitted[part] ?? ChassisModule(basePart: part) }

    public func hasBranch(_ part: ChassisPart, _ branch: ChassisBranchID, minimumRank: Int = branchRank) -> Bool {
        let module = self[part]
        return module.branch == branch.current(for: part) && module.rank >= minimumRank
    }

    public func availableBranches(
        for part: ChassisPart, achievements: Set<String> = [], includeArchived: Bool = false,
        includeWorkshopOnly: Bool = false
    ) -> [ChassisBranchDefinition] {
        let branches = includeArchived ? part.chassisDefinition.branches : part.chassisDefinition.activeBranches
        return branches.filter { branch in
            if part == .legs, branch.id == .g, achievements.contains(EvolutionGuide.serpentUnlock) { return true }
            return (includeWorkshopOnly || !branch.isWorkshopOnly) && branch.isUnlocked(achievements: achievements)
        }
    }

    public mutating func fit(_ module: ChassisModule) {
        fitted[module.part] = module.rank > 0 || module.finish != nil ? module : nil
    }

    public mutating func setFormAppearance(_ appearance: ChassisFormAppearance) {
        formAppearance = appearance
    }

    @discardableResult
    public mutating func rankUp(
        _ part: ChassisPart, branch: ChassisBranchID? = nil, achievements: Set<String> = []
    ) -> Bool {
        let current = self[part]
        let newRank = current.rank + 1
        let selected = branch?.current(for: part)
        if newRank == Self.branchRank {
            guard let selected, availableBranches(for: part, achievements: achievements).contains(where: { $0.id == selected }) else {
                return false
            }
        } else if selected != nil, selected != current.branch {
            return false
        }
        guard let upgraded = ChassisModule(
            part: part, rank: newRank, branch: selected ?? current.branch, variant: current.variant, finish: current.finish
        ) else {
            return false
        }
        fit(upgraded)
        return true
    }

    public func eligibleFamilies(includeArchived: Bool = false) -> [ChassisFamily] {
        ChassisFamily.allCases.filter { family in
            let definition = family.definition
            if includeArchived, family == .trapper, hasBranch(.legs, .c), hasBranch(.back, .b) { return true }
            return (includeArchived || definition.isActive) && definition.requirements.allSatisfy {
                hasBranch($0.part, $0.branch, minimumRank: $0.rank)
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let modules = try container.decode([ChassisModule].self, forKey: .modules)
        guard let build = Self(modules: modules) else {
            throw DecodingError.dataCorruptedError(forKey: .modules, in: container, debugDescription: "Duplicate chassis modules")
        }
        self = build
        revealsRecipeEarly = try container.decodeIfPresent(Bool.self, forKey: .revealsRecipeEarly) ?? false
        formAppearance = (try? container.decode(ChassisFormAppearance.self, forKey: .formAppearance)) ?? .automatic
        hammerDrive = try? container.decode(BossSalvageMount.self, forKey: .hammerDrive)
        snakeDrive = try? container.decode(SnakeSalvageMount.self, forKey: .snakeDrive)
        if snakeDrive != nil { hammerDrive = nil }
        spiderDrive = try? container.decode(SpiderSalvageMount.self, forKey: .spiderDrive)
        if spiderDrive != nil {
            hammerDrive = nil
            snakeDrive = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(modules, forKey: .modules)
        if revealsRecipeEarly { try container.encode(true, forKey: .revealsRecipeEarly) }
        if formAppearance != .automatic { try container.encode(formAppearance, forKey: .formAppearance) }
        try container.encodeIfPresent(hammerDrive, forKey: .hammerDrive)
        try container.encodeIfPresent(snakeDrive, forKey: .snakeDrive)
        try container.encodeIfPresent(spiderDrive, forKey: .spiderDrive)
    }

    private enum CodingKeys: String, CodingKey { case modules, formAppearance, hammerDrive, snakeDrive, spiderDrive, revealsRecipeEarly }
}
